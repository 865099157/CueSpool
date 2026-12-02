import AVFoundation
import Foundation
import ImageIO
import Security
import Vision

enum CloudError: LocalizedError, Equatable {
    case missingKey, network, filtered, timedOut, incompatibleAudio, incompatibleImage, incompatibleBalance, imageText
    case http(Int)

    var errorDescription: String? {
        switch self {
        case .missingKey: return "请先在「设置 → 云端生成」连接 Stability。"
        case .network: return "无法连接云端，请检查网络后重试。"
        case .filtered: return "内容未通过服务检查，请修改描述后重试。"
        case .timedOut: return "等待云端超时，可稍后重试。"
        case .incompatibleAudio: return "云端音轨损坏、近乎无声，或与请求时长不符。"
        case .incompatibleImage: return "云端配图无法打开或画面尺寸异常。"
        case .incompatibleBalance: return "未能读取 Stability 余额，请稍后再查。"
        case .imageText: return "已拦截疑似文字或文档排版，可单独重做配图。"
        case .http(401): return "Stability 密钥无效或已撤销。"
        case .http(402): return "Stability 额度不足。"
        case .http(403): return "服务未接受这条描述，请修改后重试。"
        case .http(429): return "云端请求太多，请稍后重试。"
        case .http(let code): return "云端服务返回错误（\(code)）。"
        }
    }
}

enum CloudKey {
    private static var query: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: "local.bgm-workbench.stability",
         kSecAttrAccount as String: "Stability"]
    }

    static func read() -> String? {
        var item: CFTypeRef?
        var lookup = query
        lookup[kSecReturnData as String] = true
        guard SecItemCopyMatching(lookup as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data, let value = String(data: data, encoding: .utf8), !value.isEmpty else { return nil }
        return value
    }

    static func save(_ value: String) throws {
        let value = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty, !value.unicodeScalars.contains(where: { CharacterSet.whitespacesAndNewlines.contains($0) }) else {
            throw WorkbenchError.message("请输入有效的服务密钥。")
        }
        let data = Data(value.utf8)
        let status = SecItemUpdate(query as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if status == errSecItemNotFound {
            var fresh = query
            fresh[kSecValueData as String] = data
            guard SecItemAdd(fresh as CFDictionary, nil) == errSecSuccess else {
                throw WorkbenchError.message("无法保存到本机钥匙串。")
            }
        } else if status != errSecSuccess {
            throw WorkbenchError.message("无法更新本机钥匙串。")
        }
    }

    static func remove() throws {
        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw WorkbenchError.message("无法清除本机钥匙串中的连接。")
        }
    }
}

struct StabilityMedia: Sendable {
    static let creditsPage = URL(string: "https://platform.stability.ai/dashboard/billing")!

    let session: URLSession
    let pollInterval: Duration

    init(session: URLSession? = nil, pollInterval: Duration = .seconds(5)) {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 60
        configuration.timeoutIntervalForResource = 180
        self.session = session ?? URLSession(configuration: configuration, delegate: NoRedirect(), delegateQueue: nil)
        self.pollInterval = pollInterval
    }

