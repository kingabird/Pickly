import AppKit
import Carbon.HIToolbox
import Testing
@testable import Pickly

@MainActor
struct ChatDraftTests {
    @Test func installationRequiresTheActualClientAndExecutable() throws {
        let manager = FileManager.default
        let root = manager.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? manager.removeItem(at: root) }
        func fixture(_ name: String, id: String, executable: Bool = true) throws -> URL {
            let app = root.appendingPathComponent(name + ".app")
            let contents = app.appendingPathComponent("Contents")
            let bin = contents.appendingPathComponent("MacOS")
            try manager.createDirectory(at: bin, withIntermediateDirectories: true)
            let info = ["CFBundleIdentifier": id, "CFBundleExecutable": "Client", "CFBundlePackageType": "APPL"]
            let plist = try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
            try plist.write(to: contents.appendingPathComponent("Info.plist"))
            if executable {
                let file = bin.appendingPathComponent("Client")
                try Data().write(to: file)
                try manager.setAttributes([.posixPermissions: 0o755], ofItemAtPath: file.path)
            }
            return app
        }
        let orca = try fixture("Orca", id: "com.stablyai.orca")
        #expect(ChatDestination.orca.matchesInstalledApp(at: orca))
        let trashed = try fixture(".Trash/Orca", id: "com.stablyai.orca")
        #expect(!ChatDestination.orca.matchesInstalledApp(at: trashed))
        let broken = try fixture("Paseo", id: "sh.paseo.desktop", executable: false)
        #expect(!ChatDestination.paseo.matchesInstalledApp(at: broken))
        let codex = try fixture("Codex", id: "com.openai.codex")
        #expect(!ChatDestination.chatGPT.matchesInstalledApp(at: codex))
        let setup = try fixture("Hermes", id: "com.nousresearch.hermes.setup")
        #expect(!ChatDestination.hermes.matchesInstalledApp(at: setup))
        let light = try fixture("Hermes Light", id: "com.nousresearch.hermes-light")
        #expect(ChatDestination.hermes.matchesInstalledApp(at: light))
        try manager.removeItem(at: orca)
        #expect(!ChatDestination.orca.matchesInstalledApp(at: orca))
    }

    @Test func recognizesChatEditorsOnly() {
        #expect(ChatDestination.paseo.matchesComposer(label: "给 Agent 发消息...", classes: [], ancestors: []))
        #expect(ChatDestination.paseo.matchesComposer(label: "给智能体发消息...", classes: [], ancestors: []))
        #expect(ChatDestination.paseo.matchesComposer(label: "给智能体发消息…", classes: [], ancestors: []))
        #expect(!ChatDestination.paseo.matchesComposer(label: "搜索智能体消息", classes: [], ancestors: []))
        #expect(ChatDestination.paseo.matchesComposer(label: "Message agent...", classes: [], ancestors: []))
        #expect(ChatDestination.orca.matchesComposer(label: "", classes: ["tiptap", "ProseMirror"],
                                                       ancestors: ["native-chat-appearance"]))
        #expect(ChatDestination.chatGPT.matchesComposer(label: "消息", classes: ["ProseMirror"],
                                                          ancestors: ["ComposerLayoutBody-uBBf1A"]))
        #expect(ChatDestination.hermes.matchesComposer(label: "给 Hermes 发消息", classes: [], ancestors: []))
        #expect(ChatDestination.hermes.matchesComposer(label: "Message Hermes", classes: [], ancestors: []))
        #expect(ChatDestination.hermes.matchesComposer(label: "", classes: [
            "min-h-(--composer-input-min-height)", "max-h-(--composer-input-max-height)"
        ], ancestors: []))
        #expect(!ChatDestination.hermes.bundleIDs.contains("com.nousresearch.hermes.setup"))
        for app in ChatDestination.allCases {
            for label in ["Terminal prompt", "搜索", "编辑文件"] {
                #expect(!app.matchesComposer(label: label, classes: ["ProseMirror"], ancestors: ["file-editor"]))
            }
        }
    }

    @Test func newChatShortcutsAreClientSpecific() {
        #expect(ChatDestination.hermes.newChatShortcut == (kVK_ANSI_T, []))
        #expect(ChatDestination.orca.newChatShortcut == (kVK_ANSI_T, .maskAlternate))
        #expect(ChatDestination.paseo.newChatShortcut == (kVK_ANSI_A, .maskShift))
        #expect(ChatDestination.chatGPT.newChatShortcut == (kVK_ANSI_N, []))
    }

    @Test func newChatRequiresAnEmptyEditorAndEvidenceOfNavigation() {
        let old = AXUIElementCreateApplication(1)
        let fresh = AXUIElementCreateApplication(2)
        let tabs = ChatDraft.ChatTabs(tabs: [old], selected: [old])
        let before = ChatDraft.ComposerSnapshot(field: old, tabs: tabs)
        #expect(!before.accepts(old, draft: "", tabs: tabs, focused: true))
        #expect(!before.accepts(fresh, draft: "已有草稿", tabs: nil, focused: true))
        #expect(!before.accepts(fresh, draft: nil, tabs: nil, focused: true))
        #expect(before.accepts(fresh, draft: "", tabs: nil, focused: true))

        var next = ChatDraft.ChatTabs(tabs: [old, fresh], selected: [old])
        #expect(!before.accepts(old, draft: "", tabs: next, focused: true))
        next.selected = [fresh]
        #expect(!before.accepts(old, draft: "", tabs: next, focused: false))
        #expect(before.accepts(old, draft: "", tabs: next, focused: true))
        let blank = ChatDraft.ChatTabs(tabs: [old], selected: [old], blankSession: true)
        #expect(before.accepts(old, draft: "", tabs: blank, focused: true))
        #expect(!before.accepts(old, draft: "未发送", tabs: blank, focused: true))
    }

    @Test func onlyHermesNeedsBracketedPasteForEdgeWhitespace() {
        let content = ChatDraft.addition("第一行\n\n第二行", after: "已有草稿")
        #expect(ChatDestination.hermes.pasteText(content) == "\u{1B}[200~\n第一行\n\n第二行\u{1B}[201~")
        #expect(ChatDestination.hermes.pasteText("原文") == "原文")
        for other in ChatDestination.allCases where other != .hermes {
            #expect(other.pasteText(content) == content)
        }
    }

    @Test func keepsFormattingAndSeparatesExistingDraft() {
        let text = "  第一行\n\n\t• 第二行🙂\n"
        #expect(ChatDraft.addition(text, after: "") == text)
        #expect(ChatDraft.addition(text, after: "已有内容") == "\n" + text)
        #expect(ChatDraft.addition(text, after: "已有内容\n") == text)
        #expect(ChatDraft.addition("\n首行", after: "已有内容") == "\n首行")
        #expect(ChatDraft.matchesDraft("第一行  \n第二行", expected: "第一行\n  第二行"))
        #expect(!ChatDraft.matchesDraft("第一行 第二行", expected: "第一行\n第二行"))
        #expect(!ChatDraft.matchesDraft("新内容", expected: "原草稿\n新内容"))
    }

    @Test(arguments: [true, false])
    func restoresClipboardAfterPaste(dispatched: Bool) async {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let original = NSPasteboardItem()
        let binary = NSPasteboard.PasteboardType("test.original")
        original.setString("原剪贴板", forType: .string)
        original.setData(Data([0, 42, 255]), forType: binary)
        board.writeObjects([original])
        let result = await ChatDraft.paste("一\n  二", on: board, perform: {
            #expect(board.string(forType: .string) == "一\n  二")
            #expect(board.types?.contains(.init("org.nspasteboard.TransientType")) == true)
            return dispatched
        }, didInsert: { true })
        #expect(result == dispatched)
        #expect(board.string(forType: .string) == "原剪贴板")
        #expect(board.data(forType: binary) == Data([0, 42, 255]))
    }

    @Test func respectsNewerCopiesAndProtectedContent() async {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        board.setString("原剪贴板", forType: .string)
        _ = await ChatDraft.paste("选文", on: board, perform: {
            board.clearContents()
            board.setString("新复制的内容", forType: .string)
            return true
        }, didInsert: { true })
        #expect(board.string(forType: .string) == "新复制的内容")
        board.clearContents()
        board.setData(Data(), forType: .init("org.nspasteboard.ConcealedType"))
        let count = board.changeCount
        let pasted = await ChatDraft.paste("选文", on: board, perform: {
            Issue.record("Protected clipboard must not trigger paste")
            return true
        }, didInsert: { true })
        #expect(!pasted)
        #expect(board.changeCount == count)
    }
}

