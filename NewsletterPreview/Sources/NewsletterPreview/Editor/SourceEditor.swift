import AppKit
import SwiftUI

/// Plain-text editor for the newsletter source. Uses NSTextView directly so
/// smart quotes/dashes can be turned off (smart dashes would turn the `---`
/// front matter fence into an em dash) and the syntax can be lightly colored.
struct SourceEditor: NSViewRepresentable {
    @Binding var text: String
    /// Gets the text view, so the format bar can act on the selection.
    let controller: EditorController
    /// Markup words the spelling checker shouldn't flag, like "nbsp" or a block name.
    let ignoredWords: [String]
    /// Where the editor is scrolled to, for the preview to follow.
    let scrollLink: ScrollLink

    func makeCoordinator() -> Coordinator {
        Coordinator(text: $text, scrollLink: scrollLink)
    }

    func makeNSView(context: Context) -> NSScrollView {
        let textView = EditorTextView(usingTextLayoutManager: true)
        textView.autoresizingMask = [.width]
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.textContainer?.widthTracksTextView = true
        textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)

        let scrollView = NSScrollView()
        scrollView.hasVerticalScroller = true
        scrollView.drawsBackground = false
        scrollView.documentView = textView

        // Fill in the text before the delegate is attached, with the insertion
        // point at the top, so opening a newsletter doesn't move the preview.
        textView.string = text
        textView.setSelectedRange(NSRange(location: 0, length: 0))
        textView.delegate = context.coordinator
        // Highlighting runs as part of each edit, not after it, so it doesn't
        // break the text view's grouping of keystrokes into one undo step.
        textView.textStorage?.delegate = context.coordinator
        textView.isRichText = false
        textView.allowsUndo = true
        textView.usesFindBar = true
        textView.isIncrementalSearchingEnabled = true
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticTextReplacementEnabled = false
        textView.isAutomaticSpellingCorrectionEnabled = false
        textView.isContinuousSpellCheckingEnabled = true
        textView.textContainerInset = NSSize(width: 14, height: 16)
        textView.typingAttributes = Highlighter.baseAttributes
        // Plain-text views don't take file drops unless asked to.
        textView.registerForDraggedTypes([.fileURL])
        textView.onDropImages = { [controller] urls, location in
            controller.insertImages(urls, at: location)
        }
        if let storage = textView.textStorage {
            Highlighter.apply(to: storage)
        }
        controller.textView = textView

