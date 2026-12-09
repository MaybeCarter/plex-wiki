import AppKit
import JavaScriptCore
import SwiftUI
import Testing
@testable import NewsletterPreview

struct ScrollLinkTests {
    @Test func anchorIsTheMiddleAwayFromTheEnds() {
        #expect(ScrollLink.anchor(scrolledFromTop: 2000, scrolledFromBottom: 2000, visibleHeight: 800) == 0.5)
    }

    @Test func anchorSlidesToTheTopEdgeAtTheStart() {
        #expect(ScrollLink.anchor(scrolledFromTop: 0, scrolledFromBottom: 3000, visibleHeight: 800) == 0)
        #expect(ScrollLink.anchor(scrolledFromTop: 200, scrolledFromBottom: 3000, visibleHeight: 800) == 0.25)
        #expect(ScrollLink.anchor(scrolledFromTop: 400, scrolledFromBottom: 3000, visibleHeight: 800) == 0.5)
    }

    @Test func anchorSlidesToTheBottomEdgeAtTheEnd() {
        #expect(ScrollLink.anchor(scrolledFromTop: 3000, scrolledFromBottom: 0, visibleHeight: 800) == 1)
        #expect(ScrollLink.anchor(scrolledFromTop: 3000, scrolledFromBottom: 200, visibleHeight: 800) == 0.75)
    }

    @Test func shortScrollsSlideFromTopToBottomWithoutJumping() {
        // 200 points of scrolling, less than one 800-point screen: the slides
        // toward each edge overlap, so the anchor has to move evenly across the
        // whole scroll instead of jumping where they meet.
        let anchors = stride(from: 0.0, through: 200, by: 1).map {
            ScrollLink.anchor(scrolledFromTop: $0, scrolledFromBottom: 200 - $0, visibleHeight: 800)
        }
        #expect(anchors.first == 0)
        #expect(anchors.last == 1)
        #expect(anchors[100] == 0.5)
        #expect(zip(anchors, anchors.dropFirst()).allSatisfy { $1 - $0 >= 0 && $1 - $0 < 0.01 })
    }

    @Test func textThatFitsStaysAtTheTop() {
        #expect(ScrollLink.anchor(scrolledFromTop: 0, scrolledFromBottom: 0, visibleHeight: 800) == 0)
    }

    @Test func textThatFitsFollowsTheInsertionPoint() {
        // 600 points of text in an 800-point editor: it can't scroll, so the
        // line being edited, 400 points down, sits halfway down both windows.
        let target = ScrollLink.target(visibleTop: 0, visibleHeight: 800, textHeight: 600, caretY: 400)
        #expect(target.y == 400)
        #expect(target.anchor == 0.5)
        #expect(target.smoothing == 0)
    }

    @Test func longTextFollowsTheScrollPositionOnly() {
        let withCaret = ScrollLink.target(visibleTop: 1000, visibleHeight: 800, textHeight: 5000, caretY: 1100)
        let without = ScrollLink.target(visibleTop: 1000, visibleHeight: 800, textHeight: 5000, caretY: nil)
        #expect(withCaret == without)
        #expect(without.y == 1400)
        #expect(without.anchor == 0.5)
        #expect(without.smoothing == 240)
    }

    @Test func textGrowingPastTheWindowDoesNotJump() {
        // Typing near the middle until the text no longer fits: the editor
        // stays scrolled to the top, and the preview hands over gradually.
        let targets = stride(from: 600.0, through: 1600, by: 1).map {
            ScrollLink.target(visibleTop: 0, visibleHeight: 800, textHeight: $0, caretY: 400)
        }
        #expect(targets.first?.y == 400)
        #expect(targets.last?.y == 0)
        #expect(zip(targets, targets.dropFirst()).allSatisfy {
            abs($1.y - $0.y) <= 1.000001 && abs($1.anchor - $0.anchor) < 0.01 && abs($1.smoothing - $0.smoothing) < 1
        })
    }

    @MainActor @Test func onlyRealChangesReachThePreview() {
        let link = ScrollLink()
        var received: [ScrollLink.Position] = []
        link.onChange = { received.append($0) }
        let position = ScrollLink.Position(y: 400, anchor: 0.5, height: 3000, lineTops: [16, 32, 48], smoothing: 240)
        link.update(position)
        link.update(position)
        #expect(received == [position])
    }
}

@MainActor
struct EditorLineTopsTests {
    @Test func everyLineHasAStartAndTheyRise() throws {
        let textView = NSTextView(usingTextLayoutManager: true)
        textView.frame = NSRect(x: 0, y: 0, width: 300, height: 2000)
        textView.textContainerInset = NSSize(width: 14, height: 16)
        textView.font = Highlighter.font
        textView.string = "## Heading\n\nA paragraph long enough to wrap onto several lines in a narrow editor, "
            + "so its line takes up more height than the others.\n\nShort line\n[data]\n1 | one\n[/data]"
        let tops = SourceEditor.Coordinator.lineTops(in: textView)
        #expect(tops.count == 8)
        #expect(tops.first == 16)
        #expect(zip(tops, tops.dropFirst()).allSatisfy { $0 < $1 })
        // The wrapped paragraph (line 3) is taller than a one-line line.
        #expect(tops[3] - tops[2] > 2 * (tops[5] - tops[4]))
    }
}

