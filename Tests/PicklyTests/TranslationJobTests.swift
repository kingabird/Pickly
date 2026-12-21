import Foundation
import Testing
import Translation
@testable import Pickly

@MainActor
struct TranslationJobTests {
    private func makeJob(_ text: String = "This is the first paragraph.\n\n• A second paragraph.",
                         target: TranslationTarget? = nil) throws -> TranslationJob {
        let context = try #require(SelectedTextContext.make(text: text, screenRect: .zero))
        let name = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        defaults.set(target?.rawValue, forKey: TranslationOptions.targetKey)
        return TranslationJob(context: context, options: .init(defaults: defaults))
    }

    @Test(arguments: [
        ("今天天气很好，我们去散步吧。", "zh", TranslationTarget.english),
        ("這是一段繁體中文，請幫我翻譯。", "zh", .english),
        ("今天用 Pickly 打开 GitHub 搜索 Swift 项目。", "zh", .english),
        ("This document describes 中文 support for macOS.", "en", .chinese),
        ("日本語の文章を中国語に翻訳します。", "ja", .chinese)
    ])
    func smartDirection(text: String, code: String, target: TranslationTarget) async throws {
        let job = try makeJob(text)
        await job.prepare(attempt: 0) { source, destination in
            #expect(source.languageCode?.identifier == code)
            #expect(destination.isEquivalent(to: target.language))
            return .installed
        }
        #expect(job.target == target)
        #expect(job.phase == .translating)
    }

    @Test func temporarySwitchDiscardsOldBatchAndKeepsOriginalLines() async throws {
        let job = try makeJob(target: .french)
        await job.prepare(attempt: 0) { _, _ in .installed }
        #expect(job.target == .french)
        do {
            try await job.process(attempt: 0) { @Sendable texts in
                if texts.first == "This is the first paragraph." { return ["Premier paragraphe."] }
                await job.changeTarget(to: .chinese)
                return ["Stale translation"]
            }
            Issue.record("Previous translation should have been invalidated")
        } catch is CancellationError {}
        #expect(job.output.isEmpty)
        #expect(job.progress == 0)
        #expect(job.options.target == .french)
        #expect(job.target == .chinese)
        let id = job.attempt
        await job.prepare(attempt: id) { _, _ in .installed }
        try await job.process(attempt: id) { @Sendable texts in
            texts.map { $0.hasPrefix("This") ? "第一段。" : "第二段。" }
        }
        #expect(job.output == "第一段。\n\n第二段。")
        job.changeTarget(to: .chinese)
        #expect(job.attempt == id)
        #expect(job.phase == .complete)
    }

    @Test func changingTargetDuringPreparationInvalidatesOldAvailability() async throws {
        let job = try makeJob("明天我们一起去图书馆。")
        await job.prepare(attempt: 0) { _, _ in
            job.changeTarget(to: .japanese)
            return .unsupported
        }
        #expect(job.phase == .preparing)
        await job.prepare(attempt: job.attempt) { _, target in
            #expect(target.languageCode?.identifier == "ja")
            return .installed
        }
        #expect(job.phase == .translating)
        #expect(job.options.target == nil)
    }

    @Test(arguments: [true, false])
    func prefersInstalledTraditionalModelAndFallsBackLocally(nativeInstalled: Bool) async throws {
        let source = "請幫我翻譯這段文字，謝謝。"
        let job = try makeJob(source)
        await job.prepare(attempt: 0) { from, _ in
            if from.script?.identifier == "Hant" && !nativeInstalled { return .supported }
            return .installed
        }
        #expect(job.phase == .translating)
        #expect(job.target == .english)
        #expect(job.source == source)
        #expect(job.sourceLanguage?.script?.identifier == "Hant")
        #expect(job.appleSource?.script?.identifier == (nativeInstalled ? "Hant" : "Hans"))
    }

    @Test func downloadRequiresUserAction() async throws {
        let job = try makeJob()
        await job.prepare(attempt: 0) { _, _ in .supported }
        #expect(job.phase == .download)
        #expect(job.output.isEmpty)
        job.download()
        #expect(job.phase == .translating)
    }

    @Test func unsupportedPairStopsWithoutFallback() async throws {
        let job = try makeJob()
        await job.prepare(attempt: 0) { _, _ in .unsupported }
        #expect(job.phase == .failed(TranslationFailure.unsupported.localizedDescription))
        #expect(job.output.isEmpty)
    }

    @Test func sameLanguageAndNonverbalSelectionsRemainIntact() async throws {
        for source in ["这是已经用简体中文写好的一段文字。", "12345\n😀"] {
            let job = try makeJob(source, target: .chinese)
            await job.prepare(attempt: 0) { _, _ in .unsupported }
            #expect(job.phase == .complete)
            #expect(job.output == source)
        }
    }

    @Test func sameLanguageUsesPlainLinesAndKeepsOriginalAvailable() async throws {
        let input = "  这是一段中文。\n\n\t第二段   文字。"
        let job = try makeJob(input, target: .chinese)
        await job.prepare(attempt: 0) { _, _ in .unsupported }
        #expect(job.source == input)
        #expect(job.output == "这是一段中文。\n\n第二段 文字。")
    }

    @Test func cancelDiscardsLateResponseAndRetryResumes() async throws {
        let job = try makeJob()
        await job.prepare(attempt: 0) { _, _ in .installed }
        do {
            try await job.process(attempt: 0) { @Sendable texts in
                if texts.first == "This is the first paragraph." { return ["第一段。"] }
                await job.cancel()
                return ["旧的结果"]
            }
            Issue.record("Expected cancellation")
        } catch is CancellationError {}
        #expect(job.phase == .cancelled)
        #expect(job.output == "第一段。")
        job.retry()
        let id = job.attempt
        await job.prepare(attempt: id) { _, _ in .installed }
        try await job.process(attempt: id) { @Sendable texts in
            #expect(texts == ["• A second paragraph."])
            return ["第二段。"]
        }
        job.fail(URLError(.timedOut), attempt: 0)
        #expect(job.phase == .complete)
        #expect(job.output == "第一段。\n\n第二段。")
    }

