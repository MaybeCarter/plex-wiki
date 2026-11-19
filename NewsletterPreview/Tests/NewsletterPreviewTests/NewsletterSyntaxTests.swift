import Testing
@testable import NewsletterPreview

struct NewsletterSyntaxTests {
    let syntax = NewsletterSyntax(
        themes: [
            .init(name: "default", label: "Newsletter", aliases: ["amber"]),
            .init(name: "outage", label: "Outage", aliases: ["red", "down"]),
        ],
        blocks: [],
        templates: nil
    )

    @Test func resolvesThemeNamesAndAliases() {
        #expect(syntax.themeName(forFrontMatter: nil) == "default")
        #expect(syntax.themeName(forFrontMatter: "") == "default")
        #expect(syntax.themeName(forFrontMatter: "outage") == "outage")
        #expect(syntax.themeName(forFrontMatter: " Red ") == "outage")
        #expect(syntax.themeName(forFrontMatter: "purple") == "default")
    }

    @Test func zoomSteps() {
        #expect(PreviewZoom.larger(than: 1) == 1.1)
        #expect(PreviewZoom.smaller(than: 1) == 0.9)
        #expect(PreviewZoom.larger(than: 3) == 3)
        #expect(PreviewZoom.smaller(than: 0.5) == 0.5)
    }
}
