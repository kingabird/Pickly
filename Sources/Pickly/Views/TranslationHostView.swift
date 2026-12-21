import SwiftUI
import Translation

struct TranslationHostView: View {
    @ObservedObject var job: TranslationJob
    let windowState: TranslationWindowState
    let onHeightChange: (CGFloat) -> Void
    let onDismiss: () -> Void

    var body: some View {
        let id = job.attempt
        TranslationCardView(job: job, windowState: windowState, onHeightChange: onHeightChange, onDismiss: onDismiss)
            .task(id: id) { await job.prepare(attempt: id) }
            .background {
                if job.phase == .translating, let source = job.appleSource, let target = job.target {
                    let simplify = source != job.sourceLanguage
                    let config = AppleTranslationService.configuration(source: source, target: target.language)
                    Color.clear
                        .translationTask(config) { @Sendable [job] session in
                            do {
                                try await session.prepareTranslation()
                                try await job.process(attempt: id) { texts in
                                    try await AppleTranslationService.translate(texts, session: session, simplify: simplify)
                                }
                            } catch { await job.fail(error, attempt: id) }
                        }
                        .id(id)
                }
            }
            .onDisappear { job.cancel() }
    }
}
