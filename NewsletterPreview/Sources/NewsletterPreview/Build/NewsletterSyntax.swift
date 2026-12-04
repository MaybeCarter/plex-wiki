import Foundation

/// The themes and blocks build_newsletter.py supports, as its describe()
/// reports them. The theme picker and Insert Block menu are built from this,
/// so adding a block to the script adds it to the app too.
struct NewsletterSyntax: Decodable, Equatable, Sendable {
    struct Theme: Decodable, Equatable, Identifiable, Sendable {
        let name: String
        let label: String
        /// Other words the front matter accepts, like "red" for outage.
        let aliases: [String]
        /// The subject this kind of email goes out with, where `{date}` is the
        /// front matter's date. nil from a script that doesn't say.
        var subject: String? = nil

        var id: String { name }
    }

    struct Block: Decodable, Equatable, Identifiable, Sendable {
        let name: String
        let title: String
        /// SF Symbol for the menu item.
        let symbol: String
        /// A filled-in example, inserted as-is.
        let example: String
        /// The part of `example` to select after inserting it.
        let placeholder: String

        var id: String { name }

        /// Whether the example is just a tag pair around one line of content
        /// (like [note]), so selected text can become its content instead.
        var wrapsSelection: Bool {
            let lines = example.split(separator: "\n", omittingEmptySubsequences: false)
            return lines.count == 3 && lines[0] == "[\(name)]" && lines[2] == "[/\(name)]"
        }
    }

    /// What a blank newsletter of a theme starts with.
    struct Template: Decodable, Equatable, Sendable {
        let theme: String
        let subtitle: String
        let closing: String
        let body: String
    }

    let themes: [Theme]
    let blocks: [Block]
    /// nil from a script that doesn't define any.
    let templates: [Template]?

    /// The theme a newsletter has with no `theme:` line.
    static let defaultThemeName = "default"

    /// The subject for a theme the script gives none for.
    static let defaultSubject = "Hyperdrive Newsletter: {date}"

    /// Until the script has answered (or for an older script without
    /// describe()): the standard themes, and no blocks to insert.
    static let fallback = NewsletterSyntax(
        themes: [
            Theme(name: "default", label: "Newsletter", aliases: [], subject: defaultSubject),
            Theme(name: "outage", label: "Outage", aliases: [], subject: "Hyperdrive Outage"),
            Theme(name: "resolved", label: "Resolved", aliases: [], subject: "Hyperdrive Restored"),
        ],
        blocks: [],
        templates: nil
    )

    /// The theme a front matter `theme:` value selects, matching the script's own rules.
    func themeName(forFrontMatter value: String?) -> String {
        guard let value = value?.trimmingCharacters(in: .whitespaces).lowercased(), !value.isEmpty else {
            return Self.defaultThemeName
        }
        return themes.first { $0.name == value || $0.aliases.contains(value) }?.name ?? Self.defaultThemeName
    }

    /// The subject the Send window starts with, matching the script's
    /// default_subject(): the theme's subject with the date filled in, or
    /// left off (with the punctuation before it) when there's no date.
    func subject(forFrontMatterTheme theme: String?, date: String) -> String {
        let name = themeName(forFrontMatter: theme)
        let template = themes.first { $0.name == name }?.subject ?? Self.defaultSubject
        let date = date.trimmingCharacters(in: .whitespaces)
        if !date.isEmpty {
            return template.replacing("{date}", with: date)
        }
        return template.replacing(/\W*\{date\}/, with: "").trimmingCharacters(in: .whitespaces)
    }
}
