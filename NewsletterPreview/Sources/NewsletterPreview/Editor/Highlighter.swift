import AppKit

/// Lightly colors the newsletter syntax so the structure stands out.
enum Highlighter {
    nonisolated(unsafe) static let font = NSFont.monospacedSystemFont(ofSize: 13, weight: .regular)
    nonisolated(unsafe) static let boldFont = NSFont.monospacedSystemFont(ofSize: 13, weight: .bold)
    nonisolated(unsafe) static let italicFont = NSFontManager.shared.convert(font, toHaveTrait: .italicFontMask)

    nonisolated(unsafe) static let baseAttributes: [NSAttributedString.Key: Any] = [
        .font: font,
        .foregroundColor: NSColor.textColor,
    ]

    nonisolated(unsafe) static let rules: [(NSRegularExpression, [NSAttributedString.Key: Any])] = [
        // --- section break (first, so the front matter's own --- lines stay gray)
        (regex(#"^(-{3,}|\*{3,}|_{3,})[ \t]*$"#), [.foregroundColor: NSColor.systemOrange]),
        // front matter
        (regex(#"\A---\n[\s\S]*?\n---"#), [.foregroundColor: NSColor.secondaryLabelColor]),
        // ## Section header
        (regex(#"^##\s.*$"#), [.font: boldFont, .foregroundColor: NSColor.systemOrange]),
        // [block] / [/block] tags and the " | " column separators
        (regex(#"^\[/?\w+\]"#), [.font: boldFont, .foregroundColor: NSColor.systemPurple]),
        (regex(#" \| "#), [.foregroundColor: NSColor.systemPurple]),
        // **bold**
        (regex(#"\*\*[^*\n]+\*\*"#), [.font: boldFont]),
        // _italic_
        (regex(#"(?<!\w)_[^_\n]+_(?!\w)"#), [.font: italicFont]),
        // ~~strikethrough~~
        (regex(#"~~[^~\n]+~~"#), [.strikethroughStyle: NSUnderlineStyle.single.rawValue]),
        // > quote lines
        (regex(#"^>.*$"#), [.foregroundColor: NSColor.secondaryLabelColor]),
        // list markers: * - 1. (indented ones too, for lists inside lists)
        (regex(#"(?<=^[ \t]{0,16})(\*|-|\d+[.)])(?=\s)"#), [.font: boldFont, .foregroundColor: NSColor.systemPurple]),
        // [^1] footnote references and [^1]: definitions
        (regex(#"\[\^[^\]\s]+\]:?"#), [.foregroundColor: NSColor.systemPurple]),
        // the (url) half of [text](url)
        (regex(#"(?<=\])\([^)\s]+\)"#), [.foregroundColor: NSColor.tertiaryLabelColor]),
        // {{placeholder}}, including one in an image's description, which the preview can't show
        (regex(#"\{\{[^\n]*?\}\}"#), [.foregroundColor: NSColor.systemRed]),
        // `code` (last, since nothing inside it counts as other formatting)
        (regex(#"`[^`\n]+`"#), [.font: font, .foregroundColor: NSColor.systemTeal, .strikethroughStyle: 0]),
    ]

    static func regex(_ pattern: String) -> NSRegularExpression {
        do {
            return try NSRegularExpression(pattern: pattern, options: .anchorsMatchLines)
        } catch {
            fatalError("Invalid highlighting pattern \(pattern): \(error)")
        }
    }

    /// Recolors the whole text; newsletters are small enough that this is instant.
    static func apply(to storage: NSTextStorage) {
        let range = NSRange(location: 0, length: storage.length)
        storage.setAttributes(baseAttributes, range: range)
        for (regex, attributes) in rules {
            regex.enumerateMatches(in: storage.string, range: range) { match, _, _ in
                if let match {
                    storage.addAttributes(attributes, range: match.range)
                }
            }
        }
    }
}
