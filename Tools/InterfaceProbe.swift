import AppKit
import AVFoundation
import Foundation
import ImageIO
import SwiftUI
import UniformTypeIdentifiers

@main
struct InterfaceProbe {
    @MainActor static func main() async throws {
        let app = NSApplication.shared
        app.setActivationPolicy(.prohibited)
        let root = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        let targets = root.appendingPathComponent("captures", isDirectory: true)
        try FileManager.default.createDirectory(at: targets, withIntermediateDirectories: true)
        try verify(DeckFinish.initial == .black, "Default finish")
        let studio = Studio(presetsURL: root.appendingPathComponent("temporary-presets.json"),
                            previewRoot: root.appendingPathComponent("scratch", isDirectory: true))
        try await verifyOneLine(at: root, captures: targets)
        var checked: [String] = []
        try capture("01-空闲", studio, at: targets)
        try verify(studio.phase == .idle && !studio.canGenerate, "Empty prompt")
        studio.prompt = String(repeating: "柔和钢琴、明亮的和声、无人声。", count: 160)
        try capture("02-长文本", studio, at: targets)
        try verify(!studio.canGenerate, "Oversized prompt must not generate")
        studio.prompt = "柔和钢琴，雨后的街道，不要鼓。"
        studio.seconds = 12
        studio.create()
        try verify(studio.phase == .generating, "Progress must begin before rendering")
        try capture("03-生成中", studio, at: targets)
        try await settle(studio)
        try verify(studio.phase == .success && studio.take?.duration == 12, "First take did not render")
        studio.regenerate()
        try await settle(studio)
        let original = studio.history.takes.last
        studio.previousTake()
        try verify(studio.take?.id == original?.id && studio.seed == original?.request.seed, "Undo did not select original version")
        studio.bpm = 97
        studio.loop = true
        try verify(studio.presetModified, "Modified preset indicator")
        try capture("04-专业调整", studio, pro: true, at: targets)
        studio.savePreset(named: "临时验证")
        try verify(!studio.presetModified && studio.baselineName == "临时验证", "Saved preset should become the reference")
        let readback = Studio(presetsURL: root.appendingPathComponent("temporary-presets.json"))
        try verify(readback.presets.first?.recipe.bpm == 97 && readback.presets.first?.recipe.loop == true, "Preset did not persist")
        studio.openVideo(root.appendingPathComponent("broken.mov"))
        try verify(studio.phase == .analysing, "Analysis did not show its initial state")
        try capture("05-解析中", studio, at: targets)
        try await settle(studio)
        try verify(studio.phase == .failed && studio.analysisURL != nil && !studio.canGenerate && studio.take != nil, "Bad film did not expose recovery")
        try capture("06-失败", studio, at: targets)
        studio.retryVideo()
        try await settle(studio)
        try verify(studio.phase == .failed, "Retry did not read same bad file")
        studio.openVideo(root.appendingPathComponent("Long Test.mov"))
        try await settle(studio)
        try verify(studio.phase == .ready && !studio.videoBrief.isEmpty && studio.canGenerate, "Video suggestion not usable")
        try verify(studio.videoCover != nil && (studio.videoCover?.width ?? 0) <= 800, "Bounded cassette cover frame")
        try capture("07-视频建议", studio, at: targets)
        studio.videoBrief = "朝阳，安静钢琴配乐，不要鼓。"
        studio.create()
        try await settle(studio)
        try verify(studio.take?.request.prompt == studio.videoBrief && studio.phase == .success, "Video edit did not reach generator")
        let mixDeadline = Date().addingTimeInterval(4)
        while studio.player.currentItem?.audioMix == nil && Date() < mixDeadline {
            try await Task.sleep(for: .milliseconds(25))
        }
        try verify(studio.player.currentItem?.audioMix != nil, "Player did not receive video and BGM mix")
        studio.togglePlay()
        let playDeadline = Date().addingTimeInterval(4)
        while studio.player.currentTime().seconds < 0.15 && Date() < playDeadline {
            try await Task.sleep(for: .milliseconds(25))
        }
        try verify(studio.player.currentTime().seconds >= 0.15, "Video with BGM did not advance")
        studio.player.pause()
        let trendFolder = root.appendingPathComponent("catalog-ui-\(UUID())", isDirectory: true)
        try FileManager.default.createDirectory(at: trendFolder, withIntermediateDirectories: true)
        let center = TrendCenter(directory: trendFolder)
        try center.add([TrendRecord(title: "试运行观察", artist: "示例", platform: .bilibili,
                                    chart: "界面验证", source: "https://www.bilibili.com/audio/au6789",
                                    features: TrendFeatures(genre: .ambient, bpm: 78), authorized: true,
                                    metrics: [TrendMetric(name: "榜单排名", value: "第14名", kind: .rank)])])
        await center.search("ambient music")
        for finish in DeckFinish.allCases {
            try verify(DeckArtwork.chamber(finish) != nil, "Artwork should load for \(finish)")
            try capture("主题-\(finish.rawValue)-主页", studio, finish: finish, at: targets)
            try capture("主题-\(finish.rawValue)-专业", studio, pro: true, finish: finish, at: targets)
            for showFinder in [false, true] {
                let page = TrendPage(center: center, studio: studio, finish: .constant(finish), showFinder: showFinder)
                    .environment(\.deckFinish, finish)
                let panel = showFinder ? "查找" : "追踪"
                try captureView(page, name: "主题-\(finish.rawValue)-\(panel)", width: 780, height: 585, at: targets)
            }
        }
        if let take = studio.take {
            let output = root.appendingPathComponent("trial.wav")
            try exportWAV(from: take.file, to: output)
            let wav = try AVAudioFile(forReading: output)
            try verify(wav.length > 0 && wav.processingFormat.channelCount == 2, "Readable stereo WAV export")
        } else { throw WorkbenchError.message("No video-generated WAV to export") }
        studio.mode = .text
        studio.engine = .stableAudio
        studio.modelFolder = root.appendingPathComponent("mock-mlx")
        studio.prompt = "slow test for cancellation"
        studio.create()
        try verify(studio.phase == .generating, "Worker state")
        studio.cancel()
        try await settle(studio)
        try verify(studio.phase == .cancelled, "Expected cancelled, received \(studio.phase.rawValue)")
        try verify(studio.take != nil, "Cancelled run discarded current take")
        try capture("08-取消", studio, at: targets)
        studio.releaseSession()
        checked = ["empty/long input", "real renderer start, success and regeneration", "two versions and undo",
                   "preset persistence and deviation", "video analysis initial and editable result",
                   "bad file and retry", "edited video prompt reaches the renderer", "cancellation retains prior work",
                   "black default, three native finishes on four screens, bounded cover frame, A/V playback, WAV export",
                   "one-line concrete and abstract covers, automatic and grouped styles, three independent redo routes"]
        print(checked)
    }

