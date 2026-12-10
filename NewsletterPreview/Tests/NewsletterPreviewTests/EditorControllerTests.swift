import AppKit
import Foundation
import Testing
@testable import NewsletterPreview

/// Each format action, applied to real text in a real NSTextView.
@MainActor
struct EditorControllerTests {
    let controller = EditorController()
    let textView = NSTextView(frame: .zero)
    let undo = UndoProvider()

    init() {
        textView.allowsUndo = true
        textView.delegate = undo
        controller.textView = textView
        // Never touch the real clipboard.
        controller.pasteboard = NSPasteboard(name: .init("NewsletterPreviewTests-\(UUID().uuidString)"))
    }

    /// Runs `action` on `text` with `selection`, returning the new text and what ends up selected.
    private func apply(_ text: String, selecting selection: NSRange, _ action: () -> Void) -> (text: String, selected: String) {
        textView.string = text
        textView.setSelectedRange(selection)
        action()
        let result = textView.string
        return (result, (result as NSString).substring(with: textView.selectedRange()))
    }

    @Test func boldWrapsSelection() {
        let result = apply("a word here", selecting: NSRange(location: 2, length: 4), controller.bold)
        #expect(result == ("a **word** here", "word"))
    }

    @Test func boldLeavesOutTrailingSpace() {
        let result = apply("a word here", selecting: NSRange(location: 2, length: 5), controller.bold)
        #expect(result == ("a **word** here", "word"))
    }

    @Test func boldUnwrapsMarkersAroundSelection() {
        let result = apply("a **word** here", selecting: NSRange(location: 4, length: 4), controller.bold)
        #expect(result == ("a word here", "word"))
    }

    @Test func boldUnwrapsMarkersInSelection() {
        let result = apply("a **word** here", selecting: NSRange(location: 2, length: 8), controller.bold)
        #expect(result == ("a word here", "word"))
    }

    @Test func boldWithNoSelectionInsertsPlaceholder() {
        let result = apply("ab", selecting: NSRange(location: 1, length: 0), controller.bold)
        #expect(result == ("a**bold text**b", "bold text"))
    }

    @Test func italicNestsInsideBold() {
        #expect(apply("a word", selecting: NSRange(location: 2, length: 4), controller.italic) == ("a _word_", "word"))
        #expect(apply("**word**", selecting: NSRange(location: 2, length: 4), controller.italic) == ("**_word_**", "word"))
    }

    @Test func strikethroughWrapsAndUnwraps() {
        #expect(apply("was $209", selecting: NSRange(location: 4, length: 4), controller.strikethrough) == ("was ~~$209~~", "$209"))
        #expect(apply("was ~~$209~~", selecting: NSRange(location: 6, length: 4), controller.strikethrough) == ("was $209", "$209"))
        #expect(apply("ab", selecting: NSRange(location: 1, length: 0), controller.strikethrough) == ("a~~struck text~~b", "struck text"))
    }

    @Test func codeWrapsAndUnwraps() {
        #expect(apply("the /list API", selecting: NSRange(location: 4, length: 5), controller.code) == ("the `/list` API", "/list"))
        #expect(apply("the `/list` API", selecting: NSRange(location: 5, length: 5), controller.code) == ("the /list API", "/list"))
        #expect(apply("ab", selecting: NSRange(location: 1, length: 0), controller.code) == ("a`code`b", "code"))
    }

