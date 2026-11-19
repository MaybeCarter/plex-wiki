import AppKit
import UniformTypeIdentifiers

/// The editor's text view. Image files dropped on it become `[img]` lines
/// (through `onDropImages`); every other drag behaves as usual.
final class EditorTextView: NSTextView {
    /// The dropped image files and the character index they were dropped at.
    var onDropImages: (([URL], Int) -> Void)?

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        let operation = super.draggingEntered(sender)
        return imageURLs(in: sender).isEmpty ? operation : .copy
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        let operation = super.draggingUpdated(sender)
        return imageURLs(in: sender).isEmpty ? operation : .copy
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        let urls = imageURLs(in: sender)
        guard !urls.isEmpty, let onDropImages else {
            return super.performDragOperation(sender)
        }
        let point = convert(sender.draggingLocation, from: nil)
        onDropImages(urls, characterIndexForInsertion(at: point))
        return true
    }

    private func imageURLs(in info: NSDraggingInfo) -> [URL] {
        let options: [NSPasteboard.ReadingOptionKey: Any] = [
            .urlReadingFileURLsOnly: true,
            .urlReadingContentsConformToTypes: [UTType.image.identifier],
        ]
        return info.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: options) as? [URL] ?? []
    }
}
