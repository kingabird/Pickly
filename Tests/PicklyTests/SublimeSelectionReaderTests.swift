import AppKit
import Testing
@testable import Pickly

@MainActor
struct SublimeSelectionReaderTests {
    @Test func onlyRecognizesLocalizedCopyActions() {
        for title in ["Copy", "拷贝", "复制", "拷貝", "複製"] {
            #expect(SublimeSelectionReader.isCopyTitle(title))
        }
        for title in ["Cut", "Copy Path", "复制文件路径", ""] {
            #expect(!SublimeSelectionReader.isCopyTitle(title))
        }
    }

    private static func publishSelection(on board: NSPasteboard, wholeLine: Bool = false, text: String = "Selected") -> Bool {
        // Sublime declares a legacy pasteboard type, not a UTI.
        let type = NSPasteboard.PasteboardType("sublime-text-extra")
        board.declareTypes([.string, type], owner: nil)
        board.setString(text, forType: .string)
        return board.setData(Data([3, 0, 0, 0, wholeLine ? 1 : 0]), forType: type)
    }

    // AppKit initialization in another suite can block the main actor longer
    // than the selection deadline. Model the editor's delay independently.
    @MainActor private final class CopyTimeline {
        private var time = ContinuousClock.now
        func now() -> ContinuousClock.Instant { time }

        func advance(by milliseconds: Int) async {
            await Task.yield()
            time += .milliseconds(milliseconds)
        }
    }

    @Test(arguments: [25, 220, 499, 500, 700])
    func delayedCopyRestoresClipboardWithoutShowingStaleSelections(delay: Int) async {
        let timeline = CopyTimeline()
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        board.setString("Original", forType: .string)
        var publication: Task<Void, Never>?
        let result = await SublimeSelectionReader.temporaryCopy(on: board, now: timeline.now) {
            publication = Task { @MainActor in
                await timeline.advance(by: delay)
                _ = Self.publishSelection(on: board)
            }
            return true
        }
        await publication?.value
        #expect(result == (delay < 500 ? "Selected" : nil))
        #expect(board.string(forType: .string) == "Original")
    }

    @Test func cancelledReadStillRestoresDelayedCopy() async {
        let timeline = CopyTimeline()
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        board.setString("Original", forType: .string)
        var publication: Task<Void, Never>?
        let task = Task { @MainActor in
            await SublimeSelectionReader.temporaryCopy(on: board, now: timeline.now) {
                withUnsafeCurrentTask { $0?.cancel() }
                publication = Task { @MainActor in
                    await timeline.advance(by: 220)
                    _ = Self.publishSelection(on: board)
                }
                return true
            }
        }
        let result = await task.value
        await publication?.value
        #expect(result == nil)
        #expect(board.string(forType: .string) == "Original")
    }

    @Test func metadataCanArriveAfterPasteboardOwnershipChanges() async {
        let timeline = CopyTimeline()
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        board.setString("Original", forType: .string)
        let type = NSPasteboard.PasteboardType("sublime-text-extra")
        var publication: Task<Void, Never>?
        let result = await SublimeSelectionReader.temporaryCopy(on: board, now: timeline.now) {
            board.declareTypes([.string, type], owner: nil)
            publication = Task { @MainActor in
                await timeline.advance(by: 30)
                board.setString("Selected", forType: .string)
                board.setData(Data([3, 0, 0, 0, 0]), forType: type)
            }
            return true
        }
        await publication?.value
        #expect(result == "Selected")
        #expect(board.string(forType: .string) == "Original")
    }

    @Test func noResponseLeavesClipboardUntouched() async {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        board.setString("Original", forType: .string)
        let original = board.changeCount
        let result = await SublimeSelectionReader.temporaryCopy(on: board) { true }
        #expect(result == nil)
        #expect(board.changeCount == original)
    }