    @Test func linkSelectsURLToFillIn() {
        controller.pasteboard.clearContents()
        controller.pasteboard.setString("not a url", forType: .string)
        #expect(apply("see Seerr now", selecting: NSRange(location: 4, length: 5), controller.link)
            == ("see [Seerr](https://) now", "https://"))
        #expect(apply("x", selecting: NSRange(location: 1, length: 0), controller.link)
            == ("x[link text](https://)", "link text"))
    }

    @Test func linkUsesCopiedURL() {
        controller.pasteboard.clearContents()
        controller.pasteboard.setString("https://seerr.example.com", forType: .string)
        #expect(apply("see Seerr", selecting: NSRange(location: 4, length: 5), controller.link)
            == ("see [Seerr](https://seerr.example.com)", ""))
    }

    @Test func keepTogetherJoinsWords() {
        #expect(apply("20 TB drive", selecting: NSRange(location: 0, length: 5), controller.keepTogether)
            == ("20&nbsp;TB drive", "20&nbsp;TB"))
    }

    @Test func sectionHeadingToggles() {
        #expect(apply("intro\nStorage\nmore", selecting: NSRange(location: 8, length: 0), controller.sectionHeading).text
            == "intro\n## Storage\nmore")
        #expect(apply("## Storage\n", selecting: NSRange(location: 3, length: 0), controller.sectionHeading).text == "Storage\n")
        #expect(apply("* Storage", selecting: NSRange(location: 3, length: 0), controller.sectionHeading).text == "## Storage")
    }

    @Test func listTogglesEachLine() {
        #expect(apply("one\n\ntwo\nthree", selecting: NSRange(location: 0, length: 13), controller.listItem).text
            == "* one\n\n* two\n* three")
        #expect(apply("* one\n- two", selecting: NSRange(location: 0, length: 11), controller.listItem).text == "one\ntwo")
    }

    @Test func numberedListNumbersLinesWithText() {
        #expect(apply("Settings\n\nAccount\nFull Name", selecting: NSRange(location: 0, length: 26), controller.numberedList).text
            == "1. Settings\n\n2. Account\n3. Full Name")
        #expect(apply("1. one\n2) two", selecting: NSRange(location: 0, length: 13), controller.numberedList).text == "one\ntwo")
        // A bullet list turns into a numbered one rather than getting both markers.
        #expect(apply("* one\n* two", selecting: NSRange(location: 0, length: 11), controller.numberedList).text
            == "1. one\n2. two")
    }

    @Test func quoteToggles() {
        #expect(apply("We're back.\n— Han Solo", selecting: NSRange(location: 0, length: 22), controller.quote).text
            == "> We're back.\n> — Han Solo")
        #expect(apply("> We're back.", selecting: NSRange(location: 3, length: 0), controller.quote).text == "We're back.")
    }

    @Test func footnoteAddsReferenceAndNoteAtTheEnd() {
        let result = apply("Some text here.\n\n", selecting: NSRange(location: 9, length: 0), controller.footnote)
        #expect(result == ("Some text[^1] here.\n\n[^1]: The footnote.\n", "The footnote."))
        let second = apply(result.text, selecting: NSRange(location: 4, length: 0), controller.footnote)
        #expect(second.text == "Some[^2] text[^1] here.\n\n[^1]: The footnote.\n\n[^2]: The footnote.\n")
    }

    @Test func footnoteIsOneUndoStep() {
        textView.string = "Text."
        textView.setSelectedRange(NSRange(location: 4, length: 0))
        undo.manager.removeAllActions()
        undo.manager.groupsByEvent = false
        undo.manager.beginUndoGrouping()
        controller.footnote()
        undo.manager.endUndoGrouping()
        undo.manager.undo()
        #expect(textView.string == "Text.")
    }

    private let note = NewsletterSyntax.Block(name: "note", title: "Note", symbol: "text.bubble",
                                              example: "[note]\nA quiet aside.\n[/note]", placeholder: "A quiet aside.")
    private let price = NewsletterSyntax.Block(name: "price", title: "Price Change", symbol: "tag",
                                               example: "[price] What changed | ▲\nBefore | $0\nNow | $0\n[/price]",
                                               placeholder: "What changed")

    @Test func blockGoesOnItsOwnLines() {
        #expect(apply("Para one.\nnext", selecting: NSRange(location: 3, length: 0)) { controller.insert(note) }
            == ("Para one.\n\n[note]\nA quiet aside.\n[/note]\n\nnext", "A quiet aside."))
        #expect(apply("Para.\n\n\nNext.", selecting: NSRange(location: 7, length: 0)) { controller.insert(note) }
            == ("Para.\n\n[note]\nA quiet aside.\n[/note]\n\nNext.", "A quiet aside."))
        #expect(apply("Para.", selecting: NSRange(location: 5, length: 0)) { controller.insert(note) }
            == ("Para.\n\n[note]\nA quiet aside.\n[/note]\n", "A quiet aside."))
    }

    @Test func noteWrapsSelectedLines() {
        #expect(apply("a\nSome text.\nb", selecting: NSRange(location: 3, length: 3)) { controller.insert(note) }.text
            == "a\n[note]\nSome text.\n[/note]\nb")
    }

    @Test func multiLineBlockInsertsExampleEvenWithSelection() {
        #expect(price.wrapsSelection == false)
        let result = apply("Some text.", selecting: NSRange(location: 0, length: 4)) { controller.insert(price) }
        #expect(result.selected == "What changed")
    }

    private let sectionBreak = NewsletterSyntax.Block(name: "break", title: "Section Break", symbol: "minus",
                                                      example: "---", placeholder: "")

    @Test func sectionBreakGoesOnItsOwnLineWithTheCursorAfterIt() {
        let text = "First paragraph.\nSecond paragraph."
        let result = apply(text, selecting: NSRange(location: 5, length: 0)) { controller.insert(sectionBreak) }
        #expect(result.text == "First paragraph.\n\n---\n\nSecond paragraph.")
        #expect(result.selected.isEmpty)
        // On the blank line between the break and the next paragraph.
        #expect(textView.selectedRange().location == ("First paragraph.\n\n---\n" as NSString).length)
    }

    @Test func sectionBreakAtTheEnd() {
        let result = apply("Last line.", selecting: NSRange(location: 10, length: 0)) { controller.insert(sectionBreak) }
        #expect(result.text == "Last line.\n\n---\n")
        #expect(textView.selectedRange().location == (result.text as NSString).length)
    }

    @Test func eachActionIsOneUndoStep() {
        textView.string = "a word"
        textView.setSelectedRange(NSRange(location: 2, length: 4))
        undo.manager.removeAllActions()
        undo.manager.groupsByEvent = false
        undo.manager.beginUndoGrouping()
        controller.bold()
        undo.manager.endUndoGrouping()
        undo.manager.undo()
        #expect(textView.string == "a word")
    }

    @Test func outsideChangesKeepTheInsertionPoint() {
        textView.string = "---\ndate: x\n---\n\nline five"
        textView.setSelectedRange(NSRange(location: 20, length: 0))
        SourceEditor.replaceChangedRange(in: textView, with: "---\ndate: x\ntheme: outage\n---\n\nline five")
        #expect(textView.selectedRange() == NSRange(location: 34, length: 0))

        // The document arriving after the editor was made empty.
        textView.string = ""
        SourceEditor.replaceChangedRange(in: textView, with: "one\ntwo\nthree")
        #expect(textView.selectedRange() == NSRange(location: 0, length: 0))
    }

    @Test func lineNumbers() {
        let text = "one\ntwo\n\nfour"
        #expect(EditorController.lineNumber(at: 0, in: text) == 1)
        #expect(EditorController.lineNumber(at: 4, in: text) == 2)
        #expect(EditorController.lineNumber(at: 9, in: text) == 4)
        #expect(EditorController.lineNumber(at: 999, in: text) == 4)
    }

    @Test func revealLineMovesToStartOfLine() {
        textView.string = "one\ntwo\nthree"
        controller.revealLine(3)
        #expect(textView.selectedRange() == NSRange(location: 8, length: 0))
        controller.revealLine(99)
        #expect(textView.selectedRange() == NSRange(location: 8, length: 0))
    }

    @Test func imagesInProjectAreReferencedAndOthersCopied() throws {
        let root = URL.temporaryDirectory.appending(path: "EditorControllerTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let project = root.appending(path: "project")
        let newsletters = project.appending(path: "newsletters")
        let images = project.appending(path: "images")
        let desktop = root.appending(path: "Desktop")
        for folder in [newsletters, images, desktop] {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        }
        let shared = images.appending(path: "shared.png")
        let loose = desktop.appending(path: "loose.png")
        try Data([0]).write(to: shared)
        try Data([0]).write(to: loose)
        controller.documentURL = newsletters.appending(path: "june.txt")

        let result = apply("", selecting: NSRange(location: 0, length: 0)) {
            controller.insertImages([shared, loose, loose], at: nil)
        }
        #expect(result.text == "[img] ../images/shared.png | Caption\n\n[img] loose.png | Caption\n\n[img] loose 2.png | Caption\n")
        #expect(result.selected == "Caption")
        #expect(FileManager.default.fileExists(atPath: newsletters.appending(path: "loose.png").path))
        #expect(FileManager.default.fileExists(atPath: newsletters.appending(path: "loose 2.png").path))
    }
}

/// Stands in for the editor's coordinator, which gives the text view its undo manager.
@MainActor
final class UndoProvider: NSObject, NSTextViewDelegate {
    let manager = UndoManager()

    func undoManager(for view: NSTextView) -> UndoManager? {
        manager
    }
}