    @MainActor static func verifyOneLine(at root: URL, captures: URL) async throws {
        try verify(Set(MusicCategory.allCases.flatMap(\.styles)) == Set(Style.allCases), "An old music style was lost")
        for text in ["清晨的咖啡馆", "雨夜里的老街", "海边日落", "安静的森林里一只猫", "rainy street"] {
            try verify(BriefReading(text).automaticKind == .concrete, "Concrete classification for \(text)")
        }
        for text in ["莫名的心安", "说不清的怀念", "心里慢慢变平静", "心里下雨", "unexplained calm"] {
            try verify(BriefReading(text).automaticKind == .abstract, "Abstract classification for \(text)")
        }

        let studio = Studio(presetsURL: root.appendingPathComponent("brief-presets.json"),
                            previewRoot: root.appendingPathComponent("scratch", isDirectory: true))
        defer { studio.releaseSession() }
        studio.seconds = 5
        studio.prompt = "清晨的咖啡馆"
        try verify(studio.textStyleChoice == .automatic, "A music style was selected before input")
        studio.create()
        try await settle(studio)
        guard let first = studio.take, let cafe = studio.currentBriefCover else {
            throw WorkbenchError.message("Automatic café take or cover missing")
        }
        try verify(cafe.kind == .concrete && cafe.explanation.contains("咖啡馆") && first.request.style == .warm,
                   "Automatic café result")
        try writeCover(cafe, to: captures.appendingPathComponent("一句话-具体配图.png"))
        try capture("一句话-具体结果", studio, at: captures)

        studio.reworkBrief(.music, style: .builtIn(.bright), cover: .abstract)
        try await settle(studio)
        guard let refreshed = studio.take else { throw WorkbenchError.message("Missing music-only redo") }
        let oldAudio = try Data(contentsOf: first.file)
        let updatedAudio = try Data(contentsOf: refreshed.file)
        try verify(refreshed.id != first.id && refreshed.request.style == .bright && oldAudio != updatedAudio &&
                   studio.currentBriefCover?.id == cafe.id, "Music-only redo overwrote the cover or reused audio")

        studio.reworkBrief(.artwork, style: .builtIn(.ambient), cover: .abstract)
        try await settle(studio)
        let forced = studio.currentBriefCover
        let audioAfterCover = try Data(contentsOf: refreshed.file)
        try verify(studio.take?.id == refreshed.id && studio.take?.request.style == .bright &&
                   audioAfterCover == updatedAudio && forced?.kind == .abstract && forced?.id != cafe.id,
                   "Cover-only redo rewrote music or ignored override")
        studio.previousTake()
        try verify(studio.take?.id == first.id && studio.currentBriefCover?.id == cafe.id,
                   "Returning to the previous take lost its image")

        studio.prompt = "莫名的心安"
        studio.reworkBrief(.both, style: .automatic, cover: .automatic)
        try await settle(studio)
        guard let calm = studio.currentBriefCover else { throw WorkbenchError.message("Missing calm cover") }
        try verify(calm.kind == .abstract && calm.id != forced?.id && studio.take?.request.style == .ambient &&
                   studio.take?.id != refreshed.id && studio.textStyleChoice == .automatic,
                   "Both redo did not generate the abstract artwork and ambient track")
        try writeCover(calm, to: captures.appendingPathComponent("一句话-抽象配图.png"))
        try capture("一句话-抽象结果", studio, at: captures)
        try verify(studio.history.takes.count == 2, "Music history grew beyond two versions")

        studio.reworkBrief(.artwork, style: .automatic, cover: .concrete)
        try await settle(studio)
        try verify(studio.currentBriefCover?.kind == .concrete &&
                   studio.currentBriefCover?.explanation.contains("手动选择") == true, "Manual concrete artwork")
    }

