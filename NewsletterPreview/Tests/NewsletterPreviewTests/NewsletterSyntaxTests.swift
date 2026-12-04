import Testing
@testable import NewsletterPreview

struct NewsletterSyntaxTests {
    let syntax = NewsletterSyntax(
        themes: [
            .init(name: "default", label: "Newsletter", aliases: ["amber"], subject: "Hyperdrive Newsletter: {date}"),
            .init(name: "outage", label: "Outage", aliases: ["red", "down"], subject: "Hyperdrive Outage"),
            .init(name: "resolved", label: "Resolved", aliases: []),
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

    @Test func subjectFollowsTheTheme() {
        #expect(syntax.subject(forFrontMatterTheme: nil, date: "Dec 2026") == "Hyperdrive Newsletter: Dec 2026")
        #expect(syntax.subject(forFrontMatterTheme: "red", date: "Dec 2026") == "Hyperdrive Outage")
        #expect(syntax.subject(forFrontMatterTheme: "purple", date: "Dec 2026") == "Hyperdrive Newsletter: Dec 2026")
        // No date: the date and the colon before it are left off.
        #expect(syntax.subject(forFrontMatterTheme: "", date: "  ") == "Hyperdrive Newsletter")
        // A theme the script gives no subject for gets the newsletter's.
        #expect(syntax.subject(forFrontMatterTheme: "resolved", date: "Dec 2026") == "Hyperdrive Newsletter: Dec 2026")
    }

    @Test func zoomSteps() {
        #expect(PreviewZoom.larger(than: 1) == 1.1)
        #expect(PreviewZoom.smaller(than: 1) == 0.9)
        #expect(PreviewZoom.larger(than: 3) == 3)
        #expect(PreviewZoom.smaller(than: 0.5) == 0.5)
    }
}
