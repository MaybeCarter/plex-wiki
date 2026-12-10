import AppKit
import UniformTypeIdentifiers

/// Applies the newsletter's markdown to the editor's selection, for the format
/// bar and the Format menu. Each action is a single edit through the text view,
/// so it's one undo step and the preview rebuilds just as it does for typing.
/// The result is left selected (or the placeholder to type over), so you can
/// see exactly what markdown each button writes.
@MainActor
final class EditorController {
    weak var textView: NSTextView?
    /// The newsletter's file, for writing image paths relative to it.
    var documentURL: URL?
    /// Where Link looks for a copied URL. Tests swap in a private one.
    var pasteboard = NSPasteboard.general

    // MARK: Inline styles

    func bold() { toggleInline("**", placeholder: "bold text") }
    func italic() { toggleInline("_", placeholder: "italic text") }
    func strikethrough() { toggleInline("~~", placeholder: "struck text") }
    func code() { toggleInline("`", placeholder: "code") }

    /// Wraps the selection in `marker`, or removes the marker if it's already there.
    private func toggleInline(_ marker: String, placeholder: String) {
        guard let textView else { return }
        let string = textView.string as NSString
        let range = trimmingWhitespace(textView.selectedRange(), in: string)
        let selected = string.substring(with: range)
        let width = (marker as NSString).length

        // Markers just outside the selection, as left by wrapping it.
        let outer = NSRange(location: range.location - width, length: range.length + 2 * width)
        if range.location >= width, NSMaxRange(outer) <= string.length,
           string.substring(with: NSRange(location: outer.location, length: width)) == marker,
           string.substring(with: NSRange(location: NSMaxRange(range), length: width)) == marker {
            replace(outer, with: selected, select: NSRange(location: outer.location, length: range.length))
            return
        }
        // Markers included in the selection.
        if range.length >= 2 * width, selected.hasPrefix(marker), selected.hasSuffix(marker) {
            let inner = (selected as NSString).substring(with: NSRange(location: width, length: range.length - 2 * width))
            replace(range, with: inner, select: NSRange(location: range.location, length: inner.utf16.count))
            return
        }
        let inner = range.length > 0 ? selected : placeholder
        replace(range, with: marker + inner + marker,
                select: NSRange(location: range.location + width, length: inner.utf16.count))
    }

    /// `[text](url)`, using a URL on the clipboard if there is one. Selects
    /// whichever part still needs filling in.
    func link() {
        guard let textView else { return }
        let string = textView.string as NSString
        let range = trimmingWhitespace(textView.selectedRange(), in: string)
        let text = range.length > 0 ? string.substring(with: range) : "link text"
        let copied = pasteboard.string(forType: .string)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let url = copied.flatMap { $0.hasPrefix("http") && !$0.contains(" ") ? $0 : nil } ?? "https://"
        let snippet = "[\(text)](\(url))"

        let selection: NSRange
        if range.length == 0 {
            selection = NSRange(location: range.location + 1, length: text.utf16.count)
        } else if url == "https://" {
            selection = NSRange(location: range.location + text.utf16.count + 3, length: url.utf16.count)
        } else {
            selection = NSRange(location: range.location + snippet.utf16.count, length: 0)
        }
        replace(range, with: snippet, select: selection)
    }

    /// Swaps the spaces in the selection for `&nbsp;` so the words never split across lines.
    func keepTogether() {
        guard let textView else { return }
        let string = textView.string as NSString
        let range = trimmingWhitespace(textView.selectedRange(), in: string)
        if range.length == 0 {
            replace(range, with: "&nbsp;", select: NSRange(location: range.location + 6, length: 0))
        } else {
            let joined = string.substring(with: range).replacing(" ", with: "&nbsp;")
            replace(range, with: joined, select: NSRange(location: range.location, length: joined.utf16.count))
        }
    }

    // MARK: Line styles