    static func writeCover(_ cover: BriefCover, to destination: URL) throws {
        guard let file = CGImageDestinationCreateWithURL(destination as CFURL, UTType.png.identifier as CFString, 1, nil)
        else { throw WorkbenchError.message("Could not write trial cover") }
        CGImageDestinationAddImage(file, cover.image, nil)
        try verify(CGImageDestinationFinalize(file), "Could not finish trial cover")
    }

    @MainActor static func settle(_ studio: Studio) async throws {
        let end = Date().addingTimeInterval(8)
        while studio.working && Date() < end { try await Task.sleep(for: .milliseconds(20)) }
        try verify(!studio.working, "Studio did not settle")
    }

    static func verify(_ value: Bool, _ label: String) throws {
        if !value { throw WorkbenchError.message(label) }
    }

    @MainActor static func capture(_ name: String, _ studio: Studio, pro: Bool = false,
                                   finish: DeckFinish = .initial, at directory: URL) throws {
        let width = pro ? WorkbenchView.proWidth : WorkbenchView.homeWidth
        let height = pro ? WorkbenchView.proHeight : WorkbenchView.homeHeight
        let content = WorkbenchView(studio: studio, showProfessional: pro, finish: .constant(finish))
        try captureView(content, name: name, width: width, height: height, at: directory)
    }

    @MainActor static func captureView<Content: View>(_ content: Content, name: String, width: CGFloat, height: CGFloat,
                                                     at directory: URL) throws {
        let view = NSHostingView(rootView: content.environment(\.colorScheme, .dark))
        view.appearance = NSAppearance(named: .darkAqua)
        view.frame = CGRect(x: 0, y: 0, width: width, height: height)
        view.layoutSubtreeIfNeeded()
        guard let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: bitmap)
        try bitmap.representation(using: .png, properties: [:])?.write(to: directory.appendingPathComponent(name + ".png"))
    }
}
