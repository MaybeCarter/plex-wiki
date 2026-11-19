import SwiftUI

/// Things the script built but probably weren't meant, like an unclosed
/// block. Clicking one moves the editor to its line.
struct WarningBanner: View {
    let warnings: [BuildWarning]
    let onSelectLine: (Int) -> Void

    var body: some View {
        Banner(tint: .yellow) {
            VStack(alignment: .leading, spacing: 8) {
                ForEach(warnings) { warning in
                    WarningRow(warning: warning, onSelectLine: onSelectLine)
                }
            }
        }
    }
}