    func audio(_ fields: [(String, String)], key: String) async throws -> Data {
        let path = "v2beta/audio/stable-audio/text-to-audio"
        let (job, status) = try await send(path, fields: fields, key: key, accept: "audio/*", maxBytes: 8192)
        guard status == 202, let id = try? JSONDecoder().decode(Job.self, from: job).id,
              id.utf8.count == 64, id.utf8.allSatisfy({ (48...57).contains($0) || (97...102).contains($0) }) else {
            throw CloudError.incompatibleAudio
        }
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: .seconds(240))
        while clock.now < deadline {
            try await Task.sleep(for: pollInterval)
            let (result, status) = try await send("v2beta/audio/results/\(id)", key: key, accept: "audio/*",
                                                  maxBytes: Int(PreviewStorage.maximumTrack))
            if status == 200 { return result }
            guard status == 202 else { throw CloudError.incompatibleAudio }
        }
        throw CloudError.timedOut
    }

    func image(_ fields: [(String, String)], key: String) async throws -> Data {
        let (data, status) = try await send("v2beta/stable-image/generate/ultra", fields: fields,
                                           key: key, accept: "image/*", maxBytes: 20 * 1024 * 1024)
        guard status == 200 else { throw CloudError.incompatibleImage }
        return data
    }

    func balance(key: String) async throws -> Double {
        let (data, status) = try await send("v1/user/balance", key: key, accept: "application/json", maxBytes: 8192)
        guard status == 200, let balance = try? JSONDecoder().decode(Balance.self, from: data),
              balance.credits.isFinite, balance.credits >= 0 else { throw CloudError.incompatibleBalance }
        return balance.credits
    }

    private struct Job: Decodable { let id: String }
    private struct Balance: Decodable { let credits: Double }

    private func send(_ path: String, fields: [(String, String)]? = nil, key: String, accept: String,
                      maxBytes: Int) async throws -> (Data, Int) {
        try Task.checkCancellation()
        let url = URL(string: "https://api.stability.ai/\(path)")!
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData)
        request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        request.setValue(accept, forHTTPHeaderField: "Accept")
        if let fields {
            let boundary = UUID().uuidString
            request.httpMethod = "POST"
            request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
            let form = fields.map { name, value in
                "--\(boundary)\r\nContent-Disposition: form-data; name=\"\(name)\"\r\n\r\n\(value)\r\n"
            }.joined() + "--\(boundary)--\r\n"
            request.httpBody = Data(form.utf8)
        }
        let (data, response): (Data, URLResponse)
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            try Task.checkCancellation()
            if (error as? URLError)?.code == .timedOut { throw CloudError.timedOut }
            throw CloudError.network
        }
        guard let http = response as? HTTPURLResponse else { throw CloudError.network }
        guard (200...299).contains(http.statusCode) else { throw CloudError.http(http.statusCode) }
        if http.value(forHTTPHeaderField: "finish-reason") == "CONTENT_FILTERED" { throw CloudError.filtered }
        guard data.count <= maxBytes else {
            switch accept {
            case "image/*": throw CloudError.incompatibleImage
            case "application/json": throw CloudError.incompatibleBalance
            default: throw CloudError.incompatibleAudio
            }
        }
        return (data, http.statusCode)
    }
}

struct CloudMusicPrompt {
    let request: MusicRequest

    func seed(candidate: Int) -> Int { max(1, request.seed) + candidate }

    func fields(candidate: Int) -> [(String, String)] {
        let style = request.style.profile
        let cues = MusicCues(request)
        let lead = (cues.requestedInstrument ?? style.lead).english
        let pulse = cues.drums ? style.groove.descriptionForCloud : "no percussion"
        let production = candidate == 0
            ? "Warm, clean stereo with natural articulation and controlled transients."
            : "Clean stereo alternate with different voicings and articulations. Keep the opening as musically full as the main theme."
        let prompt = """
        TrackType: Music. Instrumental \(style.english) for video, approximately \(request.bpm) BPM and \(request.seconds) seconds.
        User brief: \(request.prompt)
        Production notes where consistent with the brief: \(lead), supported by \(style.harmony.english); \(pulse). \(cues.feel.rawValue) mood.
        Arrangement: \(arrangement)
        \(production) Use harmony, register or rhythm for contrast without a volume jump. Keep room for narration. No voice, humming, crowd noise, or abrupt cuts. Original composition only.
        """
        return [("model", "stable-audio-3"), ("prompt", prompt), ("duration", String(request.seconds)),
                ("seed", String(seed(candidate: candidate))), ("steps", "8"),
                ("cfg_scale", candidate == 0 ? "3" : "2"), ("output_format", "wav")]
    }

    private var arrangement: String {
        let seconds = request.seconds
        let opening = "Start the motif in the first beat with immediate harmonic or low-register support from the requested instruments. Use lower notes or voicings for solo material. Skip empty pads, long fades and slow layer-by-layer introductions."
        if request.loop {
            return "\(opening) Establish the repeating groove or harmonic movement immediately. Any small variation happens in the first half. Return to the same harmonic and rhythmic point for a seamless loop with no fade."
        }
        if seconds <= 8 {
            return "\(opening) Use one complete phrase, with its strongest gesture near the middle and a clean resolution before the cut."
        }
        let peakStart = seconds * 36 / 100
        let peakEnd = seconds / 2
        if seconds <= 20 {
            return "\(opening) State the full theme by 2 seconds. Give it one clear lift around \(peakStart)–\(peakEnd) seconds and use the remaining time to develop and resolve the phrase. Skip a separate bridge."
        }
        let intro = min(3, max(1, seconds / 24))
        let theme = min(6, max(2, seconds / 16))
        let bridgeStart = seconds * 22 / 100
        let bridgeEnd = seconds * 32 / 100
        let resolve = seconds * 88 / 100
        return """
        \(opening) If an intro is needed, keep it under \(intro) seconds. State the full theme by \(theme) seconds. Keep meaningful arrangement underneath it throughout the opening. If a bridge fits the style, make it a brief contrast around \(bridgeStart)–\(bridgeEnd) seconds. Deliver the first peak or a clear harmonic or textural lift around \(peakStart)–\(peakEnd) seconds. Carry that energy into a developed return with an optional second lift. Begin the natural resolution around \(resolve) seconds.
        """
    }
}