/// A real editor in a window, the way the app sets one up.
@MainActor
struct EditorCaretTests {
    let text = "---\ndate: Jan 2027\n---\n\nHappy New Year!\n\n[img] chart.png | A caption\n\nHowever, \n\n"
        + "A paragraph long enough to wrap onto several lines in a narrow editor, so the insertion point "
        + "can sit on a line that isn't its paragraph's first.\n\nThe end.\n"

    private func makeEditor(link: ScrollLink) -> (NSTextView, SourceEditor.Coordinator, NSWindow) {
        var source = text
        let editor = SourceEditor(text: Binding(get: { source }, set: { source = $0 }), controller: EditorController(),
                                  ignoredWords: [], scrollLink: link)
        let coordinator = editor.makeCoordinator()
        let textView = EditorTextView(usingTextLayoutManager: true)
        textView.isVerticallyResizable = true
        textView.textContainer?.widthTracksTextView = true
        textView.maxSize = NSSize(width: 1e7, height: 1e7)
        textView.textContainerInset = NSSize(width: 14, height: 16)
        textView.font = Highlighter.font
        let scrollView = NSScrollView(frame: NSRect(x: 0, y: 0, width: 300, height: 1200))
        scrollView.documentView = textView
        textView.frame = NSRect(x: 0, y: 0, width: 300, height: 1200)
        textView.string = text
        let window = NSWindow(contentRect: scrollView.frame, styleMask: [.titled], backing: .buffered, defer: false)
        window.contentView = scrollView
        textView.delegate = coordinator
        textView.textStorage?.delegate = coordinator
        if let storage = textView.textStorage { Highlighter.apply(to: storage) }
        return (textView, coordinator, window)
    }

    @Test func insertionPointLineMatchesTheLineStarts() throws {
        let (textView, _, window) = makeEditor(link: ScrollLink())
        let tops = SourceEditor.Coordinator.lineTops(in: textView)
        var offset = 0
        for (index, line) in text.split(separator: "\n", omittingEmptySubsequences: false).dropLast().enumerated() {
            textView.setSelectedRange(NSRange(location: offset, length: 0))
            #expect(SourceEditor.Coordinator.caretY(in: textView) == tops[index])
            offset += (line as Substring).utf16.count + 1
        }
        // Partway into the wrapped paragraph, the insertion point is below its first line.
        let wrapped = (text as NSString).range(of: "isn't")
        textView.setSelectedRange(NSRange(location: wrapped.location, length: 0))
        let paragraph = text.split(separator: "\n", omittingEmptySubsequences: false).firstIndex { $0.hasPrefix("A paragraph") }!
        #expect(try #require(SourceEditor.Coordinator.caretY(in: textView)) > tops[paragraph] + 10)
        _ = window
    }
}

/// Runs the preview's position curve the way the page does.
struct PreviewMappingTests {
    private func positions(points: [[Double]], through end: Double, smoothing: Double) throws -> [Double] {
        let context = try #require(JSContext())
        context.evaluateScript(NewsletterWebView.mappingScript)
        let map = try #require(context.objectForKeyedSubscript("smoothMap"))
        return stride(from: 0.0, through: end, by: 1.0).map {
            map.call(withArguments: [points, $0, smoothing]).toDouble()
        }
    }

    // A tall image: 16 editor points of [img] line become 500 points of page.
    private let points: [[Double]] = [[0, 0], [100, 100], [116, 600], [300, 784]]

    @Test func endsLineUpExactly() throws {
        let page = try positions(points: points, through: 300, smoothing: 90)
        #expect(page.first == 0)
        #expect(page.last == 784)
    }

    @Test func neverMovesBackward() throws {
        let page = try positions(points: points, through: 300, smoothing: 90)
        #expect(zip(page, page.dropFirst()).allSatisfy { $0 <= $1 + 0.0001 })
    }

    @Test func speedChangesGradually() throws {
        let smooth = try positions(points: points, through: 300, smoothing: 90)
        let exact = try positions(points: points, through: 300, smoothing: 0)
        func biggestSpeedChange(_ page: [Double]) -> Double {
            let speeds = zip(page, page.dropFirst()).map { $1 - $0 }
            return zip(speeds, speeds.dropFirst()).map { abs($1 - $0) }.max() ?? 0
        }
        // Without smoothing the speed leaps from 1 to over 30 in one step at the image.
        #expect(biggestSpeedChange(exact) > 25)
        #expect(biggestSpeedChange(smooth) < 1)
    }
}
