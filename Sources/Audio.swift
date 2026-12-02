import AVFoundation
import Darwin
import Foundation

enum WorkbenchError: LocalizedError {
    case message(String)
    var errorDescription: String? {
        switch self { case .message(let text): return text }
    }
}

final class Cancellation: @unchecked Sendable {
    private let lock = NSLock()
    private var stopped = false

    func cancel() { lock.lock(); stopped = true; lock.unlock() }
    var isCancelled: Bool {
        lock.lock()
        defer { lock.unlock() }
        return stopped
    }
    func check() throws { if isCancelled { throw CancellationError() } }
}

struct MusicRequest: Sendable {
    var prompt: String
    var style: Style = .warm
    var bpm: Int = 88
    var seconds: Int = 15
    var seed: Int = 42
    var loop = false

    var modelPrompt: String {
        let ending = loop ? "Arrange a loop with a gentle matching start and end." : "End with a gentle natural resolution."
        let profile = style.profile
        let cues = MusicCues(self)
        let lead = (cues.requestedInstrument ?? profile.lead).english
        let drums = cues.drums ? "" : " No percussion."
        return "\(prompt) Instrumental vlog background music, \(profile.english), \(cues.feel.rawValue) mood. Lead with \(lead), with \(profile.harmony.english) in support. Target \(bpm) BPM and \(seconds) seconds; give speech room. \(ending) No vocals or humming.\(drums)"
    }
}

enum AudioRenderer {
    static let rate = 44_100
    static let framesPerBlock = 8_192

    static func render(
        _ request: MusicRequest, to url: URL, cancellation: Cancellation = Cancellation(),
        measureWholeBuffer: Bool = false, progress: (@Sendable (Double) -> Void)? = nil
    ) throws {
        guard (1...600).contains(request.seconds), (40...180).contains(request.bpm) else {
            throw WorkbenchError.message("时长或 BPM 超出支持范围。")
        }
        let writtenFrames = request.seconds * rate
        let payloadSize = writtenFrames * 4
        var header = Data("RIFF".utf8)
        header.appendLE(UInt32(payloadSize + 36))
        header.append(Data("WAVEfmt ".utf8))
        header.appendLE(UInt32(16))
        header.appendLE(UInt16(1))
        header.appendLE(UInt16(2))
        header.appendLE(UInt32(rate))
        header.appendLE(UInt32(rate * 4))
        header.appendLE(UInt16(4))
        header.appendLE(UInt16(16))
        header.append(Data("data".utf8))
        header.appendLE(UInt32(payloadSize))

        let manager = FileManager.default
        guard !manager.fileExists(atPath: url.path),
              manager.createFile(atPath: url.path, contents: nil) else {
            throw WorkbenchError.message("无法创建音频文件 · \(url.lastPathComponent)")
        }
        var success = false
        defer { if !success { try? manager.removeItem(at: url) } }
        let file = try FileHandle(forWritingTo: url)
        defer { try? file.close() }
        try file.write(contentsOf: header)

        var mixer = ProceduralSynth(request)
        var block = [Int16](repeating: 0, count: framesPerBlock * 2)
        #if RESOURCE_BENCHMARK
        var allAudio = Data()
        if measureWholeBuffer { allAudio.reserveCapacity(payloadSize) }
        #endif
        var position = 0
        var reported = 0.0
        while position < writtenFrames {
            try cancellation.check()
            let count = min(framesPerBlock, writtenFrames - position)
            block.withUnsafeMutableBufferPointer { mixer.render(into: $0, start: position, count: count) }
            let data = block.withUnsafeBytes { Data($0.prefix(count * 4)) }
            #if RESOURCE_BENCHMARK
            if measureWholeBuffer { allAudio.append(data) } else { try file.write(contentsOf: data) }
            #else
            try file.write(contentsOf: data)
            #endif
            position += count
            let fraction = Double(position) / Double(writtenFrames)
            if fraction - reported >= 0.05 || position == writtenFrames {
                reported = fraction
                progress?(fraction)
            }
        }
        #if RESOURCE_BENCHMARK
        if measureWholeBuffer { try file.write(contentsOf: allAudio) }
        #endif
        try cancellation.check()
        try file.close()
        success = true
    }
}

func waveform(of url: URL, columns: Int = 96) throws -> [Float] {
    let reader = try AVAudioFile(forReading: url)
    guard reader.length > 0, let block = AVAudioPCMBuffer(pcmFormat: reader.processingFormat, frameCapacity: 768),
          let channel = block.floatChannelData?.pointee else { return [] }
    var peaks: [Float] = []
    for column in 0..<columns {
        reader.framePosition = reader.length * AVAudioFramePosition(column) / AVAudioFramePosition(columns)
        let remaining = reader.length - reader.framePosition
        try reader.read(into: block, frameCount: min(768, AVAudioFrameCount(remaining)))
        let count = Int(block.frameLength)
        let peak = (0..<count).reduce(Float(0)) { max($0, abs(channel[$1])) }
        peaks.append(peak)
    }
    return peaks
}

private extension Data {
    mutating func appendLE<T: FixedWidthInteger>(_ integer: T) {
        var value = integer.littleEndian
        Swift.withUnsafeBytes(of: &value) { append(contentsOf: $0) }
    }
}
