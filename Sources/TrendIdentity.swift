import Foundation

enum TrendIntake: String, Codable {
    case manual = "手动录入", file = "导入文件"
}

enum TrendMetricKind: String, CaseIterable, Codable, Identifiable {
    case rank = "榜单名次", uses = "用曲次数", views = "播放量", heat = "话题热度", other = "其他指标"
    var id: String { rawValue }
}

struct TrendMetric: Codable, Equatable {
    var name = ""
    var value = ""
    var kind: TrendMetricKind = .other

    var number: Decimal? {
        var digits = value.folding(options: [.widthInsensitive], locale: Locale(identifier: "en_US_POSIX"))
        var multiplier = Decimal(1)
        if digits.hasSuffix("万"), kind == .views || kind == .uses { digits.removeLast(); multiplier = 10_000 }
        if digits.hasSuffix("亿"), kind == .views || kind == .uses { digits.removeLast(); multiplier = 100_000_000 }
        if kind == .rank, digits.hasPrefix("第"), digits.hasSuffix("名") { digits = String(digits.dropFirst().dropLast()) }
        digits = digits.trimmingCharacters(in: .whitespaces)
        guard digits.range(of: #"^(?:[0-9]+|[0-9]{1,3}(?:,[0-9]{3})+)(?:\.[0-9]+)?$"#, options: .regularExpression) != nil,
              let parsed = Decimal(string: digits.replacingOccurrences(of: ",", with: ""), locale: Locale(identifier: "en_US_POSIX")) else { return nil }
        if kind == .rank, parsed < 1 || digits.contains(".") { return nil }
        return parsed * multiplier
    }

    mutating func validate() throws {
        name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        value = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, name.count <= 60, !value.isEmpty, value.count <= 60 else {
            throw TrendFailure.message("请为每项指标填写原始名称和数值，每项最多 60 字。")
        }
    }
}

enum TrendClock {
    static func offset(for date: Date, in zone: TimeZone = .current) -> String {
        let value = zone.secondsFromGMT(for: date)
        return String(format: "%@%02d:%02d", value < 0 ? "-" : "+", abs(value) / 3600, abs(value) / 60 % 60)
    }

    static func zone(_ offset: String) -> TimeZone? {
        if offset == "Z" { return TimeZone(secondsFromGMT: 0) }
        guard offset.range(of: #"^(?:[+-](?:0[0-9]|1[0-3]):[0-5][0-9]|[+-]14:00)$"#, options: .regularExpression) != nil,
              let hours = Int(offset.dropFirst().prefix(2)), let minutes = Int(offset.suffix(2)) else { return nil }
        return TimeZone(secondsFromGMT: (offset.hasPrefix("-") ? -1 : 1) * (hours * 3600 + minutes * 60))
    }

    static func parse(_ input: String) -> (Date, String)? {
        guard let segment = input.range(of: #"(?:Z|[+-][0-9]{2}:[0-9]{2})$"#, options: .regularExpression),
              zone(String(input[segment])) != nil else { return nil }
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let fraction = formatter.date(from: input)
        formatter.formatOptions = [.withInternetDateTime]
        guard let date = fraction ?? formatter.date(from: input) else { return nil }
        return (date, String(input[segment]))
    }

    static func display(_ date: Date, offset: String?) -> String {
        guard let offset, let original = zone(offset) else {
            return date.formatted(date: .abbreviated, time: .shortened) + "（原时区未记录）"
        }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = original
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return formatter.string(from: date) + " UTC" + Self.offset(for: date, in: original)
    }
}

enum TrendLinks {
    private static let shortHosts: Set<String> = ["b23.tv", "xhslink.com", "www.xhslink.com", "v.douyin.com", "vm.tiktok.com", "vt.tiktok.com", "youtu.be"]

    static func isShort(_ value: String) -> Bool {
        guard let host = URLComponents(string: value)?.host?.lowercased() else { return false }
        return shortHosts.contains(host)
    }

    static func pastedURL(_ text: String) -> String {
        let direct = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if !direct.contains(where: \.isWhitespace), URLComponents(string: direct)?.host?.isEmpty == false { return direct }
        guard let pattern = try? NSRegularExpression(pattern: #"https://[^\s<>“”‘’「」【】\u3000，。；！、）]+"#),
              let hit = pattern.firstMatch(in: direct, range: NSRange(direct.startIndex..., in: direct)),
              pattern.numberOfMatches(in: direct, range: NSRange(direct.startIndex..., in: direct)) == 1,
              let range = Range(hit.range, in: direct) else { return direct }
        return String(direct[range]).trimmingCharacters(in: CharacterSet(charactersIn: "，。；！、）),;.!"))
    }

    static func evidence(_ input: String, platform: TrendPlatform) -> String? {
        guard let raw = URLComponents(string: input), let host = raw.host?.lowercased(), raw.port == nil || raw.port == 443,
              !isShort(input) else { return nil }
        let path = raw.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        if platform == .bilibili, official(host, domain: "bilibili.com") {
            if matches(path, #"^audio/au[0-9]+$"#) { return "https://www.bilibili.com/\(path)" }
            if matches(path, #"^video/(BV[A-Za-z0-9]+|av[0-9]+)$"#) {
                let page = raw.queryItems?.first { $0.name == "p" }?.value.flatMap(Int.init) ?? 1
                return "https://www.bilibili.com/\(path)" + (page > 1 ? "?p=\(page)" : "")
            }
        }
        if platform == .xiaohongshu, official(host, domain: "xiaohongshu.com"),
           matches(path, #"^(explore|discovery/item)/[0-9a-fA-F]{24}$"#), let note = path.split(separator: "/").last {
            return "https://www.xiaohongshu.com/discovery/item/\(note.lowercased())"
        }
        return nil
    }

    static func track(_ input: String, platform: TrendPlatform, declaredTrack: Bool) -> String? {
        guard let raw = URLComponents(string: input), let host = raw.host?.lowercased(), raw.port == nil || raw.port == 443,
              !isShort(input) else { return nil }
        let path = raw.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        if platform == .bilibili, matches(path, #"^audio/au[0-9]+$"#) { return evidence(input, platform: platform) }
        guard declaredTrack else { return nil }
        if (platform == .douyin && official(host, domain: "douyin.com")) || (platform == .tiktok && official(host, domain: "tiktok.com")) {
            if matches(path, #"^music/[A-Za-z0-9_-]+$"#) { return "https://\(host)/\(path)" }
        }
        if platform == .youtube, host == "music.youtube.com", path == "watch",
           let id = raw.queryItems?.first(where: { $0.name == "v" })?.value, matches(id, #"^[A-Za-z0-9_-]{11}$"#) {
            return "https://music.youtube.com/watch?v=\(id)"
        }
        return nil
    }

    private static func official(_ host: String, domain: String) -> Bool { host == domain || host.hasSuffix(".\(domain)") }

    private static func matches(_ text: String, _ pattern: String) -> Bool {
        text.range(of: pattern, options: .regularExpression) != nil
    }
}