        // Scrolling, and anything that reflows the text (typing, resizing the
        // window), moves which line is in the middle.
        scrollView.contentView.postsBoundsChangedNotifications = true
        let coordinator = context.coordinator
        for (name, object) in [(NSView.boundsDidChangeNotification, scrollView.contentView as NSView),
                               (NSView.frameDidChangeNotification, textView)] {
            coordinator.observers.append(NotificationCenter.default.addObserver(forName: name, object: object, queue: .main) {
                [weak coordinator, weak scrollView] _ in
                MainActor.assumeIsolated {
                    guard let coordinator, let scrollView else { return }
                    // A new height means lines moved; plain scrolling doesn't move them.
                    if name == NSView.frameDidChangeNotification { coordinator.lineTops = nil }
                    coordinator.reportScroll(of: scrollView)
                }
            })
        }
        return scrollView
    }

    static func dismantleNSView(_ scrollView: NSScrollView, coordinator: Coordinator) {
        coordinator.observers.forEach(NotificationCenter.default.removeObserver)
        coordinator.observers = []
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        context.coordinator.text = $text
        guard let textView = scrollView.documentView as? NSTextView else { return }
        // Only when the document changed outside the editor (the theme picker,
        // File > Revert). Replace just the part that differs, through the text
        // view, so it lands on the undo stack and the cursor stays put.
        if textView.string != text {
            Self.replaceChangedRange(in: textView, with: text)
        }
        if context.coordinator.ignoredWords != ignoredWords {
            context.coordinator.ignoredWords = ignoredWords
            NSSpellChecker.shared.setIgnoredWords(ignoredWords, inSpellDocumentWithTag: textView.spellCheckerDocumentTag)
        }
    }

    /// Also used when the document's text first arrives after the view was
    /// made empty; then the insertion point goes to the top rather than the
    /// end of the text, so the preview doesn't open scrolled to the bottom.
    static func replaceChangedRange(in textView: NSTextView, with text: String) {
        let old = textView.string as NSString
        let new = text as NSString
        let shorter = min(old.length, new.length)
        var prefix = 0
        while prefix < shorter, old.character(at: prefix) == new.character(at: prefix) {
            prefix += 1
        }
        var suffix = 0
        while suffix < shorter - prefix,
              old.character(at: old.length - 1 - suffix) == new.character(at: new.length - 1 - suffix) {
            suffix += 1
        }
        // `old` can be the text storage's own string, which the edit below changes.
        let wasEmpty = old.length == 0
        let range = NSRange(location: prefix, length: old.length - prefix - suffix)
        let replacement = new.substring(with: NSRange(location: prefix, length: new.length - prefix - suffix))
        if textView.shouldChangeText(in: range, replacementString: replacement) {
            textView.replaceCharacters(in: range, with: replacement)
            textView.didChangeText()
            if wasEmpty {
                textView.setSelectedRange(NSRange(location: 0, length: 0))
            }
        }
    }

    @MainActor
    final class Coordinator: NSObject, NSTextViewDelegate, NSTextStorageDelegate {
        var text: Binding<String>
        let scrollLink: ScrollLink
        var ignoredWords: [String] = []
        var observers: [NSObjectProtocol] = []
        /// Where each source line starts, kept until the text or its width changes.
        var lineTops: [Double]?
        /// The document registers an undo step for every write to its binding,
        /// one per keystroke. Giving the text view its own undo manager keeps
        /// ⌘Z on the text view's usual word-sized steps instead.
        let undoManager = UndoManager()

        init(text: Binding<String>, scrollLink: ScrollLink) {
            self.text = text
            self.scrollLink = scrollLink
        }

        /// Tells the preview where the editor is scrolled to.
        func reportScroll(of scrollView: NSScrollView) {
            guard let textView = scrollView.documentView as? NSTextView else { return }
            if lineTops == nil { lineTops = Self.lineTops(in: textView) }
            let visible = scrollView.contentView.bounds
            let height = textView.frame.height
            let target = ScrollLink.target(visibleTop: visible.minY, visibleHeight: visible.height, textHeight: height,
                                           caretY: Self.caretY(in: textView))
            scrollLink.update(ScrollLink.Position(y: target.y, anchor: target.anchor, height: height,
                                                  lineTops: lineTops ?? [], smoothing: target.smoothing))
        }

        /// The top of the insertion point's line, in points from the top of the text.
        static func caretY(in textView: NSTextView) -> Double? {
            guard let window = textView.window else { return nil }
            let range = NSRange(location: textView.selectedRange().location, length: 0)
            let onScreen = textView.firstRect(forCharacterRange: range, actualRange: nil)
            guard onScreen != .zero else { return nil }
            return textView.convert(window.convertFromScreen(onScreen), from: nil).minY
        }

        /// Clicking or arrowing to another line moves the insertion point,
        /// which the preview follows when the text barely scrolls.
        func textViewDidChangeSelection(_ notification: Notification) {
            guard let textView = notification.object as? NSTextView,
                  let scrollView = textView.enclosingScrollView else { return }
            reportScroll(of: scrollView)
        }

        /// Where each source line starts in the text view. TextKit 2 lays text out
        /// one paragraph, which is one source line, per fragment. Lays out the
        /// whole text first: positions it only estimated would shift as you scroll.
        static func lineTops(in textView: NSTextView) -> [Double] {
            guard let layout = textView.textLayoutManager else { return [] }
            layout.ensureLayout(for: layout.documentRange)
            let origin = textView.textContainerOrigin.y
            var tops: [Double] = []
            layout.enumerateTextLayoutFragments(from: layout.documentRange.location, options: [.ensuresLayout]) { fragment in
                tops.append(fragment.layoutFragmentFrame.minY + origin)
                return true
            }
            return tops
        }

        func undoManager(for view: NSTextView) -> UndoManager? {
            undoManager
        }

        func textDidChange(_ notification: Notification) {
            guard let textView = notification.object as? NSTextView else { return }
            text.wrappedValue = textView.string
            // An edit can move lines without changing the text's height.
            lineTops = nil
            if let scrollView = textView.enclosingScrollView { reportScroll(of: scrollView) }
        }

        nonisolated func textStorage(_ textStorage: NSTextStorage, didProcessEditing editedMask: NSTextStorageEditActions,
                                     range editedRange: NSRange, changeInLength delta: Int) {
            guard editedMask.contains(.editedCharacters) else { return }
            Highlighter.apply(to: textStorage)
        }
    }
}
