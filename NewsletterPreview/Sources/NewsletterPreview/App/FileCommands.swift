import SwiftUI

/// File > Export HTML, after Save.
struct FileCommands: Commands {
    @FocusedValue(\.previewModel) private var model

    var body: some Commands {
        CommandGroup(after: .saveItem) {
            Divider()
            Button("Export HTML", action: export)
                .disabled(model == nil)
        }
    }

    private func export() {
        model?.export()
    }
}