extension MusicGroove {
    fileprivate var descriptionForCloud: String {
        switch self {
        case .fingerpick: return "natural fingerpicked pulse"
        case .shuffle: return "relaxed swung pulse, brushed drums"
        case .rock: return "steady backbeat with live drums"
        case .electronic: return "controlled electronic pulse and kick"
        case .broken: return "a soft, slightly syncopated pocket"
        case .lyrical: return "sparse lyrical phrases and light rhythmic accompaniment"
        case .drone: return "slow rhythmic movement with ample silence"
        case .pulse: return "a restrained repeating ostinato"
        case .orchestral: return "measured orchestral accents with gradual development"
        case .festival: return "lively traditional percussion with clear accents"
        case .waltz: return "a gently lilting waltz pulse"
        case .opening: return "a clear opening accent and short intro phrase"
        case .ending: return "an understated pulse that settles toward the end"
        case .transition: return "one concise rise and landing accent"
        }
    }
}

struct CloudCoverPrompt {
    let work: CoverWork

    func fields(candidate: Int) -> [(String, String)] {
        let emphasis = candidate == 0
            ? "Build around one telling moment or visual detail."
            : "Use a different viewpoint or distance and a different detail that conveys the same meaning."
        let colors: String
        switch work.music.profile.feel {
        case .warm, .calm: colors = "muted warm tones with soft natural highlights"
        case .sad, .eerie, .tense: colors = "deep cool shadows and subdued highlights"
        case .spacious, .focused: colors = "cool tones with soft neutral highlights"
        case .energetic, .playful, .festive: colors = "warm accents and lively contrast"
        }
        let prompt = """
        One original wordless image inspired by this line: \(work.prompt)
        Keep the places, actions, and objects that carry its meaning. \(observedDetails)
        \(emphasis) If the line names a feeling without a scene, express that particular feeling through a trace, gesture, spatial relationship, or material change that belongs to the idea. Choose the medium that makes this clearest. Give the image a readable foreground and use light, texture and intentional negative space to carry the tone. Secondary color direction: \(colors). Keep the focal detail in the middle horizontal band.
        """
        return [("prompt", prompt), ("aspect_ratio", "21:9"), ("output_format", "png"),
                ("negative_prompt", "document, brochure, poster, infographic, presentation slide, book page, newspaper, user interface, columns of text, typography, captions, letters, numbers, logos, watermarks, borders, mockup, cassette, stock gradient wallpaper, decorative wave patterns, malformed anatomy, extra limbs")]
    }

    private var observedDetails: String {
        let reading = work.reading
        let setting: String?
        switch reading.scene {
        case .cafe: setting = "a café"
        case .street: setting = "a street-level scene"
        case .shore: setting = "a waterside scene"
        case .mountain: setting = "a mountain landscape"
        case .forest: setting = "a wooded setting"
        case .room: setting = "an indoor scene"
        case .transit: setting = "a train or transit setting"
        case .garden: setting = "an outdoor garden or green space"
        case .sky: setting = "an outdoor scene with a view of the sky"
        case nil: setting = nil
        }
        let locale = reading.location.map { " in \($0)" } ?? ""
        var direction = setting.map { ["Show \($0)\(locale)."] } ?? []
        if reading.soakedShoes {
            direction.append("Walking through puddles, with rain-soaked shoes and reflections on the wet ground clearly visible.")
        } else if reading.rain {
            direction.append("Show wet surfaces and soft rain reflections where appropriate.")
        }
        if reading.dimAfternoon {
            direction.append("An overcast afternoon so dim it feels like evening.")
        }
        return direction.joined(separator: " ")
    }
}