    @Test func manualCopyInSublimeTakesPriority() async {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        board.setString("Original", forType: .string)
        let result = await SublimeSelectionReader.temporaryCopy(on: board) {
            SublimeSelectionReader.userWillCopy(on: board)
            return Self.publishSelection(on: board)
        }
        #expect(result == nil)
        #expect(board.string(forType: .string) == "Selected")
    }

    @Test func overlappingTemporaryCopiesUseOnlyOneSnapshot() async {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        board.setString("Original", forType: .string)
        let result = await SublimeSelectionReader.temporaryCopy(on: board) {
            Task { @MainActor in
                let second = await SublimeSelectionReader.temporaryCopy(on: board) {
                    Issue.record("Second copy should not be dispatched")
                    return false
                }
                #expect(second == nil)
                _ = Self.publishSelection(on: board)
            }
            return true
        }
        #expect(result == "Selected")
        #expect(board.string(forType: .string) == "Original")
    }

    @Test(arguments: [true, false])
    func fastReselectionWaitsForRestorationUnlessCancelled(cancel: Bool) async throws {
        let timeline = CopyTimeline()
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        board.setString("Original", forType: .string)
        var next: Task<Bool, Never>?
        let first = await SublimeSelectionReader.temporaryCopy(on: board, now: timeline.now) {
            next = Task { @MainActor in
                guard await SublimeSelectionReader.waitForPreviousCopy(on: board, now: timeline.now) else { return false }
                #expect(board.string(forType: .string) == "Original")
                return await SublimeSelectionReader.temporaryCopy(on: board, now: timeline.now) {
                    #expect(!cancel)
                    return Self.publishSelection(on: board)
                } == "Selected"
            }
            if cancel { next?.cancel() }
            Task { @MainActor in
                await timeline.advance(by: 45)
                _ = Self.publishSelection(on: board)
            }
            return true
        }
        #expect(first == "Selected")
        let dispatched = try #require(next)
        #expect(await dispatched.value == !cancel)
        #expect(board.string(forType: .string) == "Original")
    }

    @Test func newestGestureSurvivesASlowCancelledCopy() async throws {
        let timeline = CopyTimeline()
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        board.setString("Original", forType: .string)
        var next: Task<String?, Never>?
        let first = Task { @MainActor in
            await SublimeSelectionReader.temporaryCopy(on: board, now: timeline.now) {
                withUnsafeCurrentTask { $0?.cancel() }
                next = Task { @MainActor in
                    guard await SublimeSelectionReader.waitForPreviousCopy(on: board, now: timeline.now) else { return nil }
                    #expect(board.string(forType: .string) == "Original")
                    return await SublimeSelectionReader.temporaryCopy(on: board, now: timeline.now) {
                        Self.publishSelection(on: board, text: "Latest")
                    }
                }
                Task { @MainActor in
                    await timeline.advance(by: 340)
                    _ = Self.publishSelection(on: board, text: "Old")
                }
                return true
            }
        }
        #expect(await first.value == nil)
        let latest = try #require(next)
        #expect(await latest.value == "Latest")
        #expect(board.string(forType: .string) == "Original")
    }

    @Test(arguments: [false, true])
    func restoresMultipleFormatsAndRejectsImplicitLineCopies(wholeLine: Bool) async throws {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let original = NSPasteboardItem()
        original.setString("Before", forType: .string)
        let binary = Data([0, 10, 255])
        original.setData(binary, forType: .init("test.sample"))
        board.writeObjects([original])
        let selection = await SublimeSelectionReader.temporaryCopy(on: board) {
            Self.publishSelection(on: board, wholeLine: wholeLine)
        }
        #expect(selection == (wholeLine ? nil : "Selected"))
        #expect(board.string(forType: .string) == "Before")
        #expect(board.data(forType: .init("test.sample")) == binary)
    }

