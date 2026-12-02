import AVFoundation
import Darwin
import Foundation

func require(_ condition: Bool, _ detail: String) throws {
    if !condition { throw WorkbenchError.message(detail) }
}

func resident() -> UInt64 {
    var info = mach_task_basic_info()
    var count = mach_msg_type_number_t(MemoryLayout<mach_task_basic_info>.size / MemoryLayout<natural_t>.size)
    let result = withUnsafeMutablePointer(to: &info) {
        $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
            task_info(mach_task_self_, task_flavor_t(MACH_TASK_BASIC_INFO), $0, &count)
        }
    }
    return result == KERN_SUCCESS ? info.resident_size : 0
}

@main
enum RuntimeProbe {
    static func main() async throws {
        let args = CommandLine.arguments
        let root = URL(fileURLWithPath: args[2], isDirectory: true)
        let fm = FileManager.default
        let start = ProcessInfo.processInfo.systemUptime
        var result: [String: Any] = ["mode": args[1], "initial_rss": resident()]
        switch args[1] {
        case "whole", "stream":
            let output = root.appendingPathComponent("render.wav")
            try AudioRenderer.render(MusicRequest(prompt: "soft keys", seconds: 360), to: output,
                                     measureWholeBuffer: args[1] == "whole")
            result["bytes"] = (try output.resourceValues(forKeys: [.fileSizeKey])).fileSize
            result["duration"] = try duration(output)
        case "retained", "rolling", "soak":
            let store = try PreviewStorage(root: root)
            var history = TakeHistory()
            var snapshots: [UInt64] = []
            var highWater: UInt64 = 0
            for index in 0..<24 {
                let request = MusicRequest(prompt: "piano", style: .lofi, bpm: 80, seconds: 30, seed: 40 + index)
                if args[1] != "retained" {
                    let take = try TakeFactory.generate(request, engine: .sketch, storage: store, cancellation: Cancellation())
                    highWater = max(highWater, try store.ownedBytes())
                    for retired in history.append(take) { store.discard(retired.file) }
                } else {
                    // Reference with the same renderer and intake but no cache policy.
                    let output = store.directory.appendingPathComponent("\(index).wav")
                    try AudioRenderer.render(request, to: output)
                    _ = try waveform(of: output)
                    highWater = max(highWater, try store.ownedBytes())
                }
                if index == 2 || index == 11 || index == 23 { snapshots.append(resident()) }
                if args[1] == "soak", index < 23 { try await Task.sleep(for: .milliseconds(2650)) }
            }
            let finalBytes = try store.ownedBytes()
            result["cached_bytes"] = finalBytes
            result["disk_high_water_bytes"] = highWater
            result["rss_after_3_12_24"] = snapshots
            result["cached_wavs"] = try wavCount(store)
            if args[1] != "retained" {
                for take in history.clear() { store.discard(take.file) }
                try require(try store.ownedBytes() == 0, "Clear left bytes")
            }
        case "edge":
            try await edgeCases(root, fm: fm)
            result["checked"] = ["120-second WAV, export byte equality and replacement", "async cancellation and partial cleanup",
                                 "oversized take and 64 MiB quota", "stale/live session retention",
                                 "1 GiB sparse MOV metadata and audio/video composition; corrupt MOV",
                                 "sampled video suggestion and preset JSON input validation",
                                 "MLX subprocess arguments, offline flags, timeout and missing files (fixture)"]
        default: throw WorkbenchError.message("Unknown mode")
        }
        result["final_rss"] = resident()
        result["seconds"] = ProcessInfo.processInfo.systemUptime - start
        let json = try JSONSerialization.data(withJSONObject: result, options: .sortedKeys)
        print(String(decoding: json, as: UTF8.self))
    }

    static func wavCount(_ store: PreviewStorage) throws -> Int {
        try FileManager.default.contentsOfDirectory(at: store.directory, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "wav" }.count
    }

    static func duration(_ file: URL) throws -> Double {
        let reader = try AVAudioFile(forReading: file)
        return Double(reader.length) / reader.processingFormat.sampleRate
    }

