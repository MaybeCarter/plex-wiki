import SwiftUI

/// The Format menu, in its standard place between Edit and View: text styles,
/// paragraph styles and the theme. Everything here is in the format bar too.
struct FormatCommands: Commands {
    @FocusedValue(\.editorController) private var editor
    @FocusedValue(\.previewModel) private var model
    @FocusedValue(\.themeChoice) private var themeChoice

    var body: some Commands {
        // Replacing the standard Font and Text items keeps the menu where a Mac
        // app's Format menu goes, rather than after View like a custom menu.
        CommandGroup(replacing: .textFormatting) {
            Button("Bold") { editor?.bold() }
                .keyboardShortcut("b")
            Button("Italic") { editor?.italic() }
                .keyboardShortcut("i")
            Button("Strikethrough") { editor?.strikethrough() }
                .keyboardShortcut("x", modifiers: [.command, .shift])
            Button("Code") { editor?.code() }
                .keyboardShortcut("c", modifiers: [.command, .shift])
            Divider()
            Button("Add Link") { editor?.link() }
                .keyboardShortcut("k")
            Button("Keep Words Together") { editor?.keepTogether() }
            Divider()
            Button("Section Heading") { editor?.sectionHeading() }
            Button("Bulleted List") { editor?.listItem() }
            Button("Numbered List") { editor?.numberedList() }
            Button("Block Quote") { editor?.quote() }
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

/// The Insert menu: images, footnotes and the script's blocks.
struct InsertCommands: Commands {
    @FocusedValue(\.editorController) private var editor
    @FocusedValue(\.previewModel) private var model

    var body: some Commands {
        CommandMenu("Insert") {
            Button("Image…") { editor?.insertImage() }
            Button("Most Watched…") { model?.isShowingTopThree = true }
                .disabled(model == nil)
            Button("Footnote") { editor?.footnote() }
            if let editor, let model, !model.syntax.blocks.isEmpty {
                Divider()
                InsertBlockItems(editor: editor, blocks: model.syntax.blocks)
            }
        }
    }
}
