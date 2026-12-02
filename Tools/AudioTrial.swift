import AVFoundation
import CryptoKit
import Foundation

@main
struct AudioTrial {
    struct Run: Encodable {
        let file: String
        let prompt: String
        let style: String
        let englishStyle: String
        let tempo: Int
        let requestedSeconds: Int
        let actualSeconds: Double
        let sampleFrames: AVAudioFramePosition
        let seed: Int
        let mood: String
        let instruments: String
        let engine: String
        let sourceVersion: String
        let playerFile: String
        let sha256: String
        let peak: Float
    }

    @MainActor static func main() async throws {
        guard CommandLine.arguments.count == 2 else { throw WorkbenchError.message("Usage: AudioTrial OUTPUT_DIRECTORY") }
        let directory = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let studio = Studio(presetsURL: directory.appendingPathComponent("trial-presets.json"), previewRoot: directory, localComparison: true)
        defer { studio.releaseSession() }
        let cases: [(String, Style, Int)] = [
            ("01-guofeng", .guofeng, 6151), ("02-jazz", .jazz, 6151), ("03-rock", .rock, 6151),
            ("04-electronic", .neon, 6151), ("05-orchestral", .epic, 6151),
            ("06-jazz-seed-42", .jazz, 42), ("07-jazz-seed-48", .jazz, 48),
        ]
        let text = "老城区的一镜到底，纯器乐背景乐"
        var records: [Run] = []
        for (filename, style, seed) in cases {
            studio.chooseStyle(style)
            studio.seconds = 12
            studio.fixedSeed = true
            studio.seed = seed
            studio.prompt = text
            studio.create()
            try await settle(studio)
            guard studio.phase == .success, let take = studio.take,
                  let playingPath = (studio.player.currentItem?.asset as? AVURLAsset)?.url,
                  playingPath == take.file else {
                throw WorkbenchError.message(studio.notice ?? "Result not loaded by native player")
            }
            let request = take.request
            try require(request.style == style && request.bpm == style.bpm && request.seed == seed &&
                        request.seconds == 12 && request.prompt == text, "UI parameters changed on the way to the renderer")
            let output = directory.appendingPathComponent(filename + ".wav")
            try FileManager.default.copyItem(at: take.file, to: output)
            let audio = try AVAudioFile(forReading: output)
            let seconds = Double(audio.length) / audio.processingFormat.sampleRate
            let peak = take.peaks.max() ?? 0
            try require(peak > 0.025 && seconds == 12 && audio.processingFormat.channelCount == 2,
                        "Silent, wrong length or wrong channels")
            records.append(Run(file: output.lastPathComponent, prompt: request.prompt, style: style.rawValue,
                               englishStyle: style.profile.english, tempo: request.bpm, requestedSeconds: request.seconds,
                               actualSeconds: seconds, sampleFrames: audio.length, seed: request.seed,
                               mood: MusicCues(request).feel.rawValue, instruments: style.profile.instruments,
                               engine: take.engine.rawValue, sourceVersion: take.file.lastPathComponent,
                               playerFile: playingPath.lastPathComponent, sha256: try hash(output), peak: peak))
        }
        try require(Set(records.map(\.sha256)).count == records.count &&
                    Set(records.map(\.sourceVersion)).count == records.count, "Duplicate audio or source path")

        let old = studio.take!.id
        studio.engine = .stableAudio
        studio.create()
        try await settle(studio)
        try require(studio.phase == .failed && studio.take?.id == old && studio.notice?.contains("未生成新音轨") == true,
                    "Unavailable model did not surface a failure")
        let explicitError = studio.notice ?? ""

        studio.engine = .sketch
        studio.fixedSeed = false
        studio.create()
        try await settle(studio)
        guard let first = studio.take else { throw WorkbenchError.message("No first automatic take") }
        let firstHash = try hash(first.file)
        studio.regenerate()
        try await settle(studio)
        guard let second = studio.take else { throw WorkbenchError.message("No second automatic take") }
        let secondHash = try hash(second.file)
        try require(first.id != second.id && first.request.seed != second.request.seed && firstHash != secondHash,
                    "Automatic rerender reused the seed or audio")

        studio.fixedSeed = true
        studio.seed = 42
        studio.create()
        try await settle(studio)
        let deterministic = try studio.take.map { try hash($0.file) }
        try require(deterministic == records[5].sha256, "Fixed seed no longer reproduces the same request")
        studio.prompt = "不同的路灯和无人海岸，纯器乐背景乐"
        studio.create()
        try await settle(studio)
        let promptOnly = try studio.take.map { try hash($0.file) }
        try require(promptOnly != deterministic, "Changing just the prompt did not change the audio")
        try require(MusicCues(MusicRequest(prompt: "低声，悬疑")).feel == .eerie &&
                    MusicCues(MusicRequest(prompt: "安静，无鼓、只要背景乐")).drums == false,
                    "Prompt cue not reflected in arrangement")

        let draftStyle = "松弛 Lo-fi"
        let decoded = try JSONDecoder().decode(Style.self, from: JSONEncoder().encode(draftStyle))
        try require(decoded == .lofi && MusicCategory.allCases.flatMap(\.styles).count == 23 &&
                    Set(MusicCategory.allCases.flatMap(\.styles)) == Set(Style.allCases),
                    "Missing style or broken older preset")
        try require(Style.allCases.allSatisfy { $0.profile.tempoRange.contains($0.bpm) &&
                    (5...120).contains($0.defaultSeconds) && !$0.profile.english.isEmpty &&
                    !$0.profile.instruments.isEmpty && $0.profile.isInstrumental }, "Incomplete profile")

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let evidence = try encoder.encode(records)
        try evidence.write(to: directory.appendingPathComponent("runs.json"), options: .withoutOverwriting)
        print("Seven distinct WAVs. Playback path matched for each. Automatic, fixed-seed, prompt-only, failure, categories and legacy styles verified.")
        print(explicitError)
        for item in records {
            print("\(item.file)\t\(item.style)\t\(item.tempo) BPM\t\(item.actualSeconds)s\t\(item.seed)\t\(item.sha256)")
        }
    }

    @MainActor static func settle(_ studio: Studio) async throws {
        let deadline = Date().addingTimeInterval(10)
        while studio.working && Date() < deadline { try await Task.sleep(for: .milliseconds(25)) }
        try require(!studio.working, "Renderer did not settle")
    }

    static func require(_ condition: Bool, _ description: String) throws {
        if !condition { throw WorkbenchError.message(description) }
    }

    static func hash(_ url: URL) throws -> String {
        SHA256.hash(data: try Data(contentsOf: url, options: .mappedIfSafe))
            .map { String(format: "%02x", $0) }.joined()
    }
}
