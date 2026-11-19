import Foundation

/// The steps View > Zoom In and Zoom Out move the preview through.
enum PreviewZoom {
    static let steps = [0.5, 0.67, 0.75, 0.8, 0.9, 1.0, 1.1, 1.25, 1.5, 1.75, 2.0, 2.5, 3.0]
    static let actualSize = 1.0

    static func larger(than zoom: Double) -> Double {
        steps.first { $0 > zoom + 0.001 } ?? zoom
    }

    static func smaller(than zoom: Double) -> Double {
        steps.last { $0 < zoom - 0.001 } ?? zoom
    }
}
