import Foundation

enum TrendGenre: String, CaseIterable, Codable, Sendable {
    case acoustic = "原声", lofi = "Lo-fi", ambient = "氛围", electronic = "电子", jazz = "爵士", cinematic = "电影感"

    var query: String {
        switch self {
        case .acoustic: "acoustic music"
        case .lofi: "lofi music"
        case .ambient: "ambient music"
        case .electronic: "electronic music"
        case .jazz: "jazz music"
        case .cinematic: "cinematic music"
        }
    }

    var style: Style {
        switch self {
        case .acoustic: .warm
        case .lofi: .lofi
        case .jazz: .jazz
        case .ambient: .ambient
        case .cinematic: .epic
        case .electronic: .neon
        }
    }
}

enum TrendMood: String, CaseIterable, Codable, Sendable {
    case calm = "平静", uplifting = "轻快", nostalgic = "怀旧", tense = "紧张"

    var query: String {
        switch self {
        case .calm: "calm"
        case .uplifting: "upbeat"
        case .nostalgic: "nostalgic"
        case .tense: "tense"
        }
    }
}

enum TrendInstrument: String, CaseIterable, Codable, Sendable {
    case piano = "钢琴", guitar = "吉他", strings = "弦乐", synth = "合成器", drums = "鼓组"

    var query: String {
        switch self {
        case .piano: "piano"
        case .guitar: "guitar"
        case .strings: "strings"
        case .synth: "synth"
        case .drums: "drums"
        }
    }
}

enum TrendStructure: String, CaseIterable, Codable, Sendable {
    case steady = "平稳铺底", build = "逐步推进", loop = "可循环"
}

enum TrendVocals: String, CaseIterable, Codable, Sendable {
    case instrumental = "纯音乐", vocals = "有人声"
}

struct TrendFeatures: Codable, Equatable, Sendable {
    static let keys = ["C", "C♯", "D", "E♭", "E", "F", "F♯", "G", "A♭", "A", "B♭", "B"]
        .flatMap { ["\($0) 大调", "\($0) 小调"] }

    var genre: TrendGenre?
    var bpm: Int?
    var key: String?
    var mood: TrendMood?
    var instrument: TrendInstrument?
    var structure: TrendStructure?
    var seconds: Int?
    var vocals: TrendVocals?

    var rows: [(String, String?)] {
        [("风格", genre?.rawValue), ("速度", bpm.map { "\($0) BPM" }), ("调性", key), ("情绪", mood?.rawValue),
         ("主要乐器", instrument?.rawValue), ("结构", structure?.rawValue), ("参考时长", seconds.map { "\($0) 秒" }),
         ("原参考人声", vocals?.rawValue)]
    }

    var searchTerms: String {
        [genre?.query, instrument?.query, mood?.query].compactMap { $0 }.joined(separator: " ")
    }

    var generationPrompt: String? {
        let traits = [genre?.rawValue, bpm.map { "\($0) BPM" }, key.flatMap { Self.keys.contains($0) ? $0 : nil },
                      mood?.rawValue, instrument?.rawValue, structure?.rawValue].compactMap { $0 }
        guard !traits.isEmpty else { return nil }
        return "为 vlog 创作纯音乐 BGM。参考以下通用声音特征：\(traits.joined(separator: "、"))。使用新旋律，给口播留空间，无人声。"
    }

    var valid: Bool {
        (bpm.map { (20...300).contains($0) } ?? true) && (seconds.map { (1...7_200).contains($0) } ?? true) &&
            (key.map { Self.keys.contains($0) } ?? true)
    }
}

enum TrendPlatform: String, CaseIterable, Codable, Identifiable {
    case douyin = "抖音", xiaohongshu = "小红书", bilibili = "哔哩哔哩", tiktok = "TikTok", youtube = "YouTube", other = "其他来源"
    var id: String { rawValue }
}

