import SwiftUI

/// One newsletter window: the source on the left, the live preview on the right.
struct EditorView: View {
    @Binding var document: NewsletterDocument
    let fileURL: URL?

    @State private var model = PreviewModel()
    @State private var editor = EditorController()
    /// Where the editor is scrolled to, which the preview follows.
    @State private var scrollLink = ScrollLink()
    /// The theme picker's selection, kept in step with the front matter.
    @State private var themeChoice = NewsletterSyntax.defaultThemeName
    @AppStorage("previewWidth") private var previewWidth = PreviewWidth.desktop
    @AppStorage("previewZoom") private var previewZoom = PreviewZoom.actualSize
    @AppStorage("previewAppearance") private var previewAppearance = PreviewAppearance.automatic

    private struct BuildInput: Equatable {
        let text: String
        let fileURL: URL?
    }

    /// Words in the markup that aren't misspellings.
    private static let markupWords = ["nbsp", "img", "pref", "preheader", "subtitle", "dateline"]

    var body: some View {
        PersistentSplitView(autosaveName: "EditorPreviewSplit", minimumWidth: 320) {
            VStack(spacing: 0) {
                FormatBar(editor: editor, blocks: model.syntax.blocks) { model.isShowingTopThree = true }
                SourceEditor(text: $document.text, controller: editor, ignoredWords: ignoredWords,
                             scrollLink: scrollLink)
            }
        } trailing: {
            PreviewPane(model: model, width: previewWidth, zoom: previewZoom, appearance: previewAppearance,
                        scrollLink: scrollLink, onSelectLine: editor.revealLine)
        }
        .navigationSubtitle(model.status)
        .toolbar {
            EditorToolbar(themes: model.syntax.themes, theme: $themeChoice, previewWidth: $previewWidth,
                          previewAppearance: $previewAppearance, model: model)
        }
        .focusedSceneValue(\.previewModel, model)
        .focusedSceneValue(\.editorController, editor)
        .focusedSceneValue(\.themeChoice, $themeChoice)
        // Rebuild on every keystroke. Builds take ~1 ms; if one is still
        // running, the model coalesces to the latest text.
        .onChange(of: BuildInput(text: document.text, fileURL: fileURL), initial: true) { _, input in
            model.update(text: input.text, sourceURL: input.fileURL)
            editor.documentURL = input.fileURL
        }
        .onChange(of: frontMatterTheme, initial: true) { _, theme in
            themeChoice = theme
        }
        .onChange(of: themeChoice) { _, choice in
            applyThemeChoice(choice)
        }
        // Once the script has said what its templates are (it answers just
        // after the window opens), a blank newsletter gets the one for its type.
        .onChange(of: model.syntax) {
            applyTemplateIfBlank()
        }
        .sheet(isPresented: $model.isShowingSend) {
            SendSheet(preview: model, subject: defaultSubject)
        }
        .sheet(isPresented: $model.isShowingTopThree) {
            TopThreeSheet(preview: model, folder: fileURL?.deletingLastPathComponent()) { snippet in
                editor.insertSnippet(snippet)
            }
        }
        .onDisappear {
            model.close()
        }
        .task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(0.5))
                model.checkScriptForChanges()
                model.checkImagesForChanges()
            }
        }
    }

    /// "Hyperdrive Newsletter: Nov 2026", from the front matter's date.
    /// "Hyperdrive Restored" for the resolved theme, "Hyperdrive Newsletter: Dec 2026" for a newsletter.
    private var defaultSubject: String {
        model.syntax.subject(forFrontMatterTheme: document.themeValue, date: document.frontMatterValue("date") ?? "")
    }

    /// The theme the front matter selects, by the script's naming.
    private var frontMatterTheme: String {
        model.syntax.themeName(forFrontMatter: document.themeValue)
    }

    private var ignoredWords: [String] {
        Self.markupWords + model.syntax.blocks.map(\.name) + model.syntax.themes.flatMap { [$0.name] + $0.aliases }
    }

    /// Writes a theme picked in the toolbar or menu into the front matter, and
    /// swaps in that type's template if the body hasn't been written yet.
    private func applyThemeChoice(_ choice: String) {
        guard choice != frontMatterTheme else { return }
        var updated = document
        updated.themeValue = choice == NewsletterSyntax.defaultThemeName ? nil : choice
        if let templates = model.syntax.templates {
            updated.applyTemplate(for: choice, from: templates)
        }
        // One change to the document, so it's one step to undo.
        document = updated
    }

    private func applyTemplateIfBlank() {
        guard let templates = model.syntax.templates else { return }
        var updated = document
        if updated.applyTemplate(for: frontMatterTheme, from: templates) {
            document = updated
        }
    }
}
