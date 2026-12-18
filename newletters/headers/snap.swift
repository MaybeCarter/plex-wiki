// Full-page WebKit screenshot, the same engine as Apple Mail.
//   snap <page.html> <out.png> <width> [height] [dark] [clear] [scale=N]
// height: fixed capture height (default: the page's full height)
// dark:   sets data-theme="dark" on <html> before capturing
// clear:  transparent background, so the PNG keeps its alpha
// scale:  pixels per point, whatever the display's scale (scale=1 makes a <width>-pixel PNG). Without it the
//         capture follows the display: a Mac with no monitor is at 1x, but 2x during Screen Sharing from a Retina Mac.
import Cocoa
import WebKit
let args = CommandLine.arguments
let width = CGFloat(Double(args[3]) ?? 800)
let fixedHeight = args.count > 4 ? Double(args[4]) : nil  // a word like "dark" here isn't a number, so: full height
let dark = args.contains("dark"), clear = args.contains("clear")
let scale = args.first { $0.hasPrefix("scale=") }.flatMap { Double($0.dropFirst(6)) }.map { CGFloat($0) }
let app = NSApplication.shared
class D: NSObject, WKNavigationDelegate {
  func webView(_ w: WKWebView, didFinish n: WKNavigation!) {
    if dark { w.evaluateJavaScript("document.documentElement.dataset.theme='dark'", completionHandler: nil) }
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
      w.evaluateJavaScript("document.documentElement.scrollHeight") { h, _ in
        let hh = CGFloat(fixedHeight ?? (h as? NSNumber)?.doubleValue ?? 3000)
        w.frame = NSRect(x: 0, y: 0, width: width, height: hh)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
          let cfg = WKSnapshotConfiguration(); cfg.rect = NSRect(x: 0, y: 0, width: width, height: hh)
          if let s = scale {  // snapshotWidth is in points; WebKit multiplies it by the display's scale
            cfg.snapshotWidth = NSNumber(value: Double(width * s / (w.window?.backingScaleFactor ?? 1)))
          }
          w.takeSnapshot(with: cfg) { img, err in
            guard let img = img, let cg = img.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
              print("fail \(String(describing: err))"); exit(1)
            }
            let png = NSBitmapImageRep(cgImage: cg).representation(using: .png, properties: [:])!
            try! png.write(to: URL(fileURLWithPath: args[2])); print("ok \(cg.width)x\(cg.height)")
            exit(0)
          }
        }
      }
    }
  }
}
let wv = WKWebView(frame: NSRect(x: 0, y: 0, width: width, height: 1000))
if clear { wv.setValue(false, forKey: "drawsBackground") }
let d = D(); wv.navigationDelegate = d
let url = URL(fileURLWithPath: args[1])
wv.loadFileURL(url, allowingReadAccessTo: url.deletingLastPathComponent())
let win = NSWindow(contentRect: wv.frame, styleMask: [.borderless], backing: .buffered, defer: false)
if clear { win.isOpaque = false; win.backgroundColor = .clear }
win.contentView = wv
app.run()
