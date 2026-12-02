import Foundation

enum TrendFailure: LocalizedError {
    case message(String), limited(Date)

    var errorDescription: String? {
        switch self {
        case .message(let text): text
        case .limited(let time): "曲库限流，\(time.formatted(date: .omitted, time: .shortened)) 后可重试。"
        }
    }
}

struct FreeCandidate: Identifiable, Codable {
    let id: Int
    let title: String
    let artist: String
    let page: URL
    let license: String
    let licenseURL: URL?
    let rights: Rights
    let verifiedAt: Date
    let attribution: String?
    let matched: [String]
    let position: Int

    enum Rights: String, Codable {
        case attribution, cc0, pending
        var text: String {
            switch self {
            case .attribution: "按该许可可商用 · 需要署名"
            case .cc0: "按该许可可商用 · 无强制署名"
            case .pending: "许可、署名及商用待确认"
            }
        }
    }
}

enum FreeMusic {
    private static let reviewFlags = [
        "License review needed", "License review needed (audio)", "Files with no machine-readable license",
        "Media without a license", "Copyright violations", "Deletion requests", "Media without a source",
    ].map { "Category:\($0)" }

    private struct Response: Decodable {
        var query: Pages?
        var error: APIError?
        struct Pages: Decodable { var pages: [Page] }
        struct APIError: Decodable { var code: String? }
    }

    private struct Page: Decodable {
        let pageid: Int
        let title: String
        let index: Int?
        let imageinfo: [Info]?
        let categories: [Category]?
        struct Category: Decodable { let title: String }
    }

    private struct Info: Decodable {
        let descriptionurl: URL?
        let extmetadata: [String: Metadata]?
        struct Metadata: Decodable { let value: String? }
    }