extension StabilityMedia {
    func cover(_ work: CoverWork, key: String, count: Int) async throws -> BriefCover {
        let prompt = CloudCoverPrompt(work: work)
        var best: (CGImage, Float)?
        var lastError: Error = CloudError.incompatibleImage
        for index in 0..<count {
            do {
                let data = try await image(prompt.fields(candidate: index), key: key)
                try Task.checkCancellation()
                let result = try inspectCover(data)
                if best == nil || result.1 > best!.1 { best = result }
            } catch {
                try Task.checkCancellation()
                lastError = error
                switch error as? CloudError {
                case .incompatibleImage?, .imageText?: continue
                default: break
                }
                break
            }
        }
        guard let best else { throw lastError }
        return BriefCover(image: best.0)
    }

    private func inspectCover(_ data: Data) throws -> (CGImage, Float) {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int,
              let height = properties[kCGImagePropertyPixelHeight] as? Int,
              (600...4096).contains(width), (300...2048).contains(height),
              Double(width) / Double(height) > 2, Double(width) / Double(height) < 2.6,
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
            throw CloudError.incompatibleImage
        }
        let text = VNRecognizeTextRequest()
        text.recognitionLevel = .accurate
        text.recognitionLanguages = try text.supportedRecognitionLanguages().filter {
            ["en-US", "zh-Hans", "zh-Hant"].contains($0)
        }
        text.minimumTextHeight = 0.012
        text.usesLanguageCorrection = false
        try VNImageRequestHandler(cgImage: image).perform([text])
        let lines = text.results ?? []
        let visibleText = lines.contains { result in
            guard let top = result.topCandidates(1).first else { return false }
            return top.confidence >= 0.68 && top.string.filter(\.isLetter).count >= 3
        }
        // Synthesized writing can be illegible and still form the rows of a document.
        let aspect = Double(width) / Double(height)
        let horizontalLines = lines.compactMap { result -> CGRect? in
            let box = result.boundingBox
            guard box.width >= 0.04, box.height <= 0.09, box.width * aspect >= box.height * 2.8,
                  let candidate = result.topCandidates(1).first, candidate.string.count >= 4 else { return nil }
            return box
        }
        let hasTextLayout = horizontalLines.count >= 4 && horizontalLines.contains { reference in
            let rows = horizontalLines.filter {
                abs($0.minX - reference.minX) <= 0.025 && abs($0.midY - reference.midY) <= 0.20
            }.map(\.midY).sorted()
            let distinctRows = rows.reduce(into: [CGFloat]()) { distinct, y in
                if distinct.last.map({ y - $0 >= 0.015 }) ?? true { distinct.append(y) }
            }
            return distinctRows.count >= 3
        }
        guard !visibleText, !hasTextLayout else { throw CloudError.imageText }

        // Contrast is a technical tie-breaker. It cannot assess subject accuracy or anatomy.
        let size = 32
        var pixels = [UInt8](repeating: 0, count: size * size)
        return try pixels.withUnsafeMutableBytes { buffer in
            guard let context = CGContext(data: buffer.baseAddress, width: size, height: size,
                                          bitsPerComponent: 8, bytesPerRow: size,
                                          space: CGColorSpaceCreateDeviceGray(),
                                          bitmapInfo: CGImageAlphaInfo.none.rawValue) else {
                throw CloudError.incompatibleImage
            }
            context.draw(image, in: CGRect(x: 0, y: 0, width: size, height: size))
            let samples = buffer.bindMemory(to: UInt8.self).map { Float($0) / 255 }
            let sum = samples.reduce(0, +)
            let mean = sum / Float(samples.count)
            let spread = samples.reduce(0) { $0 + ($1 - mean) * ($1 - mean) } / Float(samples.count)
            guard spread > 0.0001 else { throw CloudError.incompatibleImage }
            return (image, -abs(spread - 0.065))
        }
    }

    func track(_ request: MusicRequest, storage: PreviewStorage, key: String, count: Int,
               token: Cancellation) async throws -> Take {
        let destination = try storage.prepare()
        let staging = destination.deletingLastPathComponent().appendingPathComponent("candidate.wav")
        defer { storage.discard(staging) }
        let prompt = CloudMusicPrompt(request: request)
        var best: (data: Data, metrics: CloudAudioMetrics, seed: Int)?
        var lastError: Error = CloudError.incompatibleAudio
        for index in 0..<count {
            do {
                let fields = prompt.fields(candidate: index)
                let data = try await audio(fields, key: key)
                try token.check()
                try Self.validateWave(data)
                try data.write(to: staging, options: .atomic)
                let metrics: CloudAudioMetrics
                do { metrics = try CloudAudioMetrics(staging, seconds: request.seconds, token: token) }
                catch {
                    try token.check()
                    throw CloudError.incompatibleAudio
                }
                if best == nil || metrics.score > best!.metrics.score {
                    best = (data, metrics, prompt.seed(candidate: index))
                }
            } catch {
                try Task.checkCancellation()
                try token.check()
                lastError = error
                if case .incompatibleAudio? = error as? CloudError { continue }
                break
            }
        }
        guard let best else { throw lastError }
        try token.check()
        do {
            try best.data.write(to: staging, options: .atomic)
            try best.metrics.master(staging, to: destination, loop: request.loop, token: token)
            storage.discard(staging)
            try storage.validate(destination)
            try token.check()
            var applied = request
            applied.seed = best.seed
            return Take(file: destination, duration: best.metrics.duration, request: applied, peaks: try waveform(of: destination), engine: .cloud)
        } catch {
            storage.discard(destination)
            throw error
        }
    }

    private static func validateWave(_ data: Data) throws {
        guard data.count > 44, data.prefix(4) == Data("RIFF".utf8),
              data.dropFirst(8).prefix(4) == Data("WAVE".utf8) else { throw CloudError.incompatibleAudio }
    }
}

