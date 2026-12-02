import Foundation

struct Recipe: Codable, Equatable, Sendable {
    static let duration = 5...120
    static let tempos = 40...180
    static let seeds = 0...2_147_483_647

    var style: Style
    var bpm: Int
    var seconds: Int
    var seed: Int
    var loop: Bool

    init(style: Style, bpm: Int? = nil, seconds: Int? = nil, seed: Int = 42, loop: Bool = false) {
        self.style = style
        self.bpm = bpm ?? style.bpm
        self.seconds = seconds ?? style.defaultSeconds
        self.seed = seed
        self.loop = loop
    }

    var isValid: Bool { Self.tempos.contains(bpm) && Self.duration.contains(seconds) && Self.seeds.contains(seed) }
}

struct UserPreset: Codable, Identifiable, Sendable {
    let schema: Int
    let id: UUID
    let name: String
    let recipe: Recipe

    init(name: String, recipe: Recipe) {
        schema = 1
        id = UUID()
        self.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        self.recipe = recipe
    }

    var isValid: Bool {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return schema == 1 && (1...40).contains(trimmed.count) && recipe.isValid &&
            !trimmed.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains)
    }
}

enum PresetFile {
    static let maxBytes = 65_536
    static let maxCount = 24

    static func storeURL() throws -> URL {
        try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
            .appendingPathComponent("local.bgm-workbench", isDirectory: true)
            .appendingPathComponent("presets.json")
    }

    static func read(_ url: URL) throws -> Data {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        let data = try handle.read(upToCount: maxBytes + 1) ?? Data()
        guard data.count <= maxBytes else { throw WorkbenchError.message("预设文件须小于 64 KiB。") }
        return data
    }

    static func loadStore(at location: URL? = nil) throws -> [UserPreset] {
        let file = try location ?? storeURL()
        guard FileManager.default.fileExists(atPath: file.path) else { return [] }
        let entries = try JSONDecoder().decode([UserPreset].self, from: read(file))
        guard entries.count <= maxCount, entries.allSatisfy(\.isValid), Set(entries.map(\.id)).count == entries.count else {
            throw WorkbenchError.message("自定义预设的数据格式无效。")
        }
        return entries
    }

    static func write<T: Encodable>(_ value: T, to url: URL) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(value).write(to: url, options: .atomic)
    }

    static func saveStore(_ entries: [UserPreset], at location: URL? = nil) throws {
        let file = try location ?? storeURL()
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try write(entries, to: file)
    }
}
