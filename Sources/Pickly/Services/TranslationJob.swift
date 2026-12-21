import Combine
import Foundation
import Translation

@MainActor
final class TranslationJob: ObservableObject {
    enum Phase: Equatable {
        case preparing, download, translating, cancelled, failed(String), complete
    }

    private var context: SelectedTextContext?
    let options: TranslationOptions
    @Published private(set) var source: String
    @Published private(set) var phase = Phase.preparing
    @Published private(set) var attempt = 0
    @Published private(set) var layout: TranslationLayout?
    @Published private(set) var sourceLanguage: Locale.Language?
    @Published private(set) var target: TranslationTarget?
    private(set) var manualSource: Locale.Language?
    private var manualTarget: TranslationTarget?
    private var pairedOutput: String?
    private(set) var appleSource: Locale.Language?

    init(context: SelectedTextContext, options: TranslationOptions = TranslationOptions()) {
        self.context = context
        self.options = options
        manualTarget = options.target
        target = options.target
        source = context.sourceText
    }

    var output: String { pairedOutput ?? layout?.output ?? "" }
    var progress: Double {
        guard let layout, layout.count > 0 else { return 0 }
        return Double(layout.completed) / Double(layout.count)
    }

    func changeTarget(to language: TranslationTarget) {
        guard language != target else { return }
        manualTarget = language
        target = language
        restart()
    }

    func changeSource(to language: Locale.Language?) {
        guard language != manualSource else { return }
        manualSource = language
        sourceLanguage = language
        target = manualTarget
        restart()
    }

    var reverseTarget: TranslationTarget? {
        guard phase == .complete, let sourceLanguage, let target, !output.isEmpty,
              !sourceLanguage.isEquivalent(to: target.language) else { return nil }
        return TranslationTarget.allCases.first {
            $0.language.isEquivalent(to: sourceLanguage)
        }
    }

    // Reuse the completed pair locally. A second swap restores the exact selection,
    // including whitespace, without a second request or a lossy round trip.
    func swapLanguages() {
        guard let reverseTarget, let target else { return }
        let previous = source
        source = output
        pairedOutput = previous
        manualSource = target.language
        sourceLanguage = manualSource
        manualTarget = reverseTarget
        self.target = reverseTarget
        appleSource = nil
        layout = nil
        attempt += 1
    }

    private func restart() {
        pairedOutput = nil
        appleSource = nil
        layout?.resetTranslation()
        phase = .preparing
        attempt += 1
    }

    func cancel() {
        guard phase == .preparing || phase == .translating || phase == .download else { return }
        phase = .cancelled
        attempt += 1
    }

    func retry() {
        switch phase {
        case .failed, .cancelled: break
        default: return
        }
        phase = .preparing
        attempt += 1
    }

    func download() {
        guard phase == .download else { return }
        phase = .translating
    }