    @Test func doesNotOverwriteANewerCopy() async {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        board.setString("Original", forType: .string)
        let selection = await SublimeSelectionReader.temporaryCopy(on: board) {
            board.clearContents()
            board.setString("First", forType: .string)
            board.clearContents()
            return board.setString("Newer", forType: .string)
        }
        #expect(selection == nil)
        #expect(board.string(forType: .string) == "Newer")
    }

    @Test func skipsProtectedClipboard() async {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        board.setData(Data(), forType: .init("org.nspasteboard.ConcealedType"))
        let selection = await SublimeSelectionReader.temporaryCopy(on: board) {
            Issue.record("Should not issue a copy")
            return false
        }
        #expect(selection == nil)
    }

    @Test(arguments: ["plain", "html", "rtf"])
    func restoresTransientTextAndEveryRepresentation(format: String) async throws {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let transient = NSPasteboard.PasteboardType("org.nspasteboard.TransientType")
        let item = NSPasteboardItem()
        item.setString("Before", forType: .string)
        item.setData(Data(), forType: transient)
        if format == "html" { item.setString("<b>Before</b>", forType: .html) }
        if format == "rtf" { item.setData(Data(#"{\rtf1\ansi Before}"#.utf8), forType: .rtf) }
        try #require(board.writeObjects([item]))
        // AppKit can add a UTF-16 representation when publishing rich text.
        let published = try #require(board.pasteboardItems?.first)
        let original = try Dictionary(uniqueKeysWithValues: published.types.map { type in
            (type, try #require(published.data(forType: type)))
        })
        #expect(ClipboardSnapshot.capture(board) == nil)
        let result = await SublimeSelectionReader.temporaryCopy(on: board) {
            Self.publishSelection(on: board)
        }
        #expect(result == "Selected")
        #expect(board.string(forType: .string) == "Before")
        #expect(board.data(forType: transient) == Data())
        let restored = try #require(board.pasteboardItems?.first)
        #expect(Set(restored.types) == Set(original.keys))
        for (type, data) in original {
            #expect(restored.data(forType: type) == data)
        }
    }

    @Test(arguments: ["org.nspasteboard.ConcealedType", "org.nspasteboard.AutoGeneratedType", "public.file-url"])
    func transientMarkerDoesNotOverrideOtherProtections(extra: String) async throws {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let item = NSPasteboardItem()
        item.setString("Before", forType: .string)
        item.setData(Data(), forType: .init("org.nspasteboard.TransientType"))
        item.setData(Data(), forType: .init(extra))
        try #require(board.writeObjects([item]))
        let original = board.changeCount
        let result = await SublimeSelectionReader.temporaryCopy(on: board) {
            Issue.record("Should not copy over a protected or file clipboard")
            return false
        }
        #expect(result == nil)
        #expect(board.changeCount == original)
    }

    @Test func transientPlainTextDoesNotPermitMultipleClipboardItems() throws {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let first = NSPasteboardItem()
        first.setString("First", forType: .string)
        first.setData(Data(), forType: .init("org.nspasteboard.TransientType"))
        let second = NSPasteboardItem()
        second.setString("Second", forType: .string)
        try #require(board.writeObjects([first, second]))
        #expect(ClipboardSnapshot.capture(board, allowTransientText: true) == nil)
    }
}

extension SublimeSelectionReaderTests {
    @Test func draftCannotBorrowAnInFlightSublimeCopy() async {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        board.setString("original", forType: .string)
        var competing: Task<Void, Never>?
        let result = await SublimeSelectionReader.temporaryCopy(on: board) {
            competing = Task { @MainActor in
                let pasted = await ChatDraft.paste("draft", on: board, perform: {
                    Issue.record("Must not paste while waiting for Sublime")
                    return false
                }, didInsert: { false })
                #expect(!pasted)
                _ = Self.publishSelection(on: board)
            }
            return true
        }
        await competing?.value
        #expect(result == "Selected")
        #expect(board.string(forType: .string) == "original")
        #expect(!ClipboardSnapshot.isBorrowed(board))
    }
}
