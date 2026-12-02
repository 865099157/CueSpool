import AVFoundation
import Darwin
import Foundation

final class PreviewStorage: @unchecked Sendable {
    static let capacity: UInt64 = 64 * 1024 * 1024
    static let maximumTrack: UInt64 = 22 * 1024 * 1024
    static let reserve: Int = 64 * 1024 * 1024
    let directory: URL
    private let manager = FileManager.default
    private var descriptor: Int32 = -1

    init(root: URL? = nil, staleAfter: TimeInterval = 86_400) throws {
        let base = try root ?? manager.url(for: .cachesDirectory, in: .userDomainMask,
                                           appropriateFor: nil, create: true)
            .appendingPathComponent("local.bgm-workbench.v3", isDirectory: true)
        try manager.createDirectory(at: base, withIntermediateDirectories: true)
        Self.reclaim(at: base, olderThan: staleAfter)
        directory = base.appendingPathComponent("session-" + UUID().uuidString, isDirectory: true)
        try manager.createDirectory(at: directory, withIntermediateDirectories: false)
        descriptor = Darwin.open(directory.appendingPathComponent("owner.lock").path,
                                 O_CREAT | O_RDWR | O_NOFOLLOW | O_CLOEXEC, S_IRUSR | S_IWUSR)
        guard descriptor >= 0, flock(descriptor, LOCK_EX | LOCK_NB) == 0 else {
            if descriptor >= 0 { Darwin.close(descriptor); descriptor = -1 }
            try? manager.removeItem(at: directory)
            throw WorkbenchError.message("无法保留试听文件夹。")
        }
    }

    deinit {
        try? manager.removeItem(at: directory)
        if descriptor >= 0 { Darwin.close(descriptor) }
    }

    func prepare() throws -> URL {
        let current = try ownedBytes()
        guard current <= Self.capacity - Self.maximumTrack else {
            throw WorkbenchError.message("试听空间已满。请清理试听版本后再继续。")
        }
        if let available = try? directory.resourceValues(forKeys: [.volumeAvailableCapacityKey]).volumeAvailableCapacity,
           available < Self.reserve + Int(Self.maximumTrack) {
            throw WorkbenchError.message("磁盘空间不足。请释放一些空间，再生成试听。")
        }
        return directory.appendingPathComponent(UUID().uuidString + ".wav")
    }

    func discard(_ url: URL) {
        guard url.deletingLastPathComponent().standardizedFileURL == directory.standardizedFileURL else { return }
        try? manager.removeItem(at: url)
    }

    func ownedBytes() throws -> UInt64 {
        try manager.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.fileSizeKey])
            .reduce(UInt64(0)) { total, file in
                total + UInt64(try file.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0)
            }
    }

    func validate(_ url: URL) throws {
        guard url.deletingLastPathComponent().standardizedFileURL == directory.standardizedFileURL else {
            throw WorkbenchError.message("试听文件位置无效。")
        }
        let size = (try url.resourceValues(forKeys: [.fileSizeKey])).fileSize ?? 0
        guard size > 44, UInt64(size) <= Self.maximumTrack, try ownedBytes() <= Self.capacity else {
            throw WorkbenchError.message("输出文件为空，或超过了试听空间限制。")
        }
        let file = try AVAudioFile(forReading: url)
        guard file.length > 0 else { throw WorkbenchError.message("输出无法作为音频打开。") }
    }

    static func reclaim(at base: URL, olderThan age: TimeInterval) {
        let manager = FileManager.default
        let keys: Set<URLResourceKey> = [.isDirectoryKey, .isSymbolicLinkKey, .contentModificationDateKey]
        guard let files = try? manager.contentsOfDirectory(at: base, includingPropertiesForKeys: Array(keys)) else { return }
        let cutoff = Date().addingTimeInterval(-age)
        for directory in files where directory.lastPathComponent.hasPrefix("session-") {
            guard UUID(uuidString: String(directory.lastPathComponent.dropFirst("session-".count))) != nil,
                  let values = try? directory.resourceValues(forKeys: keys),
                  values.isDirectory == true, values.isSymbolicLink == false,
                  let date = values.contentModificationDate, date < cutoff else { continue }
            let lock = Darwin.open(directory.appendingPathComponent("owner.lock").path,
                                   O_RDWR | O_NOFOLLOW)
            if lock >= 0 {
                if flock(lock, LOCK_EX | LOCK_NB) == 0 { try? manager.removeItem(at: directory) }
                Darwin.close(lock)
            } else if errno == ENOENT {
                try? manager.removeItem(at: directory)
            }
        }
    }
}

struct Take: Identifiable, Sendable {
    let id = UUID()
    let file: URL
    let duration: Double
    let request: MusicRequest
    let peaks: [Float]
    let engine: RenderEngine
}

enum RenderEngine: String, Sendable {
    case cloud = "Stable Audio 3.0 · 云端"
    case sketch = "本地编曲"
    case stableAudio = "Stable Audio · MLX"
}

struct TakeHistory: Sendable {
    private(set) var takes: [Take] = []
    var latest: Take? { takes.first }

    mutating func append(_ take: Take) -> [Take] {
        takes.insert(take, at: 0)
        let evicted = Array(takes.dropFirst(2))
        takes = Array(takes.prefix(2))
        return evicted
    }

