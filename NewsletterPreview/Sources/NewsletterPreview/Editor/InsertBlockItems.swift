import SwiftUI

/// One item per block the script offers; shared by the format bar's menu and Format > Insert Block.
struct InsertBlockItems: View {
    let editor: EditorController
    let blocks: [NewsletterSyntax.Block]

    var body: some View {
        ForEach(blocks) { block in
            Button(block.title, systemImage: block.symbol) {
                editor.insert(block)
            }
        }
    }
}
