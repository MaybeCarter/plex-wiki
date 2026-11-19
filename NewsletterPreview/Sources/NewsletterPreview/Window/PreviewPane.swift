import SwiftUI

/// The right side of the window: the rendered newsletter, with build errors
/// or warnings over its bottom edge.
struct PreviewPane: View {
    let model: PreviewModel
    let width: PreviewWidth
    let zoom: Double
    let appearance: PreviewAppearance
    let scrollLink: ScrollLink
    /// Jumps the editor to a warning's line.
    let onSelectLine: (Int) -> Void

    var body: some View {
        Group {
            if let previewURL = model.previewURL, let baseDirectory = model.baseDirectory {
                NewsletterWebView(fileURL: previewURL, html: model.html, baseDirectory: baseDirectory,
                                  revision: model.revision, scrollLink: scrollLink, zoom: zoom,
                                  appearance: appearance.appearance)
                    .frame(maxWidth: width.maxWidth)
                    .frame(maxWidth: .infinity)
                    .background(Color(nsColor: .underPageBackgroundColor))
            } else if model.errorMessage == nil {
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                Color.clear
            }
        }
        .overlay(alignment: .bottom) {
            if let errorMessage = model.errorMessage {
                ErrorBanner(message: errorMessage)
            } else if !model.warnings.isEmpty {
                WarningBanner(warnings: model.warnings, onSelectLine: onSelectLine)
            }
        }
    }
}
