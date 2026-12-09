import AppKit
import SwiftUI
import WebKit

/// Shows the compiled preview. The first render loads the file; after that,
/// each rebuild swaps in the new <body> in place, so typing doesn't flash the
/// page or lose the scroll position. It scrolls along with the editor, using
/// the data-line markers the script adds to preview builds to find where each
/// source line ended up on the page.
struct NewsletterWebView: NSViewRepresentable {
    let fileURL: URL
    let html: String
    let baseDirectory: URL
    let revision: Int
    /// Where the editor is scrolled to.
    let scrollLink: ScrollLink
    let zoom: Double
    /// nil follows the app's appearance; the email has its own dark design.
    let appearance: NSAppearance?

    /// The preview's position for a point in the editor's text. `points` pair
    /// editor heights with page heights (where the same source line starts in
    /// each), rising left to right; between them it's a straight line, so each
    /// section scrolls at an even speed. That alone would change speed with a
    /// jolt at each section's edge, since an image is one line in the editor
    /// but tall on the page. So it averages that line over `smoothing` editor
    /// points either side, which turns each change of speed into a gradual one.
    /// A straight-line correction then puts the two ends back exactly, so the
    /// tops and ends of the editor and the page still line up. Kept as plain
    /// JavaScript so the tests can run it.
    static let mappingScript = """
        function smoothMap(points, x, smoothing) {
            const n = points.length;
            if (n === 0) return 0;
            const first = points[0][0], last = points[n - 1][0];
            // The straight-line curve, flat past either end.
            function at(x) {
                if (x <= first) return points[0][1];
                if (x >= last) return points[n - 1][1];
                let i = 0;
                while (points[i + 1][0] < x) i++;
                const [x0, y0] = points[i], [x1, y1] = points[i + 1];
                return y0 + (x - x0) / (x1 - x0) * (y1 - y0);
            }
            // The area under it from `first` to x, a section at a time.
            const areas = [0];
            for (let i = 1; i < n; i++) {
                const [x0, y0] = points[i - 1], [x1, y1] = points[i];
                areas.push(areas[i - 1] + (x1 - x0) * (y0 + y1) / 2);
            }
            function area(x) {
                if (x <= first) return (x - first) * points[0][1];
                if (x >= last) return areas[n - 1] + (x - last) * points[n - 1][1];
                let i = 0;
                while (points[i + 1][0] < x) i++;
                return areas[i] + (x - points[i][0]) * (points[i][1] + at(x)) / 2;
            }
            if (smoothing < 0.5 || last <= first) return at(x);
            x = Math.min(Math.max(x, first), last);
            const average = x => (area(x + smoothing) - area(x - smoothing)) / (2 * smoothing);
            // Averaging pulls the two ends inward; a straight-line correction
            // puts them back exactly without adding any jolts.
            const startError = average(first) - points[0][1];
            const endError = average(last) - points[n - 1][1];
            return average(x) - (startError + (endError - startError) * (x - first) / (last - first));
        }

        // Where the page goes when the editor's scroll position, which belongs at
        // `from` on the page, moves to `to`. Usually the page is already in step
        // and goes to `to`. After lining up with the insertion point it isn't, so
        // it moves the same way at half or twice the speed until it's back in
        // step: no jump, and never backward. It changes speed by more than that
        // when it has to, so that the page and the editor reach their ends (0 and
        // `end`) together wherever they started.
        function followScroll(page, from, to, end) {
            const moved = to - from;
            if (moved === 0) return page;
            const limit = moved > 0 ? end : 0;
            const ratio = (limit - page) / (limit - from);
            const speed = ratio < 1 ? Math.min(0.5, ratio) : Math.max(2, ratio);
            const next = page + moved * speed;
            return (page - from) * (next - to) <= 0 ? to : next;
        }
        """

    /// Scrolls the page to match the editor. Each data-line marker pairs a
    /// source line's start in the editor with its start on the page; the top
    /// of the first line pairs with the top of the page (the front matter is the
    /// header) and the end with the end. Installed on every page load. The page
    /// positions are measured once and kept until something moves them (a
    /// rebuild, a resize, an image or font arriving), since scrolling asks for
    /// them on every frame.
    static let syncScript = mappingScript + """
        window.syncPins = null;
        // Where the last sync left the page, and the editor position it was for.
        window.syncState = null;
        function measurePins() {
            const pins = [];
            for (const element of document.querySelectorAll("[data-line]")) {
                const line = Number(element.dataset.line);
                // Skip anything out of source order, like a [footer] block written mid-draft.
                if (pins.length && line <= pins[pins.length - 1].line) continue;
                pins.push({ line, top: element.getBoundingClientRect().top + window.scrollY });
            }
            return { pins, end: document.documentElement.scrollHeight };
        }
        // The preview can also be scrolled by hand; carry on from there.
        function adoptHandScroll() {
            const state = window.syncState;
            if (state && Math.abs(window.scrollY - state.page) > 1) state.page = window.scrollY;
        }
        window.syncScroll = function (position) {
            const { scroll, caret, followsCaret, caretTurns, pastEdge, height, lineTops, smoothing } = position;
            if (window.syncPins) adoptHandScroll();
            window.syncPins ??= measurePins();
            // The first line, not the editor's top margin, pairs with the top of the page.
            const points = [[lineTops.length ? lineTops[0] : 0, 0]];
            function add(x, top) {
                const [lastX, lastTop] = points[points.length - 1];
                if (x > lastX && top > lastTop) points.push([x, top]);
            }
            for (const pin of window.syncPins.pins) {
                if (pin.line - 1 < lineTops.length) add(lineTops[pin.line - 1], pin.top);
            }
            add(height, window.syncPins.end);
            const end = Math.max(0, window.syncPins.end - window.innerHeight);
            const clamp = y => Math.min(Math.max(0, y), end);
            const pageFor = point => clamp(smoothMap(points, point.y, smoothing) - point.anchor * window.innerHeight);

            const state = window.syncState;
            const scrolled = pageFor(scroll);
            let page = scrolled;
            if (caret && (followsCaret || (state && caretTurns !== state.position.caretTurns))) {
                page = pageFor(caret);
            } else if (state) {
                // Where the last scroll position belongs now, in case the page or the text has changed since.
                const from = pageFor(state.position.scroll);
                const inStep = Math.abs(state.page - state.scrolled) < 0.5;
                page = followScroll(inStep ? from : clamp(state.page), from, scrolled, end);
            }
            if (state && !followsCaret) {
                // As fast as the page moves, on average, when the editor does scroll.
                const speed = height > 0 ? Math.max(1, window.syncPins.end / height) : 1;
                page = clamp(page + (pastEdge - state.position.pastEdge) * speed);
            }
            window.syncState = { position, page, scrolled };
            window.scrollTo(0, page);
        };
        function remeasure() {
            window.syncPins = null;
            if (window.syncState) window.syncScroll(window.syncState.position);
        }
        window.addEventListener("resize", remeasure);
        window.addEventListener("load", remeasure);
        document.fonts.ready.then(remeasure);
        """

