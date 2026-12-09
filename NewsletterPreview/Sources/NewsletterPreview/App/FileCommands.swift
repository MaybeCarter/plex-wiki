import SwiftUI

/// File > Export as HTML and Send Newsletter, after Save.
struct FileCommands: Commands {
    @FocusedValue(\.previewModel) private var model

    var body: some Commands {
        CommandGroup(after: .saveItem) {
            Divider()
            Button("Export as HTML", action: export)
                .disabled(model == nil)
            Button("Send Newsletter…") { model?.isShowingSend = true }
                .keyboardShortcut("d", modifiers: [.command, .shift])
                .disabled(model == nil)
        }
    }

    private func export() {
        model?.export()
    }
}
