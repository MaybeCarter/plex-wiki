import SwiftUI

/// An icon button in the format bar that shows the syntax it writes while
/// hovered. No tooltip: it would cover the hint line, which says more.
struct FormatButton: View {
    let title: String
    let systemImage: String
    let syntax: String
    @Binding var hint: String?
    let action: () -> Void

    var body: some View {
        Button(title, systemImage: systemImage, action: action)
            .labelStyle(.iconOnly)
            .onHover(perform: updateHint)
    }

    private func updateHint(_ inside: Bool) {
        if inside {
            hint = syntax
        } else if hint == syntax {
            hint = nil
        }
    }
}