    private static let swapBody = """
        const doc = new DOMParser().parseFromString(html, "text/html");
        // The head's <style> blocks change with the theme. Update just their text,
        // which restyles in place; swapping the whole head can flash.
        const styles = document.head.querySelectorAll("style");
        const newStyles = doc.head.querySelectorAll("style");
        if (styles.length !== newStyles.length) {
            document.head.replaceWith(doc.head);
        } else {
            newStyles.forEach((style, index) => {
                if (styles[index].textContent !== style.textContent) styles[index].textContent = style.textContent;
            });
        }
        adoptHandScroll();
        document.body.replaceWith(doc.body);
        window.syncPins = null;
        window.syncScroll(position);
        // Images can briefly have no height while they decode; line up again once they have one.
        await Promise.all(Array.from(document.images, image => image.decode().catch(() => {})));
        remeasure();
        """

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeNSView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.userContentController.addUserScript(
            WKUserScript(source: Self.syncScript, injectionTime: .atDocumentEnd, forMainFrameOnly: true))
        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.navigationDelegate = context.coordinator
        webView.allowsMagnification = true
        context.coordinator.follow(scrollLink, in: webView)
        return webView
    }

    func updateNSView(_ webView: WKWebView, context: Context) {
        let coordinator = context.coordinator
        if webView.pageZoom != zoom {
            webView.pageZoom = zoom
        }
        if webView.appearance != appearance {
            webView.appearance = appearance
        }

        guard coordinator.revision != revision else { return }
        coordinator.revision = revision

        // The <base> tag lives in <head>, so a new folder needs a full load.
        guard coordinator.isLoaded, coordinator.baseDirectory == baseDirectory else {
            coordinator.baseDirectory = baseDirectory
            coordinator.load(fileURL, in: webView)
            return
        }

        let fileURL = fileURL
        var arguments = Coordinator.arguments(for: scrollLink.position)
        arguments["html"] = html
        webView.callAsyncJavaScript(Self.swapBody, arguments: arguments, in: nil, in: .page) { result in
            if case .failure = result {
                coordinator.load(fileURL, in: webView)
            }
        }
    }

    @MainActor
    final class Coordinator: NSObject, WKNavigationDelegate {
        var revision = -1
        var baseDirectory: URL?
        var isLoaded = false
        private var scrollLink: ScrollLink?
        /// One scroll update at a time; while one runs, only the latest waits.
        private var isSyncing = false
        private var needsSync = false

        func follow(_ scrollLink: ScrollLink, in webView: WKWebView) {
            self.scrollLink = scrollLink
            scrollLink.onChange = { [weak self, weak webView] _ in
                if let self, let webView { self.sync(webView) }
            }
        }

        static func arguments(for position: ScrollLink.Position) -> [String: Any] {
            func point(_ point: ScrollLink.Point) -> [String: Any] { ["y": point.y, "anchor": point.anchor] }
            return ["position": [
                "scroll": point(position.scroll), "caret": position.caret.map(point) ?? NSNull(),
                "followsCaret": position.followsCaret, "caretTurns": position.caretTurns, "pastEdge": position.pastEdge,
                "height": position.height, "lineTops": position.lineTops, "smoothing": position.smoothing,
            ] as [String: Any]]
        }

        private func sync(_ webView: WKWebView) {
            guard isLoaded, let scrollLink else { return }
            guard !isSyncing else {
                needsSync = true
                return
            }
            isSyncing = true
            webView.callAsyncJavaScript("window.syncScroll(position)",
                                        arguments: Self.arguments(for: scrollLink.position), in: nil, in: .page) { _ in
                self.isSyncing = false
                if self.needsSync {
                    self.needsSync = false
                    self.sync(webView)
                }
            }
        }

        func load(_ fileURL: URL, in webView: WKWebView) {
            isLoaded = false
            // The whole disk, since image paths like ../images/x.png can point outside the newsletter's folder.
            webView.loadFileURL(fileURL, allowingReadAccessTo: URL(filePath: "/"))
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            isLoaded = true
            sync(webView)
        }

        // Clicked links open in the default browser instead of inside the preview.
        func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction) async -> WKNavigationActionPolicy {
            if navigationAction.navigationType == .linkActivated, let url = navigationAction.request.url {
                NSWorkspace.shared.open(url)
                return .cancel
            }
            return .allow
        }
    }
}
