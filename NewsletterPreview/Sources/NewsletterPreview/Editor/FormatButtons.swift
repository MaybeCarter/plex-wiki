import SwiftUI

/// The format bar's row of buttons. Hovering one puts its syntax in `hint`.
struct FormatButtons: View {
    let editor: EditorController
    let blocks: [NewsletterSyntax.Block]
    @Binding var hint: String?

    var body: some View {
        HStack(spacing: 2) {
            FormatButton(title: "Bold", systemImage: "bold", syntax: "**bold**   ⌘B", hint: $hint, action: editor.bold)
            FormatButton(title: "Italic", systemImage: "italic", syntax: "_italic_   ⌘I", hint: $hint, action: editor.italic)
            FormatButton(title: "Strikethrough", systemImage: "strikethrough", syntax: "~~strikethrough~~   ⇧⌘X", hint: $hint,
                         action: editor.strikethrough)
            FormatButton(title: "Link", systemImage: "link", syntax: "[text](https://…)   ⌘K   alone on a line: a button",
                         hint: $hint, action: editor.link)
            FormatButton(title: "Keep Together", systemImage: "text.word.spacing",
                         syntax: "20&nbsp;TB keeps words on one line", hint: $hint, action: editor.keepTogether)
            FormatButton(title: "Footnote", systemImage: "textformat.superscript", syntax: "text[^1]   [^1]: The footnote.",
                         hint: $hint, action: editor.footnote)

            Divider()
                .frame(height: 16)
                .padding(.horizontal, 6)

            FormatButton(title: "Section Heading", systemImage: "number", syntax: "## Section heading",
                         hint: $hint, action: editor.sectionHeading)
            FormatButton(title: "List", systemImage: "list.bullet", syntax: "* List item", hint: $hint, action: editor.listItem)
            FormatButton(title: "Numbered List", systemImage: "list.number", syntax: "1. First step", hint: $hint,
                         action: editor.numberedList)
            FormatButton(title: "Quote", systemImage: "text.quote", syntax: "> Quote   > — Who said it", hint: $hint,
                         action: editor.quote)
            FormatButton(title: "Image", systemImage: "photo", syntax: "[img] file.png | Caption (or drop an image)",
                         hint: $hint, action: editor.insertImage)

            Divider()
                .frame(height: 16)
                .padding(.horizontal, 6)

            Menu("Insert Block", systemImage: "plus.square") {
                InsertBlockItems(editor: editor, blocks: blocks)
            }
            .menuIndicator(.visible)
            .fixedSize()
            .disabled(blocks.isEmpty)
            .onHover(perform: showBlockHint)

            Spacer(minLength: 0)
        }
        .buttonStyle(.accessoryBar)
        .padding(.horizontal, 8)
        .frame(minHeight: 34)
    }

    private func showBlockHint(_ inside: Bool) {
        hint = inside ? "[block] … [/block]" : nil
    }
}
