import AppKit

/// Which of the email's designs the preview shows: whatever the app is
/// using (like Apple Mail following the system), or always light or dark.
enum PreviewAppearance: String, CaseIterable, Identifiable {
    case automatic, light, dark

    var id: Self { self }

    var label: String {
        switch self {
        case .automatic: "Automatic"
        case .light: "Light"
        case .dark: "Dark"
        }
    }

    var systemImage: String {
        switch self {
        case .automatic: "circle.lefthalf.filled"
        case .light: "sun.max"
        case .dark: "moon"
        }
    }

    /// nil follows the app's appearance.
    var appearance: NSAppearance? {
        switch self {
        case .automatic: nil
        case .light: NSAppearance(named: .aqua)
        case .dark: NSAppearance(named: .darkAqua)
        }
    }
}
