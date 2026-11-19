import Testing
@testable import NewsletterPreview

struct NewsletterDocumentTests {
    private func document(_ text: String) -> NewsletterDocument {
        var document = NewsletterDocument()
        document.text = text
        return document
    }

    @Test func readsThemeAsWritten() {
        #expect(document("---\ndate: Jun 2026\ntheme: red \n---\n\nHi").themeValue == "red")
        #expect(document("---\ndate: Jun 2026\n---\n\nHi").themeValue == nil)
        #expect(document("theme: outage\n\nNo front matter").themeValue == nil)
    }

    @Test func addsReplacesAndRemovesThemeLine() {
        var newsletter = document("---\ndate: Jun 2026\n---\n\nHi")
        newsletter.themeValue = "outage"
        #expect(newsletter.text == "---\ndate: Jun 2026\ntheme: outage\n---\n\nHi")
        newsletter.themeValue = "resolved"
        #expect(newsletter.text == "---\ndate: Jun 2026\ntheme: resolved\n---\n\nHi")
        newsletter.themeValue = nil
        #expect(newsletter.text == "---\ndate: Jun 2026\n---\n\nHi")
    }

    @Test func addsFrontMatterIfMissing() {
        var newsletter = document("Hi")
        newsletter.themeValue = "outage"
        #expect(newsletter.text == "---\ntheme: outage\n---\n\nHi")
    }

    private let templates = [
        NewsletterSyntax.Template(theme: "default", subtitle: "Recent updates", closing: "Happy streaming!", body: "Hi all!\n"),
        NewsletterSyntax.Template(theme: "outage", subtitle: "Hyperdrive is offline", closing: "Thanks for your patience!",
                                  body: "Hi everyone,\n\n[status]\nPlex | down\n[/status]\n"),
    ]

    @Test func blankBodyGetsTemplate() {
        var newsletter = document("---\ndate: Oct 2026\nsubtitle: Recent updates\n---\n\n")
        let changed = newsletter.applyTemplate(for: "default", from: templates)
        #expect(changed)
        #expect(newsletter.text == "---\ndate: Oct 2026\nsubtitle: Recent updates\nclosing: Happy streaming!\n---\n\nHi all!\n")
    }

    @Test func untouchedTemplateSwapsWithTheType() {
        var newsletter = document("---\ndate: Oct 2026\nsubtitle: Recent updates\nclosing: Happy streaming!\n---\n\nHi all!\n")
        let changed = newsletter.applyTemplate(for: "outage", from: templates)
        #expect(changed)
        #expect(newsletter.frontMatterValue("subtitle") == "Hyperdrive is offline")
        #expect(newsletter.frontMatterValue("closing") == "Thanks for your patience!")
        #expect(newsletter.body.contains("[status]"))
    }

    @Test func writtenBodyAndSubtitleAreLeftAlone() {
        var newsletter = document("---\nsubtitle: Severance, brought to you by Quantum Fiber\n---\n\nHi all!\n")
        let changed = newsletter.applyTemplate(for: "outage", from: templates)
        #expect(changed)
        #expect(newsletter.frontMatterValue("subtitle") == "Severance, brought to you by Quantum Fiber")

        var edited = document("---\ndate: Oct 2026\n---\n\nThe fiber line got cut.\n")
        let editedChanged = edited.applyTemplate(for: "outage", from: templates)
        #expect(editedChanged == false)
        #expect(edited.body == "\nThe fiber line got cut.\n")
    }
}
