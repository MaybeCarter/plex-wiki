import AppKit

/// The editor's scroll view. It reports scrolling as the user does it, apart
/// from the scrolling the text view does itself to keep the insertion point in
/// view, and what's left over once the editor has reached its top or bottom.
final class EditorScrollView: NSScrollView {
    /// About to scroll because of the scroll wheel or trackpad.
    var onUserScroll: (() -> Void)?
    /// Points scrolled past the editor's top (negative) or bottom (positive).
    var onScrollPastEdge: ((Double) -> Void)?

    override func scrollWheel(with event: NSEvent) {
        let delta = -event.scrollingDeltaY * (event.hasPreciseScrollingDeltas ? 1 : verticalLineScroll)
        guard delta != 0 else { return super.scrollWheel(with: event) }
        onUserScroll?()
        // Checked before scrolling, so the event that reaches the edge isn't counted twice.
        let wasAtEdge = isAtEdge(scrollingBy: delta)
        super.scrollWheel(with: event)
        if wasAtEdge { onScrollPastEdge?(delta) }
    }

    /// Whether there's no scrolling left in the direction of `delta`.
    func isAtEdge(scrollingBy delta: Double) -> Bool {
        let visible = contentView.bounds
        let scrollable = max(0, (documentView?.frame.height ?? 0) - visible.height)
        return delta < 0 ? visible.minY <= 0.5 : visible.minY >= scrollable - 0.5
    }
}