    func prepare(attempt id: Int,
                 availability: (Locale.Language, Locale.Language) async -> LanguageAvailability.Status
                    = AppleTranslationService.availability) async {
        guard phase == .preparing, id == attempt else { return }
        do {
            if layout == nil {
                let original: String
                if let context {
                    original = await context.paragraphs?.restore(context.sourceText) ?? context.sourceText
                } else {
                    original = source
                }
                try check(id)
                let parsed = await Self.parse(original, maxPartBytes: batchBytes)
                try check(id)
                self.context = nil
                source = original
                layout = parsed
            }
            guard let layout, !layout.isComplete else { phase = .complete; return }
            if sourceLanguage == nil {
                let detected = await TranslationLanguageDetector.detect(layout.languageSample)
                try check(id)
                sourceLanguage = detected
            }
            let destination = target ?? options.resolvedTarget(for: sourceLanguage)
            target = destination
            if options.engine == .apple {
                guard let language = sourceLanguage else { throw TranslationFailure.unknownLanguage }
                let target = destination.language
                if language.isEquivalent(to: target) {
                    self.layout?.finishWithoutTranslation()
                    phase = .complete
                    return
                }
                if destination == .chinese, language.languageCode?.identifier == "en",
                   layout.count == 1,
                   let command = TranslationLanguageDetector.menuCommands[source.trimmingCharacters(in: .whitespacesAndNewlines)] {
                    try self.layout?.append([command], expected: 1)
                    phase = .complete
                    return
                }
                let status = await availability(language, target)
                try check(id)
                appleSource = language
                if case .installed = status {
                    phase = .translating
                    return
                }
                // Short phrases such as 你好 are often recognized as Traditional.
                // Prefer the original pair, then an installed local Chinese → English model.
                if destination == .english, language.languageCode?.identifier == "zh",
                   language.script?.identifier == "Hant" {
                    let simplified = TranslationTarget.chinese.language
                    let fallback = await availability(simplified, target)
                    try check(id)
                    if case .installed = fallback {
                        appleSource = simplified
                        phase = .translating
                        return
                    }
                }
                guard case .supported = status else { throw TranslationFailure.unsupported }
                phase = .download
            } else {
                phase = .translating
                let explicitSource = manualSource
                try await process(attempt: id) { @Sendable texts in
                    let config = try DeepLKeychain().configuration()
                    return try await DeepLTranslationService().translateBatch(
                        texts, target: destination, configuration: config, source: explicitSource)
                }
            }
        } catch { fail(error, attempt: id) }
    }

    private var batchBytes: Int {
        options.engine == .apple ? TranslationLayout.appleBatchBytes : TranslationLayout.deepLBatchBytes
    }

    private nonisolated static func parse(_ text: String, maxPartBytes: Int) async -> TranslationLayout {
        TranslationLayout(text, maxPartBytes: maxPartBytes)
    }

    nonisolated func process(attempt id: Int, using translate: ([String]) async throws -> [String]) async throws {
        while let texts = try await nextBatch(attempt: id) {
            let result = try await translate(texts)
            try await accept(result, expected: texts.count, attempt: id)
        }
    }

    private func nextBatch(attempt id: Int) throws -> [String]? {
        try check(id)
        guard phase == .translating, let layout else { throw CancellationError() }
        if layout.isComplete {
            phase = .complete
            return nil
        }
        let items = options.engine == .apple ? (layout.completed == 0 ? 1 : 8) : 50
        return try layout.batch(maxItems: items, maxBytes: batchBytes)
    }

    private func accept(_ result: [String], expected: Int, attempt id: Int) throws {
        try check(id)
        guard phase == .translating else { throw CancellationError() }
        try layout?.append(result, expected: expected)
    }

    private func check(_ id: Int) throws {
        try Task.checkCancellation()
        guard attempt == id else { throw CancellationError() }
    }

    func fail(_ error: Error, attempt id: Int) {
        guard id == attempt, phase == .preparing || phase == .translating else { return }
        if error is CancellationError || Task.isCancelled || (error as? URLError)?.code == .cancelled {
            cancel()
            return
        }
        if #available(macOS 26.0, *) {
            if case TranslationError.alreadyCancelled = error {
                cancel()
                return
            }
            if case TranslationError.notInstalled = error, appleSource != nil {
                // The pack may have been removed after the availability check.
                // Require a fresh user action and invalidate the old session.
                phase = .download
                attempt += 1
                return
            }
        }
        phase = .failed(Self.message(for: error))
    }

    static func message(for error: Error) -> String {
        switch error {
        case TranslationError.unsupportedSourceLanguage, TranslationError.unsupportedTargetLanguage,
             TranslationError.unsupportedLanguagePairing:
            return TranslationFailure.unsupported.localizedDescription
        case TranslationError.unableToIdentifyLanguage: return TranslationFailure.unknownLanguage.localizedDescription
        case let url as URLError where url.code == .timedOut: return "翻译请求超时，请稍后重试。"
        case is URLError: return "无法连接翻译服务，请检查网络后重试。"
        case is DeepLTranslationError, is DeepLKeychain.Failure, is TranslationFailure:
            return error.localizedDescription
        default: return "翻译未完成，请检查语言包或稍后重试。"
        }
    }
}
