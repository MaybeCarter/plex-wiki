import SwiftUI

/// A tinted card along the bottom of the preview for build messages.
struct Banner<Content: View>: View {
    let tint: Color
    @ViewBuilder let content: Content

    var body: some View {
        ScrollView {
            content
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(12)
        }
        .frame(maxHeight: 180)
        .fixedSize(horizontal: false, vertical: true)
        .background(tint.opacity(0.12), in: .rect(cornerRadius: 10))
        .background(.regularMaterial, in: .rect(cornerRadius: 10))
        .overlay {
            RoundedRectangle(cornerRadius: 10)
                .strokeBorder(tint.opacity(0.4))
        }
        .padding(12)
    }
}
