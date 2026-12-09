import SwiftUI

/// The strip above the editor: buttons for each bit of newsletter markdown,
/// and under them a line that spells out the syntax of whichever one is
/// hovered, so the shortcuts are easy to pick up. Everything here is in the
/// Format and Insert menus too.
struct FormatBar: View {
    let editor: EditorController
    /// The blocks build_newsletter.py offers.
    let blocks: [NewsletterSyntax.Block]
    /// Opens the Most Watched window.
    let showTopThree: () -> Void
    @State private var hint: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            FormatButtons(editor: editor, blocks: blocks, hint: $hint, showTopThree: showTopThree)
            // Its own line at a fixed height, so a long hint never squeezes the buttons.
            Text(hint ?? "Point to a button to see the markdown it writes.")
                .font(.callout.monospaced())
                .foregroundStyle(hint == nil ? .tertiary : .secondary)
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(maxWidth: .infinity, minHeight: 20, alignment: .leading)
                .padding(.horizontal, 12)
                .padding(.bottom, 6)
        }
        .background(.bar)
        .overlay(alignment: .bottom) {
            Divider()
        }
    }
}
