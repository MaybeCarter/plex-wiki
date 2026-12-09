import AppKit
import JavaScriptCore
import SwiftUI
import Testing
import WebKit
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

    @Test func insertionPointKeepsItsHeightInTheWindow() {
        #expect(ScrollLink.caretPoint(caretY: 600, visibleTop: 0, visibleHeight: 800) == .init(y: 600, anchor: 0.75))
        #expect(ScrollLink.caretPoint(caretY: 1100, visibleTop: 1000, visibleHeight: 800) == .init(y: 1100, anchor: 0.125))
    }

    @Test func bouncingPastTheEndsCountsAsTheEnds() {
        func point(_ top: Double) -> ScrollLink.Point {
            ScrollLink.scrollPoint(visibleTop: top, visibleHeight: 800, textHeight: 5000)
        }
        #expect(point(-40) == .init(y: 0, anchor: 0))
        #expect(point(4240) == .init(y: 5000, anchor: 1))
        #expect(point(2000) == .init(y: 2400, anchor: 0.5))
    }

    @MainActor @Test func onlyRealChangesReachThePreview() {
        let link = ScrollLink()
        var received: [ScrollLink.Position] = []
        link.onChange = { received.append($0) }
        let position = ScrollLink.Position(scroll: .init(y: 400, anchor: 0.5), height: 3000, lineTops: [16, 32, 48], smoothing: 240)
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

/// Runs the preview's catching-up after it lined up with the insertion point.
struct PreviewFollowTests {
    /// The page's position after each step of the editor's scrolling, which
    /// belongs at `scroll` on the page, starting with the page at `page`.
    private func follow(page: Double, scroll: [Double], end: Double = 5000) throws -> [Double] {
        let context = try #require(JSContext())
        context.evaluateScript(NewsletterWebView.mappingScript)
        let step = try #require(context.objectForKeyedSubscript("followScroll"))
        var pages = [page]
        for (from, to) in zip(scroll, scroll.dropFirst()) {
            pages.append(step.call(withArguments: [pages.last!, from, to, end]).toDouble())
        }
        return pages
    }

    /// Wherever the editor was scrolled to when the insertion point was placed,
    /// and wherever that put the page, scrolling to either end gets there.
    @Test(arguments: [0.0, 30, 700, 2500, 4300, 4970, 5000], [0.0, 40, 900, 2500, 4100, 4960, 5000])
    func bothEndsAreAlwaysReached(scroll: Double, page: Double) throws {
        for step in [1.0, 7, 60, 400] {
            let down = try follow(page: page, scroll: Array(stride(from: scroll, to: 5000, by: step)) + [5000])
            let up = try follow(page: page, scroll: Array(stride(from: scroll, to: 0, by: -step)) + [0])
            // At the end already, there's nothing to scroll; scrolling past the edge covers that.
            if scroll < 5000 { #expect(abs(down.last! - 5000) < 0.001) }
            if scroll > 0 { #expect(abs(up.last!) < 0.001) }
            // Never backward.
            #expect(zip(down, down.dropFirst()).allSatisfy { $1 >= $0 - 0.001 })
            #expect(zip(up, up.dropFirst()).allSatisfy { $1 <= $0 + 0.001 })
        }
    }

    @Test func catchesUpAndThenStaysInStep() throws {
        let scroll = Array(stride(from: 2000.0, through: 4000, by: 10))
        for page in [1600.0, 2400] {
            let pages = try follow(page: page, scroll: scroll)
            // At half or twice the speed, a 400-point gap closes within 800.
            #expect(zip(scroll, pages).filter { $0.0 >= 2810 }.allSatisfy { $0 == $1 })
            #expect(zip(pages, pages.dropFirst()).allSatisfy { $1 - $0 >= 5 && $1 - $0 <= 20 })
        }
    }
}

/// Runs the preview's scrolling in a real web view: a page of ten sections,
/// 400 points each, for ten lines of editor text, 100 points each.
@MainActor
struct PreviewScrollTests {
    private final class Loader: NSObject, WKNavigationDelegate {
        var onFinish: (() -> Void)?
        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { onFinish?() }
    }

    private let webView: WKWebView
    private let loader = Loader()
    private let textHeight = 1000.0
    private let pageEnd = 4000.0 - 500

    init() async {
        let configuration = WKWebViewConfiguration()
        configuration.userContentController.addUserScript(
            WKUserScript(source: NewsletterWebView.syncScript, injectionTime: .atDocumentEnd, forMainFrameOnly: true))
        webView = WKWebView(frame: NSRect(x: 0, y: 0, width: 600, height: 500), configuration: configuration)
        webView.navigationDelegate = loader
        let sections = (1...10).map { "<div data-line='\($0)' style='height:400px'>\($0)</div>" }.joined()
        await withCheckedContinuation { continuation in
            loader.onFinish = { continuation.resume() }
            webView.loadHTMLString("<!doctype html><body style='margin:0'>\(sections)</body>", baseURL: nil)
        }
    }

    /// Where the page ends up for an editor `visibleHeight` tall, scrolled to `top`.
    private func sync(top: Double, visibleHeight: Double = 500, caretY: Double? = nil, caretTurns: Int = 0,
                      pastEdge: Double = 0) async throws -> Double {
        let position = ScrollLink.Position(
            scroll: ScrollLink.scrollPoint(visibleTop: top, visibleHeight: visibleHeight, textHeight: textHeight),
            caret: caretY.map { ScrollLink.caretPoint(caretY: $0, visibleTop: top, visibleHeight: visibleHeight) },
            followsCaret: caretY != nil, caretTurns: caretTurns, pastEdge: pastEdge, height: textHeight,
            lineTops: (0..<10).map { Double($0) * 100 }, smoothing: visibleHeight * ScrollLink.smoothingShare)
        let result = try await webView.callAsyncJavaScript("window.syncScroll(position); return window.syncState.page",
                                                           arguments: NewsletterWebView.Coordinator.arguments(for: position),
                                                           contentWorld: .page)
        return try #require(result as? Double)
    }

    @Test func scrollingReachesBothEndsAfterPlacingTheInsertionPoint() async throws {
        #expect(try await sync(top: 0) == 0)
        // Placed partway down the first screen, then scrolled down and back up.
        #expect(try await sync(top: 0, caretY: 400, caretTurns: 1) > 1000)
        #expect(try await sync(top: 250, caretTurns: 1) > 1000)
        #expect(try await sync(top: 500, caretTurns: 1) == pageEnd)
        #expect(try await sync(top: 0, caretTurns: 1) == 0)
    }

    @Test func scrollingPastTheEdgeReachesTheEnd() async throws {
        // The editor is at its top already, so it can't scroll the preview there.
        let placed = try await sync(top: 0, caretY: 400, caretTurns: 1)
        let partway = try await sync(top: 0, caretTurns: 1, pastEdge: -100)
        #expect(abs(placed - partway - 400) < 1)
        #expect(try await sync(top: 0, caretTurns: 1, pastEdge: -1000) == 0)
        // The same at the bottom.
        #expect(try await sync(top: 500, caretY: 550, caretTurns: 2, pastEdge: -1000) < pageEnd - 500)
        #expect(try await sync(top: 500, caretTurns: 2, pastEdge: 0) == pageEnd)
    }

    @Test func textThatFitsCanStillScrollThePreview() async throws {
        #expect(try await sync(top: 0, visibleHeight: 1200) == 0)
        #expect(try await sync(top: 0, visibleHeight: 1200, pastEdge: 1000) == pageEnd)
        #expect(try await sync(top: 0, visibleHeight: 1200, pastEdge: 0) == 0)
    }

    @Test func inStepTheSameScrollPositionIsAlwaysTheSamePlace() async throws {
        let before = try await sync(top: 250)
        _ = try await sync(top: 250, caretY: 700, caretTurns: 1)
        _ = try await sync(top: 500, caretTurns: 1)
        #expect(try await sync(top: 250, caretTurns: 1) == before)
    }
}
