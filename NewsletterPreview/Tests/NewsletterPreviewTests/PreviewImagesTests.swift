import AppKit
import Testing
import WebKit
@testable import NewsletterPreview

@MainActor
struct PreviewImagesTests {
    private let folder: URL

    init() throws {
        folder = URL.temporaryDirectory.appending(path: "PreviewImagesTests-\(UUID().uuidString)/issue", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    /// Writes a square picture `size` pixels wide, last changed at `seconds`.
    private func write(_ name: String, size: Int = 10, changed seconds: Double) throws {
        let bitmap = try #require(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size, bitsPerSample: 8,
                                                   samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                                   colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        let file = folder.appending(path: name)
        try #require(bitmap.representation(using: .png, properties: [:])).write(to: file)
        try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: seconds)], ofItemAtPath: file.path(percentEncoded: false))
    }

    @Test func addressesCarryTheDate() throws {
        try write("a b.png", changed: 1000)
        try write("../up&down.png", changed: 2000)
        var html = """
            <img src="a b.png" alt="x"> <img alt="y" src="../up&amp;down.png"> <img src="missing.png">
            <img src="https://example.com/c.png"> <img src="data:image/png;base64,AAAA"> <a href="a b.png">
            """
        _ = PreviewImages.stamp(&html, relativeTo: folder)
        #expect(html == """
            <img src="a b.png?v=1000000" alt="x"> <img alt="y" src="../up&amp;down.png?v=2000000"> <img src="missing.png">
            <img src="https://example.com/c.png"> <img src="data:image/png;base64,AAAA"> <a href="a b.png">
            """)
    }

    @Test func noticesReplacedAddedAndRemovedFiles() throws {
        try write("a.png", changed: 1000)
        var html = #"<img src="a.png"><img src="b.png">"#
        let images = PreviewImages.stamp(&html, relativeTo: folder)
        #expect(images.current == images)
        try write("a.png", changed: 2000)
        let replaced = images.current
        #expect(replaced != images)
        try write("b.png", changed: 1000)
        let added = images.current
        #expect(added != replaced)
        try FileManager.default.removeItem(at: folder.appending(path: "a.png"))
        #expect(images.current != added)
    }

    /// In a real web view, which is what holds on to old pictures.
    @Test func replacedPictureShows() async throws {
        let webView = WKWebView(frame: NSRect(x: 0, y: 0, width: 300, height: 300))
        func width(of html: String) async throws -> Int? {
            try await webView.callAsyncJavaScript("""
                document.body.innerHTML = html;
                await document.images[0].decode();
                return document.images[0].naturalWidth;
                """, arguments: ["html": html], contentWorld: .page) as? Int
        }
        func stamped() -> String {
            var html = #"<img src="a.png">"#
            _ = PreviewImages.stamp(&html, relativeTo: folder)
            return html
        }
        try write("a.png", size: 10, changed: 1000)
        let page = folder.appending(path: "page.html")
        try "<!doctype html><body></body>".write(to: page, atomically: true, encoding: .utf8)
        webView.loadFileURL(page, allowingReadAccessTo: URL(filePath: "/"))
        while webView.isLoading { try await Task.sleep(for: .milliseconds(20)) }

        #expect(try await width(of: stamped()) == 10)
        try write("a.png", size: 20, changed: 2000)
        #expect(try await width(of: stamped()) == 20)
    }
}
