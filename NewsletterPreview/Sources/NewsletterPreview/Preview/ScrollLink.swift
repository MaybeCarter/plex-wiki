import Foundation

/// Carries the editor's scroll position to the preview, so the two stay lined
/// up. It changes on every frame of a scroll, so it skips SwiftUI state, which
/// would redraw the whole window each time.
@MainActor
final class ScrollLink {
    /// A place in the editor's text to line the preview up with.
    struct Point: Equatable {
        /// In points from the top of the text.
        var y: Double
        /// Where that sits in the editor's window: 0 is the top edge, 1 the bottom.
        var anchor: Double
    }

    struct Position: Equatable {
        /// The point the scroll position picks.
        var scroll = Point(y: 0, anchor: 0)
        /// The insertion point's line, as of the last time the preview followed it.
        var caret: Point?
        /// Whether the preview holds the insertion point's line in place. Typing
        /// and moving the insertion point start that; scrolling ends it.
        var followsCaret = false
        /// How many times the preview has started following the insertion point,
        /// so it can tell when it missed one that a scroll quickly ended.
        var caretTurns = 0
        /// All the points scrolled past the editor's top (negative) and bottom
        /// (positive) so far. These scroll the preview directly, so its ends can
        /// be reached even when the editor has no scrolling left.
        var pastEdge = 0.0
        /// The full height of the editor's text.
        var height = 0.0
        /// Where each source line starts in the editor's text, for line 1 onward.
        /// The preview pairs these with where the same lines start on the page.
        var lineTops: [Double] = []
        /// How far, in editor points, the preview averages its position over,
        /// so it speeds up and slows down gradually between sections.
        var smoothing = 0.0
    }

    /// The averaging window, as a share of the editor's visible height.
    nonisolated static let smoothingShare = 0.3

    private(set) var position = Position()
    /// The preview's hook for following along.
    var onChange: ((Position) -> Void)?

    func update(_ newPosition: Position) {
        guard newPosition != position else { return }
        position = newPosition
        onChange?(newPosition)
    }

    /// The point the scroll position picks. It depends on nothing else, so the
    /// same scroll position always means the same place in the newsletter.
    nonisolated static func scrollPoint(visibleTop: Double, visibleHeight: Double, textHeight: Double) -> Point {
        let scrollable = max(0, textHeight - visibleHeight)
        // Ignore the bounce past either end.
        let top = min(max(0, visibleTop), scrollable)
        let anchor = Self.anchor(scrolledFromTop: top, scrolledFromBottom: scrollable - top, visibleHeight: visibleHeight)
        return Point(y: min(top + anchor * visibleHeight, textHeight), anchor: anchor)
    }

    /// The insertion point's line, at the same height in the preview as in the editor.
    nonisolated static func caretPoint(caretY: Double, visibleTop: Double, visibleHeight: Double) -> Point {
        Point(y: caretY, anchor: visibleHeight > 0 ? min(max(0, (caretY - visibleTop) / visibleHeight), 1) : 0)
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
