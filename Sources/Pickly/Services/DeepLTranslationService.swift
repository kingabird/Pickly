import Foundation

struct DeepLConfiguration: Sendable {
    let apiKey: String
    let endpoint: URL

    static func make(apiKey: String) -> DeepLConfiguration? {
        let key = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty, key.utf8.allSatisfy({ (33...126).contains($0) }) else { return nil }
        let host = key.hasSuffix(":fx") ? "api-free.deepl.com" : "api.deepl.com"
        return DeepLConfiguration(apiKey: key, endpoint: URL(string: "https://\(host)/v2/translate")!)
    }
}

enum DeepLTranslationError: LocalizedError, Equatable {
    case missingAPIKey, invalidKey, quota, rateLimited, invalidResponse, service(Int)

    init(status: Int) {
        switch status {
        case 401, 403: self = .invalidKey
        case 456: self = .quota
        case 429: self = .rateLimited
        default: self = .service(status)
        }
    }

    var errorDescription: String? {
        switch self {
        case .missingAPIKey: "请在「设置 → 翻译」保存自己的 DeepL API 密钥，或选择 Apple 系统翻译。"
        case .invalidKey: "DeepL 密钥无效，请在「设置 → 翻译」中更换。"
        case .quota: "DeepL 翻译额度已用完，请检查账户额度。"
        case .rateLimited: "DeepL 请求过于频繁，请稍后重试。"
        case .invalidResponse: "无法读取 DeepL 返回的译文。"
        case .service(let status): "DeepL 暂时无法完成翻译（HTTP \(status)）。"
        }
    }
}

struct DeepLTranslationService {
    private static let session = URLSession(configuration: .ephemeral)

    // The selection and authorization header belong only at the configured endpoint.
    private final class NoRedirect: NSObject, URLSessionTaskDelegate {
        func urlSession(_ session: URLSession, task: URLSessionTask,
                        willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest) async -> URLRequest? { nil }
    }

    var send: @Sendable (URLRequest) async throws -> (Data, URLResponse) = { request in
        try await session.data(for: request, delegate: NoRedirect())
    }

    static func body(_ texts: [String], target: TranslationTarget, source: Locale.Language? = nil) throws -> Data {
        struct RequestBody: Encodable {
            let text: [String]
            let target_lang: String
            let source_lang: String?
        }
        return try JSONEncoder().encode(RequestBody(text: texts, target_lang: target.deepLCode,
                                                    source_lang: source?.languageCode?.identifier.uppercased()))
    }

    func translateBatch(_ texts: [String], target: TranslationTarget,
                        configuration: DeepLConfiguration, source: Locale.Language? = nil) async throws -> [String] {
        let body = try Self.body(texts, target: target, source: source)
        guard texts.count <= 50, body.count <= 128 * 1024 else { throw TranslationFailure.segmentTooLarge }
        var request = URLRequest(url: configuration.endpoint)
        request.httpMethod = "POST"
        request.timeoutInterval = 30
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("DeepL-Auth-Key \(configuration.apiKey)", forHTTPHeaderField: "Authorization")
        request.httpBody = body
        try Task.checkCancellation()
        let (data, response) = try await send(request)
        guard let http = response as? HTTPURLResponse else { throw DeepLTranslationError.invalidResponse }
        guard (200..<300).contains(http.statusCode) else { throw DeepLTranslationError(status: http.statusCode) }
        guard let body = try? JSONDecoder().decode(ResponseBody.self, from: data) else {
            throw DeepLTranslationError.invalidResponse
        }
        return body.translations.map(\.text)
    }

    private struct ResponseBody: Decodable {
        let translations: [Translation]
        struct Translation: Decodable { let text: String }
    }
}
