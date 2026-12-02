import AppKit
import AVFoundation
import Foundation

private final class CloudFixture: URLProtocol {
    static var reply: ((URLRequest) -> (Int, Data))?

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        let (status, data) = Self.reply?(request) ?? (500, Data())
        let headers = ["Content-Type": status == 202 ? "application/json" : "application/octet-stream"]
        let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: "HTTP/1.1", headerFields: headers)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        if !data.isEmpty { client?.urlProtocol(self, didLoad: data) }
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

private final class ReplyState: @unchecked Sendable {
    private let lock = NSLock()
    private var requests: [String] = []
    private var photoStatus = 402
    private var musicStatus = 200
    private var textLayout = false
    func configuration(photo: Int, music: Int, textLayout: Bool = false) {
        lock.lock(); defer { lock.unlock() }
        photoStatus = photo
        musicStatus = music
        self.textLayout = textLayout
    }
    func record(_ path: String) -> (Int, Int, Int, Bool) {
        lock.lock(); defer { lock.unlock() }
        requests.append(path)
        return (photoStatus, musicStatus, requests.filter { $0.contains("/results/") }.count, textLayout)
    }
    var paths: [String] {
        lock.lock(); defer { lock.unlock() }
        return requests
    }
}

@main
struct CloudProbe {
    @MainActor static func main() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let wave = root.appendingPathComponent("synthetic-fixture.wav")
        try AudioRenderer.render(MusicRequest(prompt: "fixture", seconds: 12), to: wave)
        let wav = try Data(contentsOf: wave)
        let context = CGContext(data: nil, width: 1008, height: 432, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        context.setFillColor(red: 0.09, green: 0.14, blue: 0.20, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: 1008, height: 432))
        context.setFillColor(red: 0.64, green: 0.41, blue: 0.29, alpha: 1)
        context.fillEllipse(in: CGRect(x: 250, y: 90, width: 430, height: 250))
        let image = NSBitmapImageRep(cgImage: context.makeImage()!).representation(using: .png, properties: [:])!
        let reportedCover = try CommandLine.arguments.dropFirst().first.map {
            try Data(contentsOf: URL(fileURLWithPath: $0))
        }
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [CloudFixture.self]
        let session = URLSession(configuration: config)
        let media = StabilityMedia(session: session, pollInterval: .milliseconds(15))
        let shortPrompt = Dictionary(uniqueKeysWithValues: CloudMusicPrompt(
            request: MusicRequest(prompt: "solo piano, no drums", seconds: 12)
        ).fields(candidate: 0))
        try check(shortPrompt["duration"] == "12" && shortPrompt["prompt"]?.contains("first beat") == true &&
                  shortPrompt["prompt"]?.contains("full theme by 2 seconds") == true &&
                  shortPrompt["prompt"]?.contains("Skip a separate bridge") == true &&
                  shortPrompt["prompt"]?.contains("no percussion") == true,
                  "Short music cue should have immediate substance and one lift")
        let longPrompt = Dictionary(uniqueKeysWithValues: CloudMusicPrompt(
            request: MusicRequest(prompt: "narration bed", seconds: 120)
        ).fields(candidate: 1))
        try check(longPrompt["duration"] == "120" && longPrompt["prompt"]?.contains("brief contrast around 26–38 seconds") == true &&
                  longPrompt["prompt"]?.contains("first peak or a clear harmonic or textural lift around 43–60 seconds") == true,
                  "Long alternate should also request a front-loaded bridge and payoff")
        let loopPrompt = Dictionary(uniqueKeysWithValues: CloudMusicPrompt(
            request: MusicRequest(prompt: "ambient loop", seconds: 8, loop: true)
        ).fields(candidate: 0))
        try check(loopPrompt["prompt"]?.contains("seamless loop with no fade") == true &&
                  loopPrompt["prompt"]?.contains("first beat") == true, "Loop treatment should retain an immediate start and matched ending")
        try check(BriefReading("雾散后露出江边重叠的山，古筝和竹笛").scene == .shore &&
                  BriefReading("心里的海岸，心里慢慢安静").scene == nil &&
                  BriefReading("心里下雨，街角咖啡馆还有灯").scene == .cafe,
                  "Literal scene disappeared, or a metaphor was read as a real scene")
        let rainyWalk = "下午走在伦敦，天色像晚上，鞋子都湿透了"
        let coverPrompt = CloudCoverPrompt(work: CoverWork(prompt: rainyWalk, reading: BriefReading(rainyWalk), music: .lofi))
        let coverFields = Dictionary(uniqueKeysWithValues: coverPrompt.fields(candidate: 0))
        let scenePrompt = coverFields["prompt"] ?? ""
        try check(scenePrompt.hasPrefix("One original wordless image") &&
                  scenePrompt.contains("street-level scene in London") && scenePrompt.contains("rain-soaked shoes") &&
                  scenePrompt.contains("afternoon so dim it feels like evening") &&
                  coverFields["negative_prompt"]?.contains("columns of text") == true,
                  "A rainy walk must become a visible scene and reject document framing")
        let feeling = "想告别却始终没有说出口"
        let feelingFields = Dictionary(uniqueKeysWithValues: CloudCoverPrompt(
            work: CoverWork(prompt: feeling, reading: BriefReading(feeling), music: .ambient)
        ).fields(candidate: 0))
        let feelingPrompt = feelingFields["prompt"] ?? ""
        try check(feelingPrompt.hasPrefix("One original wordless image") && feelingPrompt.contains(feeling) &&
                  feelingPrompt.contains("express that particular feeling through a trace, gesture") &&
                  !feelingPrompt.contains("nonrepresentational"),
                  "An emotional line was routed to generic abstraction")
        for scale in [0.45, 1] {
            let label = CassetteLabelMask.frame(in: CGSize(width: 1110 * scale, height: 405 * scale))
            let mask = CassetteLabelMask().path(in: label)
            for point in [CGPoint(x: 338, y: 211), CGPoint(x: 769, y: 211), CGPoint(x: 550, y: 243)] {
                try check(!mask.contains(CGPoint(x: point.x * scale, y: point.y * scale)),
                          "The label overlapped cassette hardware")
            }
            try check(mask.contains(CGPoint(x: 555 * scale, y: 120 * scale)) &&
                      mask.contains(CGPoint(x: 220 * scale, y: 222 * scale)),
                      "The real label opening was lost")
        }
        let state = ReplyState()
        let job = Data(("{\"id\":\"" + String(repeating: "a", count: 64) + "\"}").utf8)
        CloudFixture.reply = { request in
            guard let path = request.url?.path, request.url?.host == "api.stability.ai",
                  request.value(forHTTPHeaderField: "Authorization") == "Bearer test-fixture" else { return (400, Data()) }
            let (photoStatus, musicStatus, polls, textLayout) = state.record(path)
            switch path {
            case "/v1/user/balance":
                guard request.httpMethod == "GET", request.httpBody == nil else { return (400, Data()) }
                return (200, Data(#"{"credits":9.25}"#.utf8))
            case "/v2beta/audio/stable-audio/text-to-audio":
                guard request.httpMethod == "POST" else { return (400, Data()) }
                return (400...599).contains(musicStatus) ? (musicStatus, Data()) : (202, job)
            case "/v2beta/stable-image/generate/ultra":
                return (photoStatus, photoStatus == 200 ? (textLayout ? reportedCover ?? image : image) : Data())
            case "/v2beta/audio/results/" + String(repeating: "a", count: 64):
                return musicStatus == 202 || polls == 1 ? (202, job) : (200, wav)
            default:
                return (404, Data())
            }
        }
        let studio = Studio(presetsURL: root.appendingPathComponent("presets.json"), previewRoot: root,
                            cloud: media, cloudKey: { "test-fixture" })
        let missing = Studio(presetsURL: root.appendingPathComponent("none.json"), previewRoot: root,
                             cloud: media, cloudKey: { nil })
        defer { studio.releaseSession(); missing.releaseSession() }

        missing.prompt = "傍晚的老街，钢琴和低音提琴"
        missing.create()
        try check(missing.phase == .failed && missing.canRetryGeneration && missing.take == nil &&
                  missing.cloudFailure == .missingKey && state.paths.isEmpty,
                  "Missing configuration fell through or sent requests")
        let balance = try await media.balance(key: "test-fixture")
        try check(balance == 9.25, "Balance enquiry did not return the official credit value")

        studio.prompt = "雨夜的小咖啡馆，一只猫靠窗，深夜爵士"
        studio.seconds = 12
        studio.create()
        try await settle(studio)
        guard let take = studio.take else { throw WorkbenchError.message("Audio was lost after image failure") }
        try check(take.engine == .cloud && take.duration == 12 && studio.currentBriefCover == nil &&
                  studio.phase == .failed && studio.canRetryGeneration && !studio.keptPreviousAudio &&
                  studio.cloudFailure == .http(402) && studio.failureSummary.contains("配图未生成"),
                  "The partial result did not retain the finished cloud audio")
        let mediaFile = (studio.player.currentItem?.asset as? AVURLAsset)?.url
        try check(mediaFile == take.file, "Native player did not open the processed cloud WAV")
        let audioCount = state.paths.filter { $0.hasSuffix("text-to-audio") }.count

        state.configuration(photo: 200, music: 200)
        studio.retryGeneration()
        try await settle(studio)
        try check(studio.phase == .success && studio.take?.id == take.id && studio.cloudFailure == nil &&
                  studio.currentBriefCover != nil &&
                  state.paths.filter { $0.hasSuffix("text-to-audio") }.count == audioCount,
                  "Cover retry submitted another music job or lost the original version")

        if reportedCover != nil {
            let goodCover = studio.currentBriefCover?.id
            studio.prompt = rainyWalk
            state.configuration(photo: 200, music: 200, textLayout: true)
            studio.reworkBrief(.artwork, style: .automatic)
            try await settle(studio)
            try check(studio.cloudFailure == .imageText && studio.canRetryGeneration &&
                      studio.take?.id == take.id && studio.currentBriefCover?.id == goodCover &&
                      state.paths.filter { $0.hasSuffix("text-to-audio") }.count == audioCount,
                      "The reported document-like image passed or replaced a working take")
            print("The reported artwork crop was rejected, preserving the existing audio and cover.")
        }

        state.configuration(photo: 200, music: 401)
        studio.reworkBrief(.music, style: .builtIn(.rock))
        try await settle(studio)
        try check(studio.phase == .failed && studio.take?.id == take.id && studio.keptPreviousAudio &&
                  studio.cloudFailure == .http(401) && studio.failureSummary.contains("密钥"),
                  "Cloud error triggered replacement or hid the reason")

        state.configuration(photo: 200, music: 402)
        studio.retryGeneration()
        try await settle(studio)
        try check(studio.cloudFailure == .http(402) && studio.failureSummary.contains("未生成新音乐") &&
                  studio.take?.id == take.id && studio.keptPreviousAudio,
                  "Insufficient credits did not distinguish the previous take from a new take")

        state.configuration(photo: 200, music: 202)
        studio.retryGeneration()
        try await Task.sleep(for: .milliseconds(60))
        studio.cancel()
        try await settle(studio)
        try check(studio.phase == .cancelled && studio.take?.id == take.id, "Cancelled generation replaced audio")

        print("Cloud contract, 202 polling, WAV mastering and player selection, image OCR path, partial retry, failure, cancellation and no fallback passed with synthetic responses.")
    }

    @MainActor private static func settle(_ studio: Studio) async throws {
        let timeout = Date().addingTimeInterval(10)
        while studio.working && Date() < timeout { try await Task.sleep(for: .milliseconds(25)) }
        try check(!studio.working, "Timed out waiting on fixture requests")
    }

    private static func check(_ condition: Bool, _ message: String) throws {
        if !condition { throw WorkbenchError.message(message) }
    }
}
