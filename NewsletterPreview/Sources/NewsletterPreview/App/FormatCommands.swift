import SwiftUI

/// The Format menu: everything in the format bar, plus the theme.
struct FormatCommands: Commands {
    @FocusedValue(\.editorController) private var editor
    @FocusedValue(\.previewModel) private var model
    @FocusedValue(\.themeChoice) private var themeChoice

    var body: some Commands {
        CommandMenu("Format") {
            Button("Bold") { editor?.bold() }
                .keyboardShortcut("b")
            Button("Italic") { editor?.italic() }
                .keyboardShortcut("i")
            Button("Strikethrough") { editor?.strikethrough() }
                .keyboardShortcut("x", modifiers: [.command, .shift])
            Button("Link") { editor?.link() }
                .keyboardShortcut("k")
            Button("Keep Words Together") { editor?.keepTogether() }
            Button("Footnote") { editor?.footnote() }
            Divider()
            Button("Section Heading") { editor?.sectionHeading() }
            Button("List") { editor?.listItem() }
            Button("Numbered List") { editor?.numberedList() }
            Button("Quote") { editor?.quote() }
            Button("Image…") { editor?.insertImage() }
            Menu("Insert Block") {
                if let editor, let model {
                    InsertBlockItems(editor: editor, blocks: model.syntax.blocks)
                }
            }
            .disabled(editor == nil || model?.syntax.blocks.isEmpty != false)
            Divider()
            if let themeChoice, let model {
                Picker("Theme", selection: themeChoice) {
                    ForEach(model.syntax.themes) { theme in
                        Text(theme.label)
                            .tag(theme.name)
                    }
                }
            }
        }
    }
}
