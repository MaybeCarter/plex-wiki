import AppKit
import SwiftUI

/// A side-by-side split that remembers where its divider was left, through
/// NSSplitView's autosave (SwiftUI's HSplitView doesn't keep it). Resizing the
/// window resizes the trailing pane; the leading one keeps its width.
struct PersistentSplitView<Leading: View, Trailing: View>: NSViewRepresentable {
    /// The key the divider position is saved under.
    let autosaveName: String
    let minimumWidth: CGFloat
    @ViewBuilder let leading: Leading
    @ViewBuilder let trailing: Trailing

    func makeCoordinator() -> Coordinator {
        Coordinator(minimumWidth: minimumWidth)
    }

    func makeNSView(context: Context) -> NSSplitView {
        let splitView = NSSplitView()
        splitView.isVertical = true
        splitView.dividerStyle = .thin
        splitView.delegate = context.coordinator

        let leadingHost = NSHostingView(rootView: leading)
        let trailingHost = NSHostingView(rootView: trailing)
        for host in [leadingHost, trailingHost] as [NSView] {
            splitView.addArrangedSubview(host)
        }
        // Let the split view decide each pane's size, not the SwiftUI content.
        leadingHost.sizingOptions = []
        trailingHost.sizingOptions = []
        splitView.setHoldingPriority(.defaultHigh, forSubviewAt: 0)
        splitView.setHoldingPriority(.defaultLow, forSubviewAt: 1)
        // Set after the panes exist, so the saved position has something to restore.
        splitView.autosaveName = autosaveName
        return splitView
    }

    func updateNSView(_ splitView: NSSplitView, context: Context) {
        (splitView.arrangedSubviews.first as? NSHostingView<Leading>)?.rootView = leading
        (splitView.arrangedSubviews.last as? NSHostingView<Trailing>)?.rootView = trailing
    }

    @MainActor
    final class Coordinator: NSObject, NSSplitViewDelegate {
        let minimumWidth: CGFloat

        init(minimumWidth: CGFloat) {
            self.minimumWidth = minimumWidth
        }

        func splitView(_ splitView: NSSplitView, constrainMinCoordinate proposedMinimumPosition: CGFloat,
                       ofSubviewAt dividerIndex: Int) -> CGFloat {
            max(proposedMinimumPosition, minimumWidth)
        }

        func splitView(_ splitView: NSSplitView, constrainMaxCoordinate proposedMaximumPosition: CGFloat,
                       ofSubviewAt dividerIndex: Int) -> CGFloat {
            min(proposedMaximumPosition, splitView.bounds.width - minimumWidth - splitView.dividerThickness)
        }
    }
}
