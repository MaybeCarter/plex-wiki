import SwiftUI

/// The window toolbar: the theme in the middle, the preview controls on the right.
/// Each of these is also in the menu bar (Format > Theme, View, File > Export HTML
/// and Send Newsletter).
struct EditorToolbar: ToolbarContent {
    let themes: [NewsletterSyntax.Theme]
    @Binding var theme: String
    @Binding var previewWidth: PreviewWidth
    @Binding var previewAppearance: PreviewAppearance
    let model: PreviewModel

    var body: some ToolbarContent {
        ToolbarItem(placement: .principal) {
            Picker("Theme", selection: $theme) {
                ForEach(themes) { theme in
                    Text(theme.label)
                        .tag(theme.name)
                }
            }
            .pickerStyle(.segmented)
            .help("Amber for regular issues, red for an outage, green once it's fixed")
        }
        // Without this the toolbar packs the controls below in beside the theme picker.
        ToolbarSpacer(.flexible)
        ToolbarItemGroup(placement: .primaryAction) {
            Picker("Preview Width", selection: $previewWidth) {
                ForEach(PreviewWidth.allCases) { width in
                    Label(width.label, systemImage: width.systemImage)
                        // Icon-only segments otherwise read the symbol's own name, like "Do Not Disturb" for the moon.
                        .accessibilityLabel(width.label)
                }
            }
            .pickerStyle(.segmented)
            .help("Preview width")

            Picker("Preview Appearance", selection: $previewAppearance) {
                ForEach(PreviewAppearance.allCases) { appearance in
                    Label(appearance.label, systemImage: appearance.systemImage)
                        .accessibilityLabel(appearance.label)
                }
            }
            .pickerStyle(.segmented)
            .help("Preview the email's light or dark design, or follow the app")

            Button("Export HTML", systemImage: "square.and.arrow.up", action: model.export)
                .help("Write the .html next to the newsletter")

            Button("Send Newsletter", systemImage: "paperplane") { model.isShowingSend = true }
                .help("Email the newsletter to your Plex users")
        }
    }
}