extension ChatDraftTests {
    @Test func appendingRequiresAnUnselectedVerifiedEnd() {
        let draft = "Hi🙂\n草稿"
        func accepts(_ location: Int, length: Int = 0, count: Int? = nil) -> Bool {
            ChatDraft.isAtEnd(CFRange(location: location, length: length), of: draft, characterCount: count)
        }
        #expect(accepts(7))
        #expect(!accepts(6))
        #expect(!accepts(6, count: 7))
        #expect(!accepts(7, length: 1))
        #expect(!accepts(-1))
        #expect(!accepts(3, count: 3))
        #expect(accepts(6, count: 6))
        #expect(ChatDraft.isAtEnd(CFRange(location: 0, length: 0), of: "", characterCount: nil))
    }

    @Test func sublimeCannotBorrowAnInFlightDraftPaste() async {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        board.setString("original", forType: .string)
        var competing: Task<Void, Never>?
        let result = await ChatDraft.paste("private", on: board, perform: {
            competing = Task { @MainActor in
                let text = await SublimeSelectionReader.temporaryCopy(on: board) {
                    Issue.record("Must not replace the in-flight paste")
                    return false
                }
                #expect(text == nil)
                #expect(await SublimeSelectionReader.waitForPreviousCopy(on: board))
                #expect(board.string(forType: .string) == "original")
            }
            return true
        }, didInsert: { board.string(forType: .string) == "private" })
        await competing?.value
        #expect(result)
        #expect(!ClipboardSnapshot.isBorrowed(board))
    }
}
