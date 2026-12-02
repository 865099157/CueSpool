import AVFoundation
import CoreGraphics
import Foundation

struct VideoSource: Sendable {
    let url: URL
    let seconds: Double

    static func open(_ url: URL) async throws -> VideoSource {
        let asset = AVURLAsset(url: url)
        let duration = try await asset.load(.duration).seconds
        guard duration.isFinite, duration > 0, try await !asset.loadTracks(withMediaType: .video).isEmpty else {
            throw WorkbenchError.message("无法读取视频轨。请选择可播放的 MP4、MOV 或 M4V。")
        }
        return VideoSource(url: url, seconds: duration)
    }

    func coverFrame() async -> CGImage? {
        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: url))
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 800, height: 350)
        let time = CMTime(seconds: min(seconds * 0.15, 1), preferredTimescale: 600)
        return try? await generator.image(at: time).image
    }
}

@MainActor
func previewMix(video: VideoSource, take: Take, start: Double, volume: Float) async throws -> AVPlayerItem {
    let source = AVURLAsset(url: video.url)
    let music = AVURLAsset(url: take.file)
    let timeScale: CMTimeScale = 600
    let offset = min(max(0, start), max(0, video.seconds - 0.1))
    let sourceDuration = min(take.duration, video.seconds - offset)
    let range = CMTimeRange(start: CMTime(seconds: offset, preferredTimescale: timeScale),
                            duration: CMTime(seconds: sourceDuration, preferredTimescale: timeScale))
    guard let videoTrack = try await source.loadTracks(withMediaType: .video).first,
          let musicTrack = try await music.loadTracks(withMediaType: .audio).first else {
        throw WorkbenchError.message("视频或音乐暂时无法播放。")
    }
    let composition = AVMutableComposition()
    guard let targetVideo = composition.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid),
          let targetMusic = composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) else {
        throw WorkbenchError.message("无法建立叠加试听。")
    }
    try targetVideo.insertTimeRange(range, of: videoTrack, at: .zero)
    targetVideo.preferredTransform = try await videoTrack.load(.preferredTransform)
    let sourceTracks = try await source.loadTracks(withMediaType: .audio)
    for track in sourceTracks {
        let available = try await track.load(.timeRange).intersection(range)
        guard available.duration.seconds > 0,
              let target = composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid)
        else { continue }
        try target.insertTimeRange(available, of: track, at: available.start - range.start)
    }
    try targetMusic.insertTimeRange(CMTimeRange(start: .zero, duration: range.duration), of: musicTrack, at: .zero)
    let input = AVMutableAudioMixInputParameters(track: targetMusic)
    input.setVolume(volume, at: .zero)
    let mix = AVMutableAudioMix()
    mix.inputParameters = [input]
    let preview = AVPlayerItem(asset: composition)
    preview.audioMix = mix
    return preview
}

struct VideoAnalysis: Sendable {
    var suggestion: Style
    var seconds: Int
    var brief: String

    static func inspect(_ source: VideoSource, progress: @Sendable (Double) -> Void) async throws -> Self {
        let asset = AVURLAsset(url: source.url)
        let hasAudio = try await !asset.loadTracks(withMediaType: .audio).isEmpty
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 112, height: 72)
        generator.requestedTimeToleranceBefore = CMTime(seconds: 0.14, preferredTimescale: 600)
        generator.requestedTimeToleranceAfter = CMTime(seconds: 0.14, preferredTimescale: 600)
        let count = source.seconds < 5 ? 4 : 8
        var views: [[Float]] = []
        for index in 0..<count {
            try Task.checkCancellation()
            let position = source.seconds * (Double(index) + 0.5) / Double(count)
            let time = CMTime(seconds: position, preferredTimescale: 600)
            if let frame = try? await generator.image(at: time).image, let grid = luminance(frame) { views.append(grid) }
            progress(Double(index + 1) / Double(count))
        }
        try Task.checkCancellation()
        guard !views.isEmpty else {
            throw WorkbenchError.message("视频可读取，但没有取到可分析的画面。请换用常见编码的 MP4/MOV，或改用一句话生成。")
        }

        let brightness = views.map { $0.reduce(0, +) / Float($0.count) }.reduce(0, +) / Float(views.count)
        let differences = zip(views, views.dropFirst()).map { a, b in
            zip(a, b).reduce(Float(0)) { $0 + abs($1.0 - $1.1) } / Float(a.count)
        }
        let difference = differences.isEmpty ? 0 : differences.reduce(0, +) / Float(differences.count)
        let style: Style = difference > 0.18 ? .bright : brightness < 0.26 ? .ambient : difference < 0.06 ? .warm : .lofi
        let motion = difference > 0.18 ? "画面变化较多" : difference < 0.06 ? "画面变化较少" : "画面变化适中"
        let light = brightness < 0.26 ? "偏暗" : brightness > 0.59 ? "偏亮" : "明暗适中"
        let audio = hasAudio ? "有原声轨，配乐留出原声空间" : "未发现原声轨"
        let bounded = min(Double(Recipe.duration.upperBound), max(Double(Recipe.duration.lowerBound), source.seconds.rounded()))
        return Self(suggestion: style, seconds: Int(bounded), brief: "\(motion)、\(light)；\(audio)。")
    }

    private static func luminance(_ image: CGImage) -> [Float]? {
        let width = 20, height = 12
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        let rendered = bytes.withUnsafeMutableBytes { raw -> Bool in
            guard let context = CGContext(data: raw.baseAddress, width: width, height: height, bitsPerComponent: 8,
                                          bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue)
            else { return false }
            context.interpolationQuality = .low
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard rendered else { return nil }
        return stride(from: 0, to: bytes.count, by: 4).map { start in
            (Float(bytes[start]) * 0.2126 + Float(bytes[start + 1]) * 0.7152 + Float(bytes[start + 2]) * 0.0722) / 255
        }
    }
}