    static func search(_ query: String) async throws -> [FreeCandidate] {
        let cleaned = try cleanedQuery(query)
        var endpoint = URLComponents(string: "https://commons.wikimedia.org/w/api.php")!
        endpoint.queryItems = [
            .init(name: "action", value: "query"), .init(name: "generator", value: "search"),
            .init(name: "gsrnamespace", value: "6"), .init(name: "gsrlimit", value: "16"),
            .init(name: "gsrsearch", value: "filetype:audio \(cleaned)"), .init(name: "prop", value: "imageinfo|categories"),
            .init(name: "cllimit", value: "500"), .init(name: "clcategories", value: reviewFlags.joined(separator: "|")),
            .init(name: "iiprop", value: "url|extmetadata"), .init(name: "format", value: "json"),
            .init(name: "formatversion", value: "2"), .init(name: "maxlag", value: "5"),
            .init(name: "iiextmetadatafilter", value: "LicenseShortName|LicenseUrl|Artist|Attribution|AttributionRequired|Restrictions|ImageDescription"),
        ]
        var request = URLRequest(url: endpoint.url!, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        request.setValue("VlogBGMWorkbench/0.2 (interactive Wikimedia Commons audio lookup)", forHTTPHeaderField: "User-Agent")
        let (bytes, reply) = try await URLSession.shared.bytes(for: request)
        guard let http = reply as? HTTPURLResponse, http.url?.host == "commons.wikimedia.org" else {
            throw TrendFailure.message("曲库响应来源不明。")
        }
        let retry = http.value(forHTTPHeaderField: "Retry-After")
        if http.statusCode == 429 || (http.statusCode == 503 && retry != nil) {
            throw TrendFailure.limited(retryDate(retry))
        }
        guard http.statusCode == 200 else { throw TrendFailure.message("曲库请求失败（HTTP \(http.statusCode)）。") }
        var data = Data()
        for try await byte in bytes {
            guard data.count < 1_048_576 else { throw TrendFailure.message("曲库返回数据超出上限。") }
            data.append(byte)
        }
        return try decode(data, query: cleaned)
    }

    static func decode(_ data: Data, query: String, at time: Date = .now) throws -> [FreeCandidate] {
        let response = try JSONDecoder().decode(Response.self, from: data)
        if let error = response.error {
            if error.code == "maxlag" || error.code == "ratelimited" {
                throw TrendFailure.limited(time.addingTimeInterval(60))
            }
            throw TrendFailure.message("曲库暂时不能完成此检索。")
        }
        let terms = Array(Set(query.lowercased().split(separator: " ").map(String.init))).sorted()
        let results = (response.query?.pages ?? []).compactMap { entry -> FreeCandidate? in
            guard let info = entry.imageinfo?.first, let page = info.descriptionurl, page.host == "commons.wikimedia.org",
                  page.scheme == "https", page.path.hasPrefix("/wiki/File:") else { return nil }
            let fields = info.extmetadata ?? [:]
            let title = (entry.title as NSString).deletingPathExtension.replacingOccurrences(of: "File:", with: "", options: .anchored)
            let artist = text(fields["Artist"]?.value)
            let license = text(fields["LicenseShortName"]?.value)
            let licensed = fields["LicenseUrl"]?.value.flatMap { raw -> URL? in
                guard var parts = URLComponents(string: raw), ["https", "http"].contains(parts.scheme) else { return nil }
                parts.scheme = "https"
                return parts.url
            }
            let flagged = entry.categories?.contains { reviewFlags.contains($0.title) } ?? false
            let restricted = flagged || !text(fields["Restrictions"]?.value).isEmpty
            let declaration = text(fields["AttributionRequired"]?.value).lowercased()
            let credit = text(fields["Attribution"]?.value)
            let policy = rights(for: licensed, name: license, restricted: restricted, declaration: declaration,
                                credit: credit.isEmpty ? artist : credit)
            let evidence = (title + " " + text(fields["ImageDescription"]?.value, cap: 4_096)).lowercased()
            let matched = terms.filter { evidence.contains($0) }
            let attribution: String?
            if policy == .attribution, let licensed {
                attribution = "\(title) — \(credit.isEmpty ? artist : credit) · \(license) · \(page.absoluteString) · \(licensed.absoluteString)。如已配图同步、剪裁或混音，请注明具体改动。"
            } else {
                attribution = nil
            }
            return FreeCandidate(id: entry.pageid, title: title, artist: artist, page: page,
                                 license: license.isEmpty ? "许可未标明" : license, licenseURL: policy == .pending ? nil : licensed,
                                 rights: policy, verifiedAt: time, attribution: attribution, matched: matched,
                                 position: entry.index ?? .max)
        }.sorted { left, right in
            let l = (left.rights == .pending ? 1 : 0, -left.matched.count, left.position, left.id)
            let r = (right.rights == .pending ? 1 : 0, -right.matched.count, right.position, right.id)
            return l < r
        }
        let verified = results.filter { $0.rights != .pending }.prefix(8)
        let uncertain = results.filter { $0.rights == .pending }.prefix(4)
        return Array(verified) + Array(uncertain)
    }

    private static func rights(for url: URL?, name: String, restricted: Bool, declaration: String,
                               credit: String) -> FreeCandidate.Rights {
        guard !restricted, let url, url.host == "creativecommons.org", ["https", "http"].contains(url.scheme),
              url.user == nil, url.password == nil, url.query == nil else { return .pending }
        var parts = url.pathComponents.filter { $0 != "/" }
        if let tail = parts.last, tail.range(of: #"^(deed|legalcode)(\.[A-Za-z-]+)?$"#, options: .regularExpression) != nil {
            parts.removeLast()
        }
        if parts == ["publicdomain", "zero", "1.0"], ["CC0", "CC0 1.0"].contains(name), declaration != "true" {
            return .cc0
        }
        if parts.count == 3, parts[0] == "licenses", parts[1] == "by", ["3.0", "4.0"].contains(parts[2]),
           name == "CC BY \(parts[2])", declaration != "false", !credit.isEmpty,
           !["unknown", "anonymous", "see below"].contains(credit.lowercased()) {
            return .attribution
        }
        return .pending
    }

    private static func cleanedQuery(_ value: String) throws -> String {
        let safe = String(value.prefix(200).map { $0.isLetter || $0.isNumber || $0 == "-" ? $0 : " " })
        let cleaned = safe.split(separator: " ").prefix(8).joined(separator: " ")
        guard !cleaned.isEmpty, cleaned.count <= 100 else { throw TrendFailure.message("请输入 1–100 字的简短检索词。") }
        return cleaned
    }

    private static func retryDate(_ header: String?) -> Date {
        let earliest = Date.now.addingTimeInterval(60)
        guard let header else { return earliest }
        if let seconds = Double(header), seconds.isFinite { return max(earliest, .now.addingTimeInterval(seconds)) }
        let parser = DateFormatter()
        parser.locale = Locale(identifier: "en_US_POSIX")
        parser.timeZone = TimeZone(secondsFromGMT: 0)
        parser.dateFormat = "EEE, dd MMM yyyy HH:mm:ss zzz"
        return max(earliest, parser.date(from: header) ?? earliest)
    }

    private static func text(_ input: String?, cap: Int = 280) -> String {
        String((input ?? "").prefix(cap * 2))
            .replacingOccurrences(of: "<[^>]+>", with: " ", options: .regularExpression)
            .replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&nbsp;", with: " ")
            .split(whereSeparator: \.isWhitespace).joined(separator: " ")
            .prefix(cap).description
    }
}