    mutating func clear() -> [Take] {
        defer { takes.removeAll() }
        return takes
    }
}

struct AudioEdit: Sendable {
    let source: URL
    let from: Double
    let to: Double
}

enum TakeFactory {
    static func generate(
        _ request: MusicRequest, engine: RenderEngine, modelFolder: URL? = nil, edit: AudioEdit? = nil,
        storage: PreviewStorage, cancellation: Cancellation, progress: (@Sendable (Double) -> Void)? = nil
    ) throws -> Take {
        try cancellation.check()
        let output = try storage.prepare()
        do {
            switch engine {
            case .cloud:
                throw WorkbenchError.message("云端生成需要异步服务。")
            case .sketch:
                guard edit == nil else { throw WorkbenchError.message("本地编曲支持重新生成。局部改段需要 Stable Audio。") }
                try AudioRenderer.render(request, to: output, cancellation: cancellation, progress: progress)
            case .stableAudio:
                guard let modelFolder else { throw WorkbenchError.message("请先选择已经装好的 Stable Audio MLX 文件夹。") }
                try StableAudioWorker.render(request, folder: modelFolder, output: output, edit: edit, cancellation: cancellation)
            }
            try cancellation.check()
            try storage.validate(output)
            let media = try AVAudioFile(forReading: output)
            return Take(file: output, duration: Double(media.length) / media.processingFormat.sampleRate,
                        request: request, peaks: try waveform(of: output), engine: engine)
        } catch {
            storage.discard(output)
            throw error
        }
    }
}

enum StableAudioWorker {
    static func render(_ request: MusicRequest, folder: URL, output: URL, edit: AudioEdit?,
                       cancellation: Cancellation, deadlineSeconds: TimeInterval = 240) throws {
        guard (1...120).contains(request.seconds) else { throw WorkbenchError.message("Stable Audio Small 支持 1–120 秒。") }
        let manager = FileManager.default
        let python = folder.appendingPathComponent(".venv/bin/python")
        let script = folder.appendingPathComponent("scripts/sa3_mlx.py")
        let modelFolder = folder.appendingPathComponent("models/mlx", isDirectory: true)
        var weights = ["t5gemma_f16.npz", "dit_sm-music_f16.npz", "same_s_decoder_f32.npz"]
        if edit != nil { weights.append("same_s_encoder_f32.npz") }
        guard manager.isExecutableFile(atPath: python.path), manager.fileExists(atPath: script.path),
              weights.allSatisfy({ manager.fileExists(atPath: modelFolder.appendingPathComponent($0).path) }) else {
            throw WorkbenchError.message("缺少已安装的 MLX 环境或权重。请选择官方 optimized/mlx 文件夹，可先使用本地编曲。")
        }
        var arguments = [script.path, "--dit", "sm-music", "--decoder", "same-s", "--seconds", String(request.seconds),
                         "--seed", String(request.seed), "--prompt", request.modelPrompt, "--out", output.path]
        if let edit {
            arguments += ["--init-audio", edit.source.path, "--inpaint-range", "\(edit.from),\(edit.to)"]
        }
        let process = Process()
        process.executableURL = python
        process.arguments = arguments
        process.currentDirectoryURL = folder
        var environment = ProcessInfo.processInfo.environment
        for key in ["ANTHROPIC_API_KEY", "GEMINI_API_KEY", "GOOGLE_API_KEY", "HF_TOKEN", "OPENAI_API_KEY"] {
            environment.removeValue(forKey: key)
        }
        environment["HF_HUB_OFFLINE"] = "1"
        environment["HF_HUB_DISABLE_TELEMETRY"] = "1"
        environment["TRANSFORMERS_OFFLINE"] = "1"
        environment["PYTHONDONTWRITEBYTECODE"] = "1"
        process.environment = environment
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try cancellation.check()
        try process.run()
        let deadline = ProcessInfo.processInfo.systemUptime + deadlineSeconds
        while process.isRunning {
            if cancellation.isCancelled || ProcessInfo.processInfo.systemUptime >= deadline {
                process.terminate()
                let grace = ProcessInfo.processInfo.systemUptime + 1
                while process.isRunning && ProcessInfo.processInfo.systemUptime < grace { Thread.sleep(forTimeInterval: 0.04) }
                if process.isRunning { _ = Darwin.kill(process.processIdentifier, SIGKILL) }
                process.waitUntilExit()
                if cancellation.isCancelled { throw CancellationError() }
                throw WorkbenchError.message("模型生成超时。原有试听已保留，可缩短时长后重试。")
            }
            Thread.sleep(forTimeInterval: 0.05)
        }
        process.waitUntilExit()
        guard process.terminationReason == .exit, process.terminationStatus == 0 else {
            throw WorkbenchError.message("Stable Audio 生成失败（退出码 \(process.terminationStatus)）。请检查离线环境和权重。")
        }
    }
}

func exportWAV(from source: URL, to destination: URL) throws {
    let manager = FileManager.default
    let staging = destination.deletingLastPathComponent()
        .appendingPathComponent(".bgm-" + UUID().uuidString + ".tmp")
    defer { try? manager.removeItem(at: staging) }
    try manager.copyItem(at: source, to: staging)
    guard rename(staging.path, destination.path) == 0 else {
        throw WorkbenchError.message("无法写入所选位置 · \(String(cString: strerror(errno)))")
    }
}
