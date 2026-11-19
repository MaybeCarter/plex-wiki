import SwiftUI

/// Why the last build failed (usually a Python traceback). The preview
/// underneath stays on the last good render.
struct ErrorBanner: View {
    let message: String

    var body: some View {
        Banner(tint: .red) {
            Label {
                Text(message)
                    .font(.callout.monospaced())
                    .textSelection(.enabled)
            } icon: {
                Image(systemName: "xmark.octagon.fill")
                    .foregroundStyle(.red)
            }
        }
    }
}
