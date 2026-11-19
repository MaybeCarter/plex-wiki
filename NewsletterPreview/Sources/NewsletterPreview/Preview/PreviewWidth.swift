import Foundation

/// How wide the preview renders: the full pane, or a phone's width.
enum PreviewWidth: String, CaseIterable, Identifiable {
    case desktop, phone

    var id: Self { self }

    var maxWidth: CGFloat? {
        switch self {
        case .desktop: nil
        case .phone: 390
        }
    }

    var label: String {
        switch self {
        case .desktop: "Desktop"
        case .phone: "Phone"
        }
    }

    var systemImage: String {
        switch self {
        case .desktop: "desktopcomputer"
        case .phone: "iphone"
        }
    }
}
