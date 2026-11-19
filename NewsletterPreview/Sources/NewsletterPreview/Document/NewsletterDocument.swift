import SwiftUI
import UniformTypeIdentifiers

/// A newsletter source file (the markdown-ish .txt that build_newsletter.py reads).
struct NewsletterDocument: FileDocument {
    static let readableContentTypes: [UTType] = [.plainText]

    var text: String

    init() {
        // The body comes from the script's template for the newsletter's type,
        // filled in once the preview has asked the script for it.
        text = """
        ---
        date: \(Date.now.formatted(.dateTime.month(.abbreviated).year()))
        subtitle: Recent updates to your favorite Plex server
        preheader:
        closing: Happy streaming!
        signature: — Carter
        ---

        """
    }

    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents else {
            throw CocoaError(.fileReadCorruptFile)
        }
        text = String(decoding: data, as: UTF8.self)
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: Data(text.utf8))
    }

    /// The value of the `theme:` line in the front matter, as written (it may
    /// be an alias like "red"). Setting nil removes the line.
    var themeValue: String? {
        get { frontMatterValue("theme") }
        set { setFrontMatterValue(newValue, for: "theme") }
    }

    /// A `key: value` line from the front matter, or nil if there isn't one.
    func frontMatterValue(_ key: String) -> String? {
        guard let frontMatter = frontMatterRange,
              let line = text.range(of: "(?m)^\\Q\(key)\\E:.*$", options: .regularExpression, range: frontMatter)
        else { return nil }
        return text[line].dropFirst(key.count + 1).trimmingCharacters(in: .whitespaces)
    }

    /// Replaces a front matter line, adds it just before the closing `---`, or removes it for nil.
    mutating func setFrontMatterValue(_ value: String?, for key: String) {
        let line = value.map { "\(key): \($0)" }
        guard let frontMatter = frontMatterRange else {
            if let line { text = "---\n\(line)\n---\n\n" + text }
            return
        }
        if let existing = text.range(of: "(?m)^\\Q\(key)\\E:.*\n", options: .regularExpression, range: frontMatter) {
            text.replaceSubrange(existing, with: line.map { $0 + "\n" } ?? "")
        } else if let line {
            text.insert(contentsOf: line + "\n", at: frontMatter.upperBound)
        }
    }

    /// Everything after the front matter.
    var body: String {
        get { String(text[bodyStart...]) }
        set { text.replaceSubrange(bodyStart..., with: "\n" + newValue) }
    }

    /// Fills in `theme`'s template if the body is empty, or is still another
    /// template nobody has edited, so switching types on a fresh newsletter
    /// swaps one for the other. The subtitle and closing change too, unless
    /// they've been rewritten. Returns whether anything changed.
    @discardableResult
    mutating func applyTemplate(for theme: String, from templates: [NewsletterSyntax.Template]) -> Bool {
        func normalized(_ text: String) -> String { text.trimmingCharacters(in: .whitespacesAndNewlines) }
        let current = normalized(body)
        guard current.isEmpty || templates.contains(where: { normalized($0.body) == current }),
              let template = templates.first(where: { $0.theme == theme }),
              normalized(template.body) != current
        else { return false }

        body = template.body
        for (key, keyPath) in [("subtitle", \NewsletterSyntax.Template.subtitle), ("closing", \NewsletterSyntax.Template.closing)] {
            let value = frontMatterValue(key) ?? ""
            if value.isEmpty || templates.contains(where: { $0[keyPath: keyPath] == value }) {
                setFrontMatterValue(template[keyPath: keyPath], for: key)
            }
        }
        return true
    }

    /// Where the body begins: just past the closing `---` line, or the start if there's no front matter.
    private var bodyStart: String.Index {
        guard let frontMatter = frontMatterRange,
              let closing = text.range(of: #"(?m)^---[ \t]*(\n|$)"#, options: .regularExpression,
                                       range: frontMatter.upperBound..<text.endIndex)
        else { return text.startIndex }
        return closing.upperBound
    }

    /// From the start of the text through the newline before the closing `---`.
    private var frontMatterRange: Range<String.Index>? {
        guard text.hasPrefix("---\n"),
              let closing = text.range(of: #"(?m)^---[ \t]*$"#, options: .regularExpression,
                                       range: text.index(text.startIndex, offsetBy: 4)..<text.endIndex)
        else { return nil }
        return text.startIndex..<closing.lowerBound
    }
}
