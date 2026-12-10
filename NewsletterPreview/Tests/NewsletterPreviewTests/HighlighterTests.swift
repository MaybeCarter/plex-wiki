import AppKit
import Testing
@testable import NewsletterPreview

@MainActor
struct HighlighterTests {
    /// The color the highlighter gives the character at `offset`.
    private func color(of text: String, at offset: Int) -> NSColor? {
        let storage = NSTextStorage(string: text)
        Highlighter.apply(to: storage)
        return storage.attribute(.foregroundColor, at: offset, effectiveRange: nil) as? NSColor
    }

    @Test func colorsListMarkersInsideListsToo() {
        let text = "* Top\n   * Inside\n     1. Deeper\n"
        #expect(color(of: text, at: 0) == .systemPurple)
        #expect(color(of: text, at: text.distance(of: "* Inside")) == .systemPurple)
        #expect(color(of: text, at: text.distance(of: "1. Deeper")) == .systemPurple)
        #expect(color(of: text, at: text.distance(of: "Inside")) != .systemPurple)
    }

    @Test func placeholdersStandOut() {
        let text = "**{{1,249}} hours** and `{{x}}`"
        #expect(color(of: text, at: text.distance(of: "1,249")) == .systemRed)
        #expect(color(of: text, at: text.distance(of: "hours")) == .textColor)
        #expect(color(of: text, at: text.distance(of: "x")) == .systemTeal)
    }

    @Test func codeIsNotOtherFormatting() {
        let storage = NSTextStorage(string: "a `**b** ~~c~~` **d**")
        Highlighter.apply(to: storage)
        func font(at offset: Int) -> NSFont? { storage.attribute(.font, at: offset, effectiveRange: nil) as? NSFont }
        #expect(color(of: storage.string, at: 3) == .systemTeal)
        #expect(font(at: storage.string.distance(of: "b")) == Highlighter.font)
        #expect(font(at: storage.string.distance(of: "d")) == Highlighter.boldFont)
        #expect(storage.attribute(.strikethroughStyle, at: storage.string.distance(of: "c"), effectiveRange: nil) as? Int == 0)
    }
}

private extension String {
    func distance(of part: String) -> Int {
        utf16.distance(from: startIndex, to: range(of: part)!.lowerBound)
    }
}
