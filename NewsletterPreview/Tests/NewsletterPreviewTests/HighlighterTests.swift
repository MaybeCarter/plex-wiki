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
}

private extension String {
    func distance(of part: String) -> Int {
        utf16.distance(from: startIndex, to: range(of: part)!.lowerBound)
    }
}