struct TrendRecord: Codable, Identifiable, Equatable {
    var title = ""
    var artist = ""
    var platform: TrendPlatform = .tiktok
    var chart = ""
    var source = ""
    var observedAt = Date.now
    var collectedAt: Date?
    var rank: Int?
    var uses: Int?
    var features = TrendFeatures()
    var authorized: Bool?
    var authorizationNote: String?
    var intake: TrendIntake?
    var importName: String?
    var metrics: [TrendMetric]?
    var observedTimeZone: String?
    var platformTrackID: String?
    var officialTrackLink: Bool?
    var observationID: UUID?
    var confirmedGroup: UUID?

    var stableTrackID: String? {
        guard authorized == true else { return nil }
        if let platformTrackID, !platformTrackID.isEmpty { return "\(platform.rawValue)|id|\(platformTrackID)" }
        if platform == .bilibili, let trackLink, let part = trackLink.split(separator: "/").last {
            return "\(platform.rawValue)|id|\(part)"
        }
        return nil
    }

    var trackLink: String? {
        guard authorized == true else { return nil }
        return TrendLinks.track(source, platform: platform, declaredTrack: officialTrackLink == true)
    }

    var id: String {
        observationID?.uuidString ?? "legacy|\(platform.rawValue)|\(observedAt.timeIntervalSince1970)|\(title)|\(artist)|\(source)|\(chart)"
    }
    var sourceURL: URL? { URL(string: source) }
    var normalizedEvidence: String? { TrendLinks.evidence(source, platform: platform) }
    var observationTimeLabel: String { TrendClock.display(observedAt, offset: observedTimeZone) }
    var intakeLabel: String {
        switch intake {
        case .file: importName.map { "导入文件 · \($0)" } ?? "导入文件"
        case .manual: "手动录入"
        case nil: "历史记录 · 录入方式未记"
        }
    }

