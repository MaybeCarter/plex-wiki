import SwiftUI

/// One warning, as a button that goes to its line in the editor.
struct WarningRow: View {
    let warning: BuildWarning
    let onSelectLine: (Int) -> Void

    var body: some View {
        Button(action: select) {
            Label {
                let line = Text("Line \(warning.line)").bold()
                Text("\(line)  \(warning.message)")
                    .multilineTextAlignment(.leading)
            } icon: {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.yellow)
            }
        }
        .buttonStyle(.plain)
        .help("Go to line \(warning.line)")
    }

    private func select() {
        onSelectLine(warning.line)
    }
}
