import SwiftUI

/// The window toolbar: the theme in the middle, the preview controls on the right.
/// Each of these is also in the menu bar (Format > Theme, View, File > Export as HTML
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
                        .help(Self.help(forTheme: theme.name))
                }
            }
            .pickerStyle(.segmented)
        }
        // Without this the toolbar packs the controls below in beside the theme picker.
        ToolbarSpacer(.flexible)
        ToolbarItemGroup(placement: .primaryAction) {
            Picker("Preview Width", selection: $previewWidth) {
                ForEach(PreviewWidth.allCases) { width in
                    Label(width.label, systemImage: width.systemImage)
                        // Icon-only segments otherwise read the symbol's own name, like "Do Not Disturb" for the moon.
                        .accessibilityLabel(width.label)
                        .help(width.help)
                }
            }
            .pickerStyle(.segmented)

            Picker("Preview Appearance", selection: $previewAppearance) {
                ForEach(PreviewAppearance.allCases) { appearance in
                    Label(appearance.label, systemImage: appearance.systemImage)
                        .accessibilityLabel(appearance.label)
                        .help(appearance.help)
                }
            }
            .pickerStyle(.segmented)

            Button("Export as HTML", systemImage: "square.and.arrow.up", action: model.export)
                .help("Save an HTML copy next to the newsletter")

            Button("Send Newsletter", systemImage: "paperplane") { model.isShowingSend = true }
                .help("Email this newsletter to your Plex users")
        }
    }

    /// What each of build_newsletter.py's themes is for.
    private static func help(forTheme name: String) -> String {
        switch name {
        case "default": "Amber design, for regular issues"
        case "outage": "Red design, for when Hyperdrive is down"
        case "resolved": "Green design, for when it's back up"
        default: ""
        }
    }
}