    static func edgeCases(_ root: URL, fm: FileManager) async throws {
        let store = try PreviewStorage(root: root)
        let abandoned = root.appendingPathComponent("session-" + UUID().uuidString, isDirectory: true)
        try fm.createDirectory(at: abandoned, withIntermediateDirectories: false)
        let old = Date(timeIntervalSinceNow: -90_000)
        try fm.setAttributes([.modificationDate: old], ofItemAtPath: abandoned.path)
        try fm.setAttributes([.modificationDate: old], ofItemAtPath: store.directory.path)
        PreviewStorage.reclaim(at: root, olderThan: 86_400)
        try require(!fm.fileExists(atPath: abandoned.path) && fm.fileExists(atPath: store.directory.path), "Stale/live prefix cleanup")
        let testTake = try TakeFactory.generate(MusicRequest(prompt: "No drums", seconds: 120), engine: .sketch,
                                                storage: store, cancellation: Cancellation())
        try require(testTake.duration == 120 && testTake.peaks.count == 96 && testTake.peaks.contains(where: { $0 > 0.02 }),
                    "Length or wave samples")
        let exported = root.appendingPathComponent("User Export.wav")
        try Data("existing".utf8).write(to: exported)
        try exportWAV(from: testTake.file, to: exported)
        try require(fm.contentsEqual(atPath: exported.path, andPath: testTake.file.path), "Export changed bytes")

        let partial = try store.prepare()
        let token = Cancellation()
        let background = Task.detached {
            try AudioRenderer.render(MusicRequest(prompt: "", seconds: 600), to: partial, cancellation: token)
        }
        let deadline = Date().addingTimeInterval(3)
        while !fm.fileExists(atPath: partial.path) && Date() < deadline { try? await Task.sleep(for: .milliseconds(1)) }
        token.cancel()
        do { try await background.value; throw WorkbenchError.message("Expected cancellation") }
        catch is CancellationError {}
        try require(!fm.fileExists(atPath: partial.path), "Partial audio remained")

        let oversized = try store.prepare()
        _ = fm.createFile(atPath: oversized.path, contents: nil)
        let over = try FileHandle(forWritingTo: oversized)
        try over.truncate(atOffset: PreviewStorage.maximumTrack + 1)
        try over.close()
        do { try store.validate(oversized); throw WorkbenchError.message("Oversize accepted") }
        catch let WorkbenchError.message(detail) { try require(detail.contains("超过"), detail) }
        let filling = store.directory.appendingPathComponent("test-space")
        _ = fm.createFile(atPath: filling.path, contents: nil)
        let fill = try FileHandle(forWritingTo: filling)
        try fill.truncate(atOffset: PreviewStorage.capacity / 2)
        try fill.close()
        do { _ = try store.prepare(); throw WorkbenchError.message("Over-quota scratch accepted") }
        catch let WorkbenchError.message(detail) { try require(detail.contains("已满"), detail) }
        store.discard(oversized)
        store.discard(filling)

        let rawVideo = root.appendingPathComponent("Long Test.mov")
        try await writeVideo(rawVideo)
        let handle = try FileHandle(forWritingTo: rawVideo)
        let end = try handle.seekToEnd()
        let atomBytes: UInt32 = 1_073_741_824
        var atomSize = atomBytes.bigEndian
        try handle.write(contentsOf: Data(bytes: &atomSize, count: 4) + Data("free".utf8))
        try handle.truncate(atOffset: end + UInt64(atomBytes))
        try handle.close()
        let source = try await VideoSource.open(rawVideo)
        try require(source.seconds > 2.0, "MOV metadata duration missing")
        let advice = try await VideoAnalysis.inspect(source) { _ in }
        try require(advice.suggestion == .warm && advice.seconds == 5 && advice.brief.contains("未发现原声轨"), "Video observations wrong")

        let presetURL = root.appendingPathComponent("User Preset.json")
        let preset = UserPreset(name: "原声样式", recipe: Recipe(style: .warm, bpm: 94, seconds: 18, seed: 51, loop: true))
        try PresetFile.write(preset, to: presetURL)
        let restored = try JSONDecoder().decode(UserPreset.self, from: PresetFile.read(presetURL))
        try require(restored.isValid && restored.recipe == preset.recipe, "Preset JSON round trip changed values")
        try require(!UserPreset(name: "无效试例", recipe: Recipe(style: .warm, bpm: 200)).isValid, "Invalid tempo accepted")
        try Data(count: PresetFile.maxBytes + 1).write(to: presetURL)
        do { _ = try PresetFile.read(presetURL); throw WorkbenchError.message("oversized JSON accepted") }
        catch let WorkbenchError.message(detail) { try require(detail.contains("64 KiB"), detail) }
        let item = try await previewMix(video: source, take: testTake, start: 0.5, volume: 0.3)
        let mixDuration = try await item.asset.load(.duration).seconds
        let mixedAudio = try await item.asset.loadTracks(withMediaType: .audio)
        try require(mixDuration > 1.8 && mixDuration < 3 && !mixedAudio.isEmpty, "A/V composition duration or tracks")
        let corrupt = root.appendingPathComponent("broken.mov")
        try Data("not movie".utf8).write(to: corrupt)
        var rejected = false
        do { _ = try await VideoSource.open(corrupt) } catch { rejected = true }
        try require(rejected, "Corrupt input accepted")

        let stable = root.appendingPathComponent("mock-mlx")
        for part in [".venv/bin", "scripts", "models/mlx"] {
            try fm.createDirectory(at: stable.appendingPathComponent(part), withIntermediateDirectories: true)
        }
        let executable = stable.appendingPathComponent(".venv/bin/python")
        let script = stable.appendingPathComponent("scripts/sa3_mlx.py")
        try Data().write(to: script)
        for weight in ["t5gemma_f16.npz", "dit_sm-music_f16.npz", "same_s_decoder_f32.npz", "same_s_encoder_f32.npz"] {
            try Data().write(to: stable.appendingPathComponent("models/mlx/" + weight))
        }
        try fm.copyItem(at: exported, to: stable.appendingPathComponent("fixture.wav"))
        let mock = """
        #!/bin/sh
        [ "$HF_HUB_OFFLINE" = 1 ] && [ "$TRANSFORMERS_OFFLINE" = 1 ] &&
            [ "$HF_HUB_DISABLE_TELEMETRY" = 1 ] || exit 11
        while [ "$#" -gt 0 ]; do
            case "$1" in
                --out) shift; OUT="$1";;
                --seed) shift; [ "$1" = 42 ] || exit 12;;
                --init-audio) shift; [ -f "$1" ] || exit 13;;
                --inpaint-range) shift; [ "$1" = 5.0,9.0 ] || exit 14;;
                --prompt) shift; case "$1" in slow*) exec /bin/sleep 12;; esac;;
            esac
            shift
        done
        cp fixture.wav "$OUT"
        """
        try mock.write(to: executable, atomically: true, encoding: .utf8)
        try fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: executable.path)
        let modelTake = try TakeFactory.generate(MusicRequest(prompt: "test", seconds: 120), engine: .stableAudio,
                                                modelFolder: stable,
                                                edit: AudioEdit(source: testTake.file, from: 5, to: 9),
                                                storage: store, cancellation: Cancellation())
        try require(modelTake.duration == 120, "Mock WAV was not consumed")
        let timeoutOutput = root.appendingPathComponent("timeout.wav")
        do {
            try StableAudioWorker.render(MusicRequest(prompt: "slow"), folder: stable, output: timeoutOutput,
                                         edit: nil, cancellation: Cancellation(), deadlineSeconds: 0.15)
            throw WorkbenchError.message("Expected worker timeout")
        } catch let WorkbenchError.message(detail) { try require(detail.contains("超时"), detail) }
        try fm.removeItem(at: script)
        let before = try wavCount(store)
        do {
            _ = try TakeFactory.generate(MusicRequest(prompt: "missing"), engine: .stableAudio,
                                         modelFolder: stable, storage: store, cancellation: Cancellation())
            throw WorkbenchError.message("Missing preflight not detected")
        } catch let WorkbenchError.message(detail) { try require(detail.contains("缺少"), detail) }
        try require(try wavCount(store) == before, "Unsuccessful worker polluted cache")
    }

    static func writeVideo(_ url: URL) async throws {
        let writer = try AVAssetWriter(outputURL: url, fileType: .mov)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: 320, AVVideoHeightKey: 180
        ])
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA
        ])
        writer.add(input)
        try require(writer.startWriting(), writer.error?.localizedDescription ?? "writer start")
        writer.startSession(atSourceTime: .zero)
        for frame in 0..<72 {
            while !input.isReadyForMoreMediaData { try await Task.sleep(for: .milliseconds(3)) }
            let pool = adaptor.pixelBufferPool!
            var image: CVPixelBuffer?
            CVPixelBufferPoolCreatePixelBuffer(nil, pool, &image)
            guard let image else { throw WorkbenchError.message("No video image") }
            CVPixelBufferLockBaseAddress(image, [])
            let color = UInt32(0xff2d574a) + UInt32(frame) * 32
            let height = CVPixelBufferGetHeight(image)
            let stride = CVPixelBufferGetBytesPerRow(image) / 4
            CVPixelBufferGetBaseAddress(image)!.assumingMemoryBound(to: UInt32.self)
                .update(repeating: color, count: height * stride)
            CVPixelBufferUnlockBaseAddress(image, [])
            try require(adaptor.append(image, withPresentationTime: CMTime(value: Int64(frame), timescale: 24)), "Video frame append")
        }
        input.markAsFinished()
        await writer.finishWriting()
        try require(writer.status == .completed, writer.error?.localizedDescription ?? "Video did not finish")
    }
}