    @Test func networkErrorsAreDistinct() {
        #expect(TranslationJob.message(for: URLError(.timedOut)).contains("超时"))
        #expect(TranslationJob.message(for: URLError(.notConnectedToInternet)).contains("网络"))
    }
}

extension TranslationJobTests {
    @Test(arguments: [
        ("Copy", "en"), ("Paste", "en"), ("Open", "en"), ("Delete", "en"),
        ("copy", "en"), ("paste", "en"), ("open", "en"), ("delete", "en"),
        ("Reset", "en"), ("Test", "en"), ("Bonjour", "fr"), ("Hola", "es"), ("Danke", "de"), ("你好", "zh")
    ])
    func shortWordDirection(text: String, code: String) async {
        let result = await TranslationLanguageDetector.detect(text)
        #expect(result?.languageCode?.identifier == code)
    }

    @Test func correctingSourceRecomputesOnlyAutomaticTarget() async throws {
        for fixed in [nil, TranslationTarget.french] {
            let job = try makeJob("Hello", target: fixed)
            await job.prepare(attempt: 0) { _, _ in
                job.changeSource(to: TranslationTarget.chinese.language)
                return .unsupported
            }
            #expect(job.phase == .preparing)
            await job.prepare(attempt: job.attempt) { _, _ in .installed }
            #expect(job.sourceLanguage?.languageCode?.identifier == "zh")
            #expect(job.target == (fixed ?? .english))
            job.changeSource(to: nil)
            await job.prepare(attempt: job.attempt) { _, _ in .installed }
            #expect(job.sourceLanguage?.languageCode?.identifier == "en")
            #expect(job.target == (fixed ?? .chinese))
        }
    }

    @Test func swapsCompletedPairLocallyAndRetranslatesTheVisibleSource() async throws {
        let original = "  Please wait.\n\nThank you!"
        let job = try makeJob(original)
        await job.prepare(attempt: 0) { _, _ in .installed }
        #expect(job.reverseTarget == nil)
        try await job.process(attempt: 0) { @Sendable texts in
            texts.map { $0.hasPrefix("Please") ? "请稍候。" : "谢谢！" }
        }
        let translated = job.output
        job.swapLanguages()
        #expect(job.phase == .complete)
        #expect(job.source == translated)
        #expect(job.output == original)
        #expect(job.target == .english)
        job.swapLanguages()
        #expect(job.source == original)
        #expect(job.output == translated)
        job.swapLanguages()
        job.changeTarget(to: .japanese)
        #expect(job.output.isEmpty)
        await job.prepare(attempt: job.attempt) { _, _ in .installed }
        #expect(try job.layout?.batch() == ["请稍候。", "谢谢！"])
        #expect(job.source == translated)
    }
}

extension TranslationJobTests {
    @Test(arguments: [("Copy", "复制"), ("Paste", "粘贴"), ("Open", "打开"), ("Delete", "删除")])
    func standaloneCommandsUseEditingMeaning(label: String, translation: String) async throws {
        let job = try makeJob("\n" + label + "\n\n")
        await job.prepare(attempt: 0) { _, _ in
            Issue.record("Menu command should not need a language pack")
            return .unsupported
        }
        #expect(job.output == "\n" + translation + "\n\n")
        #expect(job.phase == .complete)
    }

    @Test func commandsLeaveOtherTargetsAndSentencesAlone() async throws {
        for job in [try makeJob("Open", target: .french), try makeJob("Open the door.")] {
            await job.prepare(attempt: 0) { _, _ in .installed }
            #expect(job.phase == .translating)
        }
    }
}

extension TranslationJobTests {
    @Test func offlineRetryResumesAfterTheLastCompleteBatch() async throws {
        let job = try makeJob()
        await job.prepare(attempt: 0) { _, _ in .installed }
        do {
            try await job.process(attempt: 0) { @Sendable texts in
                if texts.first == "This is the first paragraph." { return ["第一段。"] }
                throw URLError(.notConnectedToInternet)
            }
            Issue.record("Expected a network failure")
        } catch { job.fail(error, attempt: 0) }
        #expect(job.phase == .failed(TranslationJob.message(for: URLError(.notConnectedToInternet))))
        #expect(job.output == "第一段。")
        job.retry()
        let id = job.attempt
        await job.prepare(attempt: id) { _, _ in .installed }
        try await job.process(attempt: id) { @Sendable texts in
            #expect(texts == ["• A second paragraph."])
            return ["第二段。"]
        }
        job.fail(URLError(.timedOut), attempt: id)
        #expect(job.phase == .complete)
        #expect(job.output == "第一段。\n\n第二段。")
    }

    @Test @available(macOS 26.0, *)
    func missingPackAtSessionStartRequiresExplicitDownloadAgain() async throws {
        let job = try makeJob()
        await job.prepare(attempt: 0) { _, _ in .installed }
        job.fail(TranslationError.notInstalled, attempt: 0)
        #expect(job.phase == .download)
        let id = job.attempt
        #expect(id != 0)
        job.download()
        job.fail(TranslationError.alreadyCancelled, attempt: 0)
        #expect(job.phase == .translating)
        job.fail(TranslationError.alreadyCancelled, attempt: id)
        #expect(job.phase == .cancelled)
        job.retry()
        await job.prepare(attempt: job.attempt) { _, _ in .supported }
        #expect(job.phase == .download)
    }
}