    mutating func validate(now: Date = .now) throws {
        guard authorized == true else { throw TrendFailure.message("只有已确认有权记录或导入的数据才可保存。") }
        title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        artist = artist.trimmingCharacters(in: .whitespacesAndNewlines)
        chart = chart.trimmingCharacters(in: .whitespacesAndNewlines)
        source = TrendLinks.pastedURL(source)
        guard !title.isEmpty, title.count <= 160, artist.count <= 120, chart.count <= 100,
              source.count <= 1200, let parts = URLComponents(string: source), parts.scheme?.lowercased() == "https",
              parts.host?.isEmpty == false, parts.user == nil, parts.password == nil,
              observedAt <= now.addingTimeInterval(300), observedAt > .distantPast, features.valid,
              rank.map({ (1...10_000).contains($0) }) ?? true, uses.map({ $0 >= 0 }) ?? true else {
            throw TrendFailure.message("请检查曲名、HTTPS 链接、观察时间与标签范围。")
        }
        guard let observedTimeZone, TrendClock.zone(observedTimeZone) != nil else {
            throw TrendFailure.message("请填写观察时区，例如 +08:00；导入时间须包含时区。")
        }
        guard let storedURL = parts.url?.absoluteString else { throw TrendFailure.message("来源链接无效。") }
        source = storedURL
        var fields = metrics ?? []
        guard fields.count <= 6 else { throw TrendFailure.message("每条观察最多录入 6 项指标。") }
        for index in fields.indices { try fields[index].validate() }
        if rank != nil || uses != nil {
            throw TrendFailure.message("请将旧版 rank／uses 改为 metrics，注明原指标名称、数值与映射口径。")
        }
        if !fields.isEmpty && chart.isEmpty {
            throw TrendFailure.message("记录指标时，请注明榜单、地区、周期或统计口径。")
        }
        metrics = fields
        authorizationNote = authorizationNote?.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (authorizationNote?.count ?? 0) <= 200 else { throw TrendFailure.message("授权说明最多 200 字。") }
        if let rawID = platformTrackID?.trimmingCharacters(in: .whitespacesAndNewlines), !rawID.isEmpty {
            guard rawID.range(of: #"^[A-Za-z0-9_.:-]{1,120}$"#, options: .regularExpression) != nil else {
                throw TrendFailure.message("请填写平台曲目 ID，不在这里粘贴链接。")
            }
            if platform == .bilibili {
                guard rawID.range(of: #"^(BV|av)"#, options: [.regularExpression, .caseInsensitive]) == nil else {
                    throw TrendFailure.message("BV／av 是视频 ID。曲目 ID 请填音频 au 号，或留空。")
                }
                let audioID = rawID.range(of: #"^(au)?[0-9]+$"#, options: [.regularExpression, .caseInsensitive]) != nil
                    ? "au" + rawID.drop(while: \.isLetter) : rawID
                if let linkID = trackLink?.split(separator: "/").last, linkID != audioID {
                    throw TrendFailure.message("曲目 ID 和音频链接指向不同条目，请核对后再保存。")
                }
                platformTrackID = audioID
            } else {
                if platform == .xiaohongshu, normalizedEvidence?.hasSuffix("/\(rawID.lowercased())") == true {
                    throw TrendFailure.message("该 ID 是当前笔记 ID。请填独立的曲目 ID，或留空。")
                }
                platformTrackID = rawID
            }
        } else { platformTrackID = nil }
    }

    func sameObservation(as other: Self) -> Bool {
        var left = self
        var right = other
        left.observationID = nil; right.observationID = nil
        left.collectedAt = nil; right.collectedAt = nil
        left.confirmedGroup = nil; right.confirmedGroup = nil
        if let lhs = left.normalizedEvidence, let rhs = right.normalizedEvidence { left.source = lhs; right.source = rhs }
        return left == right
    }
}

struct TrendTrack: Identifiable {
    let id: String
    let evidence: [TrendRecord]
    var latest: TrendRecord { evidence[0] }
    var needsConfirmation: Bool { id.hasPrefix("single|") }
    var features: TrendFeatures {
        var result = TrendFeatures()
        for item in evidence.filter({ $0.authorized == true }).map(\.features) {
            result.genre = result.genre ?? item.genre
            result.bpm = result.bpm ?? item.bpm
            result.key = result.key ?? item.key
            result.mood = result.mood ?? item.mood
            result.instrument = result.instrument ?? item.instrument
            result.structure = result.structure ?? item.structure
            result.seconds = result.seconds ?? item.seconds
            result.vocals = result.vocals ?? item.vocals
        }
        return result
    }
}

struct TrendCatalog: Codable {
    static let maxBytes = 1_048_576
    var records: [TrendRecord] = []
    var activity: [String] = []

    var tracks: [TrendTrack] {
        var aliases: [String: Set<String>] = [:]
        for row in records {
            if let link = row.trackLink, let id = row.stableTrackID { aliases[link, default: []].insert(id) }
        }
        func naturalKey(_ row: TrendRecord) -> String {
            if let id = row.stableTrackID { return id }
            if let link = row.trackLink {
                let ids = aliases[link, default: []]
                if ids.count == 1, let id = ids.first { return id }
                if ids.isEmpty { return "\(row.platform.rawValue)|url|\(link)" }
            }
            return "single|\(row.id)"
        }
        var confirmed: [String: Set<UUID>] = [:]
        for row in records {
            if let id = row.confirmedGroup { confirmed[naturalKey(row), default: []].insert(id) }
        }
        return Dictionary(grouping: records) { row in
            if let id = row.confirmedGroup { return "manual|\(id.uuidString)" }
            let key = naturalKey(row)
            let groups = confirmed[key, default: []]
            if groups.count == 1, let id = groups.first { return "manual|\(id.uuidString)" }
            return key
        }.map { id, evidence in
            TrendTrack(id: id, evidence: evidence.sorted { ($0.observedAt, $0.id) > ($1.observedAt, $1.id) })
        }.sorted { ($0.latest.observedAt, $0.id) > ($1.latest.observedAt, $1.id) }
    }

