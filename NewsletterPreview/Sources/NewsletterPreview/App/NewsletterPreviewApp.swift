import SwiftUI

@main
struct NewsletterPreviewApp: App {
    init() {
        // Writing to a build worker that has exited should be an error, not a crash.
        signal(SIGPIPE, SIG_IGN)
    }

    var body: some Scene {
        DocumentGroup(newDocument: NewsletterDocument()) { file in
            EditorView(document: file.$document, fileURL: file.fileURL)
        }
        .defaultSize(width: 1400, height: 900)
        .commands {
            // Find, Spelling and Grammar, Substitutions and the rest of the
            // standard Edit menu items the text view supports.
            TextEditingCommands()
            // The standard Format menu, whose contents FormatCommands replaces.
            TextFormattingCommands()
            FileCommands()
            FormatCommands()
            ViewCommands()
            InsertCommands()
        }
    }
}
