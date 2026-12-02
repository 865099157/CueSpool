import Foundation

enum ClaudePromptClient {
    static func localKey() -> String? {
        ProcessInfo.processInfo.environment["ANTHROPIC_API_KEY"].flatMap { $0.isEmpty ? nil : $0 }
    }

    static func readConfiguration(_ url: URL) throws -> String {
        let file = try FileHandle(forReadingFrom: url)
        defer { try? file.close() }
        let bytes = try file.read(upToCount: 65_537) ?? Data()
        guard bytes.count <= 65_536, let text = String(data: bytes, encoding: .utf8) else {
            throw WorkbenchError.message("请选择 64 KiB 以内的 UTF-8 配置文件。")
        }
        for line in text.split(whereSeparator: \.isNewline) {
            let pieces = line.split(separator: "=", maxSplits: 1)
            guard pieces.count == 2 else { continue }
            let name = pieces[0].trimmingCharacters(in: .whitespaces)
            guard name == "ANTHROPIC_API_KEY" || name == "export ANTHROPIC_API_KEY" else { continue }
            let key = pieces[1].trimmingCharacters(in: CharacterSet.whitespaces.union(CharacterSet(charactersIn: "\"'")))
            if !key.isEmpty { return key }
        }
        throw WorkbenchError.message("配置里没有找到 ANTHROPIC_API_KEY。")
    }

    static let guide = """
    你为 vlog 的纯音乐生成模型改写提示词。保留原意和时长、目标 BPM、主要乐器、限制；补齐能从描述推知的场景、情绪、段落。保留原有语言。只返回一段不超过 180 字的提示词。不要提及具体艺人或现成作品。不要输出解释。
    """

    static func refine(_ input: String, key: String) async throws -> String {
        let url = URL(string: "https://api.anthropic.com/v1/messages")!
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil
        let session = URLSession(configuration: config, delegate: NoRedirect(), delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }
        var request = URLRequest(url: url, timeoutInterval: 35)
        request.httpMethod = "POST"
        request.setValue(key, forHTTPHeaderField: "x-api-key")
        request.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: [
            "model": "claude-sonnet-5-5", "max_tokens": 640, "output_config": ["effort": "low"],
            "system": guide, "messages": [["role": "user", "content": input]]
        ])
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            throw WorkbenchError.message("Claude 请求失败（\(status)）。")
        }
        let body = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        let blocks = body?["content"] as? [[String: Any]] ?? []
        let text = blocks.filter { ($0["type"] as? String) == "text" }
            .compactMap { $0["text"] as? String }.joined(separator: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard body?["stop_reason"] as? String == "end_turn", !text.isEmpty, text.count <= 2_000 else {
            throw WorkbenchError.message("Claude 返回不完整。可保留原提示词继续。")
        }
        return text
    }
}

final class NoRedirect: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}