    mutating func merge(_ rows: [TrendRecord], intake: TrendIntake, importName: String? = nil,
                        joining trackID: String? = nil) throws -> Int {
        var updated = records
        let members = trackID.flatMap { id in tracks.first { $0.id == id }?.evidence } ?? []
        let memberIDs = Set(members.map(\.id))
        let group = members.first?.confirmedGroup ?? UUID()
        var changes = 0
        for (index, value) in rows.enumerated() {
            var row = value
            row.intake = intake
            row.importName = intake == .file ? importName.map { String($0.prefix(130)) } : nil
            if intake == .manual, row.observedTimeZone == nil { row.observedTimeZone = TrendClock.offset(for: row.observedAt) }
            do { try row.validate() }
            catch { throw TrendFailure.message("第 \(index + 1) 条：\(error.localizedDescription)") }
            if updated.contains(where: { $0.sameObservation(as: row) }) { continue }
            row.collectedAt = .now
            row.observationID = UUID()
            row.confirmedGroup = members.isEmpty ? nil : group
            updated.append(row)
            changes += 1
        }
        guard changes > 0 else { return 0 }
        for index in updated.indices where memberIDs.contains(updated[index].id) { updated[index].confirmedGroup = group }
        guard updated.count <= 800 else { throw TrendFailure.message("观察已达到 800 条上限，现有历史已保留。") }
        records = updated
        return changes
    }

    @discardableResult
    mutating func confirmSameTrack(_ first: String, _ second: String) throws -> String {
        let selected = tracks.filter { $0.id == first || $0.id == second }
        guard selected.count == 2 else { throw TrendFailure.message("请选择两个不同的曲目条目。") }
        let group = UUID()
        let recordIDs = Set(selected.flatMap { $0.evidence.map(\.id) })
        for index in records.indices where recordIDs.contains(records[index].id) { records[index].confirmedGroup = group }
        return "manual|\(group.uuidString)"
    }

    mutating func report(_ message: String, at date: Date = .now) {
        activity = Array((["\(date.formatted(date: .abbreviated, time: .shortened))  \(message)"] + activity).prefix(40))
    }

    static var directory: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Vlog BGM Workbench", isDirectory: true)
            .appendingPathComponent("Trends", isDirectory: true)
    }

    static func read(_ url: URL) throws -> Data {
        let file = try FileHandle(forReadingFrom: url)
        defer { try? file.close() }
        let data = try file.read(upToCount: maxBytes + 1) ?? Data()
        guard data.count <= maxBytes else { throw TrendFailure.message("榜单文件超过 1 MiB。") }
        return data
    }

    static func importJSON(_ url: URL) throws -> [TrendRecord] {
        let data = try read(url)
        guard var values = try JSONSerialization.jsonObject(with: data) as? [[String: Any]], (1...200).contains(values.count) else {
            throw TrendFailure.message("每次支持 1–200 条观察。")
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let raw = try decoder.singleValueContainer().decode(String.self)
            guard let (date, _) = TrendClock.parse(raw) else { throw TrendFailure.message("观察时间须带时区，例如 2026-12-02T11:30:00+08:00。") }
            return date
        }
        for index in values.indices {
            if values[index]["artist"] == nil { values[index]["artist"] = "" }
            if values[index]["chart"] == nil { values[index]["chart"] = "" }
            if values[index]["features"] == nil { values[index]["features"] = [String: Any]() }
            values[index]["collectedAt"] = nil
            values[index]["confirmedGroup"] = nil
            values[index]["observationID"] = nil
        }
        var rows = try decoder.decode([TrendRecord].self, from: JSONSerialization.data(withJSONObject: values))
        for index in values.indices {
            let raw = values[index]["observedAt"] as? String ?? ""
            rows[index].observedTimeZone = TrendClock.parse(raw)?.1
        }
        return rows
    }

    static func load(_ url: URL) throws -> Self {
        guard FileManager.default.fileExists(atPath: url.path) else { return Self() }
        return try JSONDecoder().decode(Self.self, from: read(url))
    }

    func save(_ url: URL) throws {
        let data = try JSONEncoder().encode(self)
        guard data.count <= Self.maxBytes else { throw TrendFailure.message("本地榜单数据超过 1 MiB。") }
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: url, options: .atomic)
    }
}
