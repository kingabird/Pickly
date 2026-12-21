import Foundation
import Translation

enum AppleTranslationService {
    static func configuration(source: Locale.Language, target: Locale.Language) -> TranslationSession.Configuration {
        if #available(macOS 26.4, *) {
            return .init(source: source, target: target, preferredStrategy: .lowLatency)
        }
        return .init(source: source, target: target)
    }

    static func availability(source: Locale.Language, target: Locale.Language) async -> LanguageAvailability.Status {
        let availability: LanguageAvailability
        if #available(macOS 26.4, *) {
            availability = LanguageAvailability(preferredStrategy: .lowLatency)
        } else {
            availability = LanguageAvailability()
        }
        return await availability.status(from: source, to: target)
    }

    static func translate(_ input: [String], session: TranslationSession, simplify: Bool) async throws -> [String] {
        let texts = simplify ? input.map {
            $0.applyingTransform(StringTransform("Traditional-Simplified"), reverse: false) ?? $0
        } : input
        if texts.count == 1 { return [try await session.translate(texts[0]).targetText] }
        let requests = texts.map { TranslationSession.Request(sourceText: $0) }
        return try await session.translations(from: requests).map(\.targetText)
    }
}
