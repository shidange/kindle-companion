import Foundation

enum DeepSeekError: LocalizedError {
    case missingAPIKey
    case invalidBaseURL
    case invalidResponse
    case httpStatus(Int, String)

    var errorDescription: String? {
        switch self {
        case .missingAPIKey:
            return "还没有配置 DeepSeek API Key。"
        case .invalidBaseURL:
            return "DeepSeek API 地址格式不正确。"
        case .invalidResponse:
            return "DeepSeek 返回了无法识别的响应。"
        case .httpStatus(let code, let body):
            switch code {
            case 401:
                return "DeepSeek API Key 无效或没有权限（401）。"
            case 402:
                return "DeepSeek 账户余额不足（402）。"
            case 429:
                return "请求太频繁，请稍后再试（429）。"
            default:
                let snippet = body.trimmingCharacters(in: .whitespacesAndNewlines).prefix(240)
                return "DeepSeek 请求失败（\(code)）\(snippet.isEmpty ? "" : "：\(snippet)")"
            }
        }
    }
}

struct DeepSeekClient {
    private struct APIMessage: Encodable {
        let role: String
        let content: String
    }

    private struct Thinking: Encodable {
        let type: String
    }

    private struct ChatRequest: Encodable {
        let model: String
        let messages: [APIMessage]
        let stream: Bool
        let max_tokens: Int
        let thinking: Thinking
        let reasoning_effort: String?
        let temperature: Double?
    }

    private struct StreamChunk: Decodable {
        struct Choice: Decodable {
            struct Delta: Decodable {
                let content: String?
            }
            let delta: Delta?
        }
        struct APIError: Decodable {
            let message: String?
        }
        let choices: [Choice]?
        let error: APIError?
    }

    private let session: URLSession

    init() {
        let configuration = URLSessionConfiguration.default
        configuration.timeoutIntervalForRequest = 180
        configuration.timeoutIntervalForResource = 300
        configuration.waitsForConnectivity = true
        self.session = URLSession(configuration: configuration)
    }

    func stream(
        apiKey: String,
        baseURL: String,
        model: DeepSeekModel,
        deepThinking: Bool,
        systemPrompt: String,
        userPrompt: String
    ) -> AsyncThrowingStream<String, Error> {
        if ProcessInfo.processInfo.environment["KINDLE_COMPANION_MOCK_AI"] == "1" {
            return mockStream()
        }

        return AsyncThrowingStream { continuation in
            let key = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !key.isEmpty else {
                continuation.finish(throwing: DeepSeekError.missingAPIKey)
                return
            }

            guard let endpoint = Self.endpoint(from: baseURL) else {
                continuation.finish(throwing: DeepSeekError.invalidBaseURL)
                return
            }

            let body = ChatRequest(
                model: model.rawValue,
                messages: [
                    APIMessage(role: "system", content: systemPrompt),
                    APIMessage(role: "user", content: userPrompt)
                ],
                stream: true,
                max_tokens: 2_200,
                thinking: Thinking(type: deepThinking ? "enabled" : "disabled"),
                reasoning_effort: deepThinking ? "high" : nil,
                temperature: deepThinking ? nil : 0.3
            )

            var request = URLRequest(url: endpoint)
            request.httpMethod = "POST"
            request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.setValue("text/event-stream", forHTTPHeaderField: "Accept")

            do {
                request.httpBody = try JSONEncoder().encode(body)
            } catch {
                continuation.finish(throwing: error)
                return
            }

            let task = Task {
                do {
                    let (bytes, response) = try await session.bytes(for: request)

                    guard let http = response as? HTTPURLResponse else {
                        throw DeepSeekError.invalidResponse
                    }

                    guard (200..<300).contains(http.statusCode) else {
                        var data = Data()
                        for try await byte in bytes {
                            data.append(byte)
                            if data.count >= 8_192 { break }
                        }
                        let body = String(data: data, encoding: .utf8) ?? ""
                        throw DeepSeekError.httpStatus(http.statusCode, body)
                    }

                    for try await line in bytes.lines {
                        if Task.isCancelled { break }

                        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard trimmed.hasPrefix("data:") else { continue }

                        let payload = trimmed.dropFirst(5).trimmingCharacters(in: .whitespaces)
                        if payload == "[DONE]" { break }
                        guard let data = payload.data(using: .utf8) else { continue }

                        let chunk = try? JSONDecoder().decode(StreamChunk.self, from: data)
                        if let message = chunk?.error?.message, !message.isEmpty {
                            throw DeepSeekError.invalidResponse
                        }
                        if let text = chunk?.choices?.first?.delta?.content, !text.isEmpty {
                            continuation.yield(text)
                        }
                    }

                    continuation.finish()
                } catch is CancellationError {
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }

            continuation.onTermination = { _ in
                task.cancel()
            }
        }
    }

    private func mockStream() -> AsyncThrowingStream<String, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                let text = "这一页关注的不是获得更多信息，而是如何把信息转化为自己的判断。作者先指出筛选与理解的重要性，接着把阅读描述成一场与作者的持续对话，最后强调笔记应当重建观点、连接经验。换句话说，阅读的价值在于形成一套可重复使用的思考工具。"
                for character in text {
                    if Task.isCancelled { break }
                    continuation.yield(String(character))
                    try? await Task.sleep(nanoseconds: 18_000_000)
                }
                continuation.finish()
            }
            continuation.onTermination = { _ in
                task.cancel()
            }
        }
    }

    private static func endpoint(from rawBaseURL: String) -> URL? {
        var base = rawBaseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        if base.isEmpty {
            base = AppDefaults.baseURL
        }

        while base.hasSuffix("/") {
            base.removeLast()
        }

        if base.hasSuffix("/chat/completions") {
            return URL(string: base)
        }
        return URL(string: base + "/chat/completions")
    }
}