    func sectionHeading() { toggleLinePrefix(existing: /^##\s+/) { _ in "## " } }
    func listItem() { toggleLinePrefix(existing: /^[*-]\s+/) { _ in "* " } }
    /// Numbers the selected lines 1., 2., 3., skipping blank ones.
    func numberedList() { toggleLinePrefix(existing: /^\d+[.)]\s+/) { index in "\(index + 1). " } }
    func quote() { toggleLinePrefix(existing: /^>\s?/) { _ in "> " } }

    /// Adds a prefix to every selected line that has text, or removes it if
    /// they all have it (`existing` also matches alternatives the script
    /// accepts, like `- `). `prefix` gets each line's position among them.
    /// A line keeps one style: a list item becomes a heading rather than both.
    private func toggleLinePrefix(existing: Regex<Substring>, prefix: (Int) -> String) {
        guard let textView else { return }
        let string = textView.string as NSString
        let selection = textView.selectedRange()
        var lineRange = string.lineRange(for: selection)
        var block = string.substring(with: lineRange)
        if block.hasSuffix("\n") {
            block.removeLast()
            lineRange.length -= 1
        }

        let anyPrefix = /^(##\s+|[*-]\s+|\d+[.)]\s+|>\s?)/
        let lines = block.components(separatedBy: "\n")
        let filled = lines.filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        let removing = !filled.isEmpty && filled.allSatisfy { $0.prefixMatch(of: existing) != nil }
        var position = 0
        let result = lines.map { line -> String in
            guard !line.trimmingCharacters(in: .whitespaces).isEmpty else { return line }
            let bare = line.replacing(anyPrefix, with: "", maxReplacements: 1)
            defer { position += 1 }
            return removing ? bare : prefix(position) + bare
        }.joined(separator: "\n")

        let resultLength = result.utf16.count
        let select = selection.length > 0 || lines.count > 1
            ? NSRange(location: lineRange.location, length: resultLength)
            : NSRange(location: lineRange.location + resultLength, length: 0)
        replace(lineRange, with: result, select: select)
    }

    // MARK: Footnotes

    /// Puts the next footnote number at the insertion point and its `[^n]:`
    /// line at the end of the newsletter, with the note's text selected to type over.
    func footnote() {
        guard let textView else { return }
        let string = textView.string
        let used = string.matches(of: /\[\^(\d+)\]/).compactMap { Int($0.output.1) }
        let number = (used.max() ?? 0) + 1
        let reference = "[^\(number)]"
        let placeholder = "The footnote."

        // One undo step for both edits.
        textView.undoManager?.beginUndoGrouping()
        defer { textView.undoManager?.endUndoGrouping() }

        let insertion = NSMaxRange(textView.selectedRange())
        replace(NSRange(location: insertion, length: 0), with: reference,
                select: NSRange(location: insertion + reference.utf16.count, length: 0))

        // After the last text, replacing whatever blank lines end the newsletter.
        let text = textView.string as NSString
        var end = text.length
        while end > 0, let scalar = Unicode.Scalar(text.character(at: end - 1)),
              CharacterSet.whitespacesAndNewlines.contains(scalar) {
            end -= 1
        }
        let ending = NSRange(location: end, length: text.length - end)
        let definition = "\n\n\(reference): \(placeholder)\n"
        let start = end + "\n\n\(reference): ".utf16.count
        replace(ending, with: definition, select: NSRange(location: start, length: placeholder.utf16.count))
    }

    // MARK: Blocks

    /// Inserts the block's example on its own lines, with the first part to
    /// change selected. A block with one line of content (like a note) wraps
    /// the selected lines instead, if there are any.
    func insert(_ block: NewsletterSyntax.Block) {
        guard let textView else { return }
        let string = textView.string as NSString
        let selection = textView.selectedRange()
        if block.wrapsSelection, selection.length > 0 {
            var lineRange = string.lineRange(for: selection)
            var lines = string.substring(with: lineRange)
            if lines.hasSuffix("\n") {
                lines.removeLast()
                lineRange.length -= 1
            }
            let wrapped = "[\(block.name)]\n\(lines)\n[/\(block.name)]"
            replace(lineRange, with: wrapped, select: NSRange(location: lineRange.location, length: wrapped.utf16.count))
            return
        }
        insertOnOwnLines(block.example, placeholder: block.placeholder)
    }

    // MARK: Images

    /// Asks for images and inserts an `[img]` line for each.
    func insertImage() {
        guard let textView, let window = textView.window else { return }
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = true
        panel.directoryURL = documentURL?.deletingLastPathComponent()
        panel.message = "Choose images for the newsletter"
        panel.prompt = "Insert"
        panel.beginSheetModal(for: window) { [weak self] response in
            guard response == .OK, let self else { return }
            self.insertImages(panel.urls, at: nil)
        }
    }

    /// Inserts finished lines (like the top three's images and captions) after
    /// the current line, with the cursor after them.
    func insertSnippet(_ snippet: String) {
        insertOnOwnLines(snippet, placeholder: "")
    }

    /// Inserts `[img] path | Caption` lines at `location` (or after the
    /// current line), with the first caption selected. Paths are relative to
    /// the newsletter so they resolve in the exported .html too.
    func insertImages(_ urls: [URL], at location: Int?) {
        guard !urls.isEmpty else { return }
        do {
            let lines = try urls.map { "[img] \(try imagePath(for: $0)) | Caption" }
            insertOnOwnLines(lines.joined(separator: "\n\n"), placeholder: "Caption", at: location)
        } catch {
            guard let window = textView?.window else { return }
            NSAlert(error: error).beginSheetModal(for: window)
        }
    }

    /// Images already in the newsletter's project (its folder's parent, like
    /// plex-wiki/images) are used where they are. Anything from elsewhere, like
    /// the Desktop, is copied next to the newsletter so the folder stays self-contained.
    private func imagePath(for url: URL) throws -> String {
        guard let folder = documentURL?.deletingLastPathComponent() else {
            // Not saved yet, so there's no folder to be relative to.
            return url.path
        }
        let project = folder.deletingLastPathComponent().standardizedFileURL.path + "/"
        if url.standardizedFileURL.path.hasPrefix(project) {
            return Self.relativePath(to: url, from: folder)
        }
        let copy = Self.unusedURL(for: folder.appending(path: url.lastPathComponent))
        try FileManager.default.copyItem(at: url, to: copy)
        return copy.lastPathComponent
    }

    /// `url`, or "name 2.png", "name 3.png"… if a file by that name already exists.
    private static func unusedURL(for url: URL) -> URL {
        let directory = url.deletingLastPathComponent()
        let name = url.deletingPathExtension().lastPathComponent
        let ext = url.pathExtension
        var candidate = url
        var number = 2
        while FileManager.default.fileExists(atPath: candidate.path) {
            candidate = directory.appending(path: ext.isEmpty ? "\(name) \(number)" : "\(name) \(number).\(ext)")
            number += 1
        }
        return candidate
    }

    // MARK: Navigation

    /// Puts the insertion point at the start of a 1-based line and scrolls to it.
    func revealLine(_ line: Int) {
        guard let textView else { return }
        let string = textView.string as NSString
        var location = 0
        for _ in 1..<max(line, 1) {
            let next = string.lineRange(for: NSRange(location: location, length: 0))
            guard NSMaxRange(next) < string.length else { break }
            location = NSMaxRange(next)
        }
        let range = NSRange(location: location, length: 0)
        textView.setSelectedRange(range)
        textView.scrollRangeToVisible(range)
        textView.showFindIndicator(for: string.lineRange(for: range))
        textView.window?.makeFirstResponder(textView)
    }

    /// The 1-based line that a UTF-16 offset falls on.
    static func lineNumber(at location: Int, in string: String) -> Int {
        let utf16 = string.utf16
        let end = utf16.index(utf16.startIndex, offsetBy: min(location, utf16.count))
        return utf16[..<end].count(where: { $0 == 0x0A }) + 1
    }

    // MARK: Helpers

    /// Blocks only parse on lines of their own, so this puts the snippet after
    /// the line at `location` (default: the insertion point), or in place of
    /// it if it's blank, with a blank line around it.
    private func insertOnOwnLines(_ snippet: String, placeholder: String, at location: Int? = nil) {
        guard let textView else { return }
        let string = textView.string as NSString
        let line = string.lineRange(for: NSRange(location: location ?? textView.selectedRange().location, length: 0))
        let lineIsBlank = string.substring(with: line).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let target = lineIsBlank ? line : NSRange(location: NSMaxRange(line), length: 0)

        let before = string.substring(to: target.location)
        let after = string.substring(from: NSMaxRange(target))
        var leading = ""
        if !before.isEmpty {
            if !before.hasSuffix("\n") { leading += "\n" }
            if !(before + leading).hasSuffix("\n\n") { leading += "\n" }
        }
        let trailing = after.isEmpty || after.hasPrefix("\n") ? "\n" : "\n\n"

        let start = target.location + leading.utf16.count
        let offset = placeholder.isEmpty ? NSRange(location: NSNotFound, length: 0) : (snippet as NSString).range(of: placeholder)
        // With nothing to fill in (a section break), the cursor goes to the line after it.
        let selection = offset.location == NSNotFound
            ? NSRange(location: start + snippet.utf16.count + 1, length: 0)
            : NSRange(location: start + offset.location, length: offset.length)
        replace(target, with: leading + snippet + trailing, select: selection)
    }

    private func replace(_ range: NSRange, with replacement: String, select selection: NSRange) {
        guard let textView else { return }
        // Keep this edit out of the undo step for the typing around it.
        textView.breakUndoCoalescing()
        guard textView.shouldChangeText(in: range, replacementString: replacement) else { return }
        textView.replaceCharacters(in: range, with: replacement)
        textView.didChangeText()
        textView.setSelectedRange(selection)
        textView.scrollRangeToVisible(selection)
        textView.window?.makeFirstResponder(textView)
    }

    /// Double-clicking a word can take the space after it, and `** bold **`
    /// doesn't parse, so styles apply to the selection without its outer spaces.
    private func trimmingWhitespace(_ range: NSRange, in string: NSString) -> NSRange {
        var start = range.location
        var end = NSMaxRange(range)
        let spaces = CharacterSet.whitespacesAndNewlines
        while start < end, let scalar = Unicode.Scalar(string.character(at: start)), spaces.contains(scalar) { start += 1 }
        while end > start, let scalar = Unicode.Scalar(string.character(at: end - 1)), spaces.contains(scalar) { end -= 1 }
        return NSRange(location: start, length: end - start)
    }

    static func relativePath(to file: URL, from directory: URL) -> String {
        let base = directory.standardizedFileURL.pathComponents
        let target = file.standardizedFileURL.pathComponents
        var shared = 0
        while shared < min(base.count, target.count - 1), base[shared] == target[shared] { shared += 1 }
        return (Array(repeating: "..", count: base.count - shared) + target[shared...]).joined(separator: "/")
    }
}