private struct CloudAudioMetrics {
    let duration: Double
    let gain: Float
    let score: Double

    init(_ url: URL, seconds: Int, token: Cancellation) throws {
        let file = try AVAudioFile(forReading: url)
        let format = file.processingFormat
        let duration = Double(file.length) / format.sampleRate
        guard (1...2).contains(format.channelCount), (16_000...96_000).contains(format.sampleRate),
              abs(duration - Double(seconds)) <= max(0.35, Double(seconds) * 0.03),
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 8192) else {
            throw CloudError.incompatibleAudio
        }

        var sum = 0.0
        var peak: Float = 0
        var clipped = 0
        var samples = 0
        var active = 0
        var blocks = 0
        while file.framePosition < file.length {
            try token.check()
            try file.read(into: buffer)
            guard buffer.frameLength > 0, let channels = buffer.floatChannelData else { throw CloudError.incompatibleAudio }
            var blockEnergy = 0.0
            var count = 0
            for c in 0..<Int(format.channelCount) {
                for frame in 0..<Int(buffer.frameLength) {
                    let sample = channels[c][frame]
                    guard sample.isFinite else { throw CloudError.incompatibleAudio }
                    peak = max(peak, abs(sample))
                    if abs(sample) > 0.99 { clipped += 1 }
                    blockEnergy += Double(sample * sample)
                    count += 1
                }
            }
            sum += blockEnergy
            samples += count
            blocks += 1
            if blockEnergy / Double(count) > 0.000032 { active += 1 }
        }
        let rms = sqrt(sum / Double(max(1, samples)))
        let continuity = Double(active) / Double(max(1, blocks))
        let clipRatio = Double(clipped) / Double(max(1, samples))
        guard rms > 0.0008, peak > 0.005, continuity > 0.15, clipRatio < 0.05 else {
            throw CloudError.incompatibleAudio
        }
        self.duration = duration
        gain = min(0.89 / peak, Float(0.10 / rms), 4)
        score = continuity - 12 * clipRatio - abs(duration - Double(seconds)) / Double(seconds)
    }

    func master(_ input: URL, to output: URL, loop: Bool, token: Cancellation) throws {
        let reader = try AVAudioFile(forReading: input)
        let format = reader.processingFormat
        let writer = try AVAudioFile(forWriting: output, settings: [
            AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: format.sampleRate,
            AVNumberOfChannelsKey: format.channelCount, AVLinearPCMBitDepthKey: 16,
            AVLinearPCMIsFloatKey: false
        ])
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 8192) else { throw CloudError.incompatibleAudio }
        let rampFrames = max(1, Int64(format.sampleRate * 0.018))
        while reader.framePosition < reader.length {
            try token.check()
            let start = reader.framePosition
            try reader.read(into: buffer)
            guard buffer.frameLength > 0, let channels = buffer.floatChannelData else { throw CloudError.incompatibleAudio }
            for frame in 0..<Int(buffer.frameLength) {
                let position = start + Int64(frame)
                let edge = min(position, reader.length - 1 - position)
                let ramp = loop ? 1 : min(1, Float(edge) / Float(rampFrames))
                for channel in 0..<Int(format.channelCount) { channels[channel][frame] *= gain * ramp }
            }
            try writer.write(from: buffer)
        }
    }
}
