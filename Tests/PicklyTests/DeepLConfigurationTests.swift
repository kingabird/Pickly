import Foundation
import Testing
@testable import Pickly

struct DeepLConfigurationTests {
    @Test func freeKeysUseTheFreeEndpoint() throws {
        let configuration = try #require(DeepLConfiguration.make(apiKey: "test-key:fx"))
        #expect(configuration.endpoint.host == "api-free.deepl.com")
    }

    @Test func proKeysUseTheProEndpoint() throws {
        let configuration = try #require(DeepLConfiguration.make(apiKey: "test-key"))
        #expect(configuration.endpoint.host == "api.deepl.com")
    }

    @Test func missingKeyProducesNoConfiguration() {
        #expect(DeepLConfiguration.make(apiKey: "  ") == nil)
    }

    @Test func rejectsHeaderInjection() {
        #expect(DeepLConfiguration.make(apiKey: "bad\r\nkey") == nil)
    }

    @Test func engineAndTargetAreExplicitPreferences() throws {
        let name = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        #expect(TranslationOptions(defaults: defaults).engine == .apple)
        #expect(TranslationOptions(defaults: defaults).target == nil)
        defaults.set("deepL", forKey: TranslationOptions.engineKey)
        let automatic = TranslationOptions(defaults: defaults)
        let traditional = Locale.Language(identifier: "zh-Hant")
        #expect(automatic.resolvedTarget(for: traditional).deepLCode == "EN-US")
        #expect(automatic.resolvedTarget(for: Locale.Language(identifier: "ja")).deepLCode == "ZH-HANS")
        defaults.set("zh-Hans", forKey: TranslationOptions.targetKey)
        #expect(TranslationOptions(defaults: defaults).resolvedTarget(for: traditional) == .chinese)
        defaults.set("en", forKey: TranslationOptions.targetKey)
        #expect(TranslationOptions(defaults: defaults).engine == .deepL)
        let target = try #require(TranslationOptions(defaults: defaults).target)
        let data = try DeepLTranslationService.body(["你好"], target: target)
        let object = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(object["target_lang"] as? String == "EN-US")
        #expect(object["preserve_formatting"] == nil)
    }

    @Test func classifiesServiceResponses() {
        #expect(DeepLTranslationError(status: 403) == .invalidKey)
        #expect(DeepLTranslationError(status: 456) == .quota)
        #expect(DeepLTranslationError(status: 429) == .rateLimited)
        #expect(DeepLTranslationError(status: 503) == .service(503))
    }
}

extension DeepLConfigurationTests {
    @Test func decodesOrderedResultsWithoutCallingDeepL() async throws {
        let config = try #require(DeepLConfiguration.make(apiKey: "test-key:fx"))
        let service = DeepLTranslationService { request in
            #expect(request.url == config.endpoint)
            #expect(request.httpMethod == "POST")
            #expect(request.value(forHTTPHeaderField: "Authorization") == "DeepL-Auth-Key test-key:fx")
            let body = try #require(request.httpBody)
            let json = try #require(try JSONSerialization.jsonObject(with: body) as? [String: Any])
            #expect(json["text"] as? [String] == ["First", "Second"])
            #expect(json["target_lang"] as? String == "ZH-HANS")
            let response = try #require(HTTPURLResponse(url: config.endpoint, statusCode: 200, httpVersion: nil, headerFields: nil))
            return (Data(#"{"translations":[{"text":"第一"},{"text":"第二"}]}"#.utf8), response)
        }
        let result = try await service.translateBatch(["First", "Second"], target: .chinese, configuration: config)
        #expect(result == ["第一", "第二"])
    }

    @Test func rejectsOversizedPayloadBeforeSending() async throws {
        let config = try #require(DeepLConfiguration.make(apiKey: "test-key"))
        let service = DeepLTranslationService { _ in
            Issue.record("Oversized requests must remain local")
            throw URLError(.badURL)
        }
        await #expect(throws: TranslationFailure.self) {
            try await service.translateBatch([String(repeating: "测", count: 48_000)], target: .english, configuration: config)
        }
    }
}

extension DeepLConfigurationTests {
    @Test func sendsSourceOnlyForManualCorrections() throws {
        for source in [nil, TranslationTarget.english.language, TranslationTarget.chinese.language] {
            let data = try DeepLTranslationService.body(["text"], target: .japanese, source: source)
            let object = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
            #expect(object["source_lang"] as? String == source?.languageCode?.identifier.uppercased())
        }
    }
}
