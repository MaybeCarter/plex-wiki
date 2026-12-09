import Foundation

/// Carries the editor's scroll position to the preview, so the two stay lined
/// up. It changes on every frame of a scroll, so it skips SwiftUI state, which
/// would redraw the whole window each time.
@MainActor
final class ScrollLink {
    struct Position: Equatable {
        /// The point in the editor's text to match, in points from its top.
        var y: Double
        /// Where that point sits in the editor's window: 0 is the top edge, 1 the bottom.
        var anchor: Double
        /// The full height of the editor's text.
        var height: Double
        /// Where each source line starts in the editor's text, for line 1 onward.
        /// The preview pairs these with where the same lines start on the page.
        var lineTops: [Double]
        /// How far, in editor points, the preview averages its position over,
        /// so it speeds up and slows down gradually between sections.
        var smoothing: Double
    }

    /// The averaging window, as a share of the editor's visible height.
    nonisolated static let smoothingShare = 0.3
    /// How far the editor has to scroll, as a share of its visible height,
    /// before its scroll position alone decides what the preview shows.
    nonisolated static let caretFadeShare = 0.5

    private(set) var position = Position(y: 0, anchor: 0, height: 0, lineTops: [], smoothing: 0)
    /// The preview's hook for following along.
    var onChange: ((Position) -> Void)?

    func update(_ newPosition: Position) {
        guard newPosition != position else { return }
        position = newPosition
        onChange?(newPosition)
    }

    /// What the preview matches. Usually that's a point the scroll position
    /// picks. But text that fits in the editor, or nearly, barely scrolls, so
    /// its scroll position says little about which part you're working on,
    /// while the preview can be many screens long. There the insertion point
    /// picks instead, so the preview shows the line you're editing. The switch
    /// fades in over `caretFadeShare` of a screen of scrolling, so the preview
    /// doesn't jump when an edit makes the text just too long to fit.
    nonisolated static func target(visibleTop: Double, visibleHeight: Double, textHeight: Double,
                                   caretY: Double?) -> (y: Double, anchor: Double, smoothing: Double) {
        let scrollable = max(0, textHeight - visibleHeight)
        let anchor = Self.anchor(scrolledFromTop: visibleTop, scrolledFromBottom: scrollable - visibleTop,
                            visibleHeight: visibleHeight)
        let scrolled = (y: visibleTop + anchor * visibleHeight, anchor: anchor,
                        smoothing: visibleHeight * smoothingShare)
        var blended = scrolled
        if let caretY, visibleHeight > 0 {
            let share = max(0, 1 - scrollable / (caretFadeShare * visibleHeight))
            let caretAnchor = min(max(0, (caretY - visibleTop) / visibleHeight), 1)
            // No averaging for the insertion point: it should land on its own line.
            blended = (y: scrolled.y + share * (caretY - scrolled.y),
                       anchor: scrolled.anchor + share * (caretAnchor - scrolled.anchor),
                       smoothing: scrolled.smoothing * (1 - share))
        }
        blended.y = min(max(0, blended.y), textHeight)
        return blended
    }

    /// Where in the editor's height to match the preview: the middle, sliding
    /// to the top edge over the first half screen of scrolling and to the
    /// bottom edge over the last, so the tops and ends of both line up exactly.
    /// Text that scrolls less than a screen has no middle stretch, so each
    /// slide takes half of whatever scrolling there is; otherwise the two would
    /// overlap, and the anchor would jump from near the top edge to near the
    /// bottom where they meet, throwing the preview most of the way down.
    nonisolated static func anchor(scrolledFromTop: Double, scrolledFromBottom: Double, visibleHeight: Double) -> Double {
        let scrollable = scrolledFromTop + scrolledFromBottom
        guard visibleHeight > 0, scrollable > 0 else { return 0 }
        let half = min(visibleHeight, scrollable) / 2
        if scrolledFromTop <= scrolledFromBottom {
            return 0.5 * min(1, max(0, scrolledFromTop) / half)
        }
        return 1 - 0.5 * min(1, max(0, scrolledFromBottom) / half)
    }
}
