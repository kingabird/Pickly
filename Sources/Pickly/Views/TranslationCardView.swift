import SwiftUI

struct TranslationCardView: View {
    @ObservedObject var job: TranslationJob
    @ObservedObject var windowState: TranslationWindowState
    let onHeightChange: (CGFloat) -> Void
    let onDismiss: () -> Void
    @State private var showSource = false
    @State private var copied = false
    @State private var contentHeight = initialSize.height

    static let initialSize = CGSize(width: 464, height: 128)
    private nonisolated static let toolbarHeight: CGFloat = 44

    var body: some View {
        let text = showSource ? job.source : job.output
        VStack(spacing: 0) {
            toolbar(text: text)
                .frame(height: Self.toolbarHeight)
            Divider()
            if !text.isEmpty {
                ScrollView {
                    Text(verbatim: text)
                        .font(.system(size: 15)).lineSpacing(5).textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 18).padding(.vertical, 16)
                        .onGeometryChange(for: CGFloat.self) { geometry in
                            ceil(geometry.size.height) + Self.toolbarHeight + 1
                        } action: { height in
                            contentHeight = height
                        }
                }.id(showSource)
            }
            if job.phase != .complete {
                if !text.isEmpty { Divider() }
                status
                    .padding(.horizontal, 18).padding(.vertical, 12)
                    .frame(maxWidth: .infinity, maxHeight: text.isEmpty ? .infinity : nil)
            }
        }
        .background(Color(nsColor: .textBackgroundColor))
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(.separator, lineWidth: 0.75).allowsHitTesting(false)
        }
        .task(id: windowState.manualSize == nil ? preferredHeight : nil) {
            if windowState.manualSize == nil { onHeightChange(preferredHeight) }
        }
        .onChange(of: text) { copied = false }
        .onChange(of: showSource) { copied = false }
        .task(id: copied) {
            guard copied else { return }
            try? await Task.sleep(for: .seconds(1.5))
            if !Task.isCancelled { copied = false }
        }
    }

    private var preferredHeight: CGFloat {
        if !showSource && job.output.isEmpty { return Self.initialSize.height }
        return contentHeight + (job.phase == .complete ? 0 : 60)
    }

    private func toolbar(text: String) -> some View {
        HStack(spacing: 5) {
            Menu {
                Button { selectSource(nil) } label: {
                    option("自动识别", selected: job.manualSource == nil)
                }
                Divider()
                ForEach(TranslationTarget.allCases, id: \.self) { language in
                    Button { selectSource(language.language) } label: {
                        option(language.title, selected: job.manualSource == language.language)
                    }
                }
            } label: {
                Text(sourceTitle).lineLimit(1).truncationMode(.tail).frame(maxWidth: 72)
            }
            .menuStyle(.borderlessButton).menuIndicator(.visible)
            .fixedSize().help("原文语言 · 仅本次生效")
            Button {
                showSource = false
                job.swapLanguages()
            } label: {
                Image(systemName: "arrow.left.arrow.right")
                    .frame(width: 22, height: 26).contentShape(Rectangle())
            }
            .disabled(job.reverseTarget == nil)
            .accessibilityLabel("交换原文和译文").help("交换原文和译文")
            Menu {
                ForEach(TranslationTarget.allCases, id: \.self) { language in
                    Button {
                        showSource = false
                        job.changeTarget(to: language)
                    } label: {
                        option(language.title, selected: job.target == language)
                    }
                }
            } label: {
                Text(job.target?.title ?? (job.phase == .complete ? "原文" : "自动"))
                    .font(.headline)
            }
            .menuStyle(.borderlessButton).menuIndicator(.visible).fixedSize()
            .help("目标语言 · 仅本次生效")
            HStack(spacing: 0) {
                if job.options.engine == .deepL {
                    ViewThatFits {
                        Text("DeepL").font(.caption).foregroundStyle(.secondary).fixedSize()
                        Color.clear.frame(width: 0)
                    }
                }
                Spacer(minLength: 12)
            }
            .frame(maxHeight: .infinity)
            .overlay { WindowDragArea() }
            .help(job.options.engine.title + " · 拖动窗口")
            Picker("显示内容", selection: $showSource) {
                Text("译文").tag(false)
                Text("原文").tag(true)
            }
            .labelsHidden().pickerStyle(.segmented).frame(width: 92)
            Button {
                let board = NSPasteboard.general
                board.clearContents()
                copied = board.setString(text, forType: .string)
            } label: {
                Image(systemName: copied ? "checkmark" : "doc.on.doc")
                    .foregroundStyle(copied ? Color.green : .primary)
                    .frame(width: 26, height: 26).contentShape(Rectangle())
            }
            .disabled(text.isEmpty)
            .accessibilityLabel(copied ? "已复制" : (showSource ? "复制原文" : "复制译文"))
            .help(showSource ? "复制原文" : "复制译文")
            if windowState.manualSize != nil {
                Button { windowState.resetSize() } label: {
                    Image(systemName: "arrow.down.right.and.arrow.up.left")
                        .frame(width: 24, height: 26).contentShape(Rectangle())
                }
                .accessibilityLabel("恢复自动大小").help("恢复自动大小")
            }
            Button { windowState.isPinned.toggle() } label: {
                Image(systemName: windowState.isPinned ? "pin.fill" : "pin")
                    .foregroundStyle(windowState.isPinned ? Color.accentColor : .primary)
                    .frame(width: 24, height: 26).contentShape(Rectangle())
            }
            .accessibilityLabel(windowState.isPinned ? "取消固定" : "固定窗口")
            .help(windowState.isPinned ? "取消固定" : "固定窗口，点击外部时保留译文")
            Button(action: onDismiss) {
                Image(systemName: "xmark").font(.system(size: 11, weight: .semibold))
                    .frame(width: 26, height: 26).contentShape(Rectangle())
            }
            .accessibilityLabel("关闭").help("关闭")
        }
        .buttonStyle(.borderless)
        .padding(.leading, 12).padding(.trailing, 8)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private var sourceTitle: String {
        guard let language = job.sourceLanguage, let code = language.languageCode?.identifier else {
            return "自动识别"
        }
        if language == TranslationTarget.traditionalChinese.language { return "繁体中文" }
        return Locale(identifier: "zh-Hans").localizedString(forLanguageCode: code) ?? code
    }

    @ViewBuilder private func option(_ title: String, selected: Bool) -> some View {
        if selected { Label(title, systemImage: "checkmark") } else { Text(title) }
    }

    private func selectSource(_ language: Locale.Language?) {
        showSource = false
        job.changeSource(to: language)
    }

    private var status: some View {
        HStack(spacing: 12) {
            switch job.phase {
            case .preparing, .translating:
                if let layout = job.layout, layout.count > 1, job.phase == .translating {
                    ProgressView(value: job.progress).progressViewStyle(.linear)
                    Text("\(layout.completed) / \(layout.count)").monospacedDigit()
                } else {
                    ProgressView().controlSize(.small)
                    Text("正在翻译…")
                    Spacer()
                }
                Button("取消") { job.cancel() }
            case .download:
                Text("下载语言包后即可离线翻译。")
                Spacer()
                Button("下载语言包") { showSource = false; job.download() }
            case .failed, .cancelled:
                if case .failed(let message) = job.phase {
                    Text(message).fixedSize(horizontal: false, vertical: true)
                } else {
                    Text("翻译已取消")
                }
                Spacer()
                Button(job.phase == .cancelled ? "继续翻译" : "重试") {
                    showSource = false
                    job.retry()
                }
            case .complete: EmptyView()
            }
        }
        .foregroundStyle(.secondary)
    }
}

private struct WindowDragArea: NSViewRepresentable {
    func makeNSView(context: Context) -> DragView { DragView() }
    func updateNSView(_ nsView: DragView, context: Context) {}

    final class DragView: NSView {
        private var grabPoint = CGPoint.zero

        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

        override func resetCursorRects() {
            addCursorRect(bounds, cursor: .openHand)
        }

        override func mouseDown(with event: NSEvent) {
            grabPoint = event.locationInWindow
        }

        override func mouseDragged(with event: NSEvent) {
            guard let window else { return }
            let pointer = window.convertPoint(toScreen: event.locationInWindow)
            var origin = CGPoint(x: pointer.x - grabPoint.x, y: pointer.y - grabPoint.y)
            if let screen = NSScreen.screens.first(where: { $0.frame.contains(pointer) }) {
                let visible = screen.visibleFrame
                origin.x = max(visible.minX, min(origin.x, visible.maxX - window.frame.width))
                origin.y = max(visible.minY, min(origin.y, visible.maxY - window.frame.height))
            }
            window.setFrameOrigin(origin)
        }
    }
}
