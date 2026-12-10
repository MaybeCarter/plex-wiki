import Foundation

/// The image files a preview shows. WebKit keeps a picture in memory by its
/// address, so one that's replaced under the same name would go on showing the
/// old version. The preview's addresses carry each file's modification date
/// (`chart.png?v=1797…`), which makes a changed file a new address. Exported
/// newsletters don't: this is only for the preview's copy of the HTML.
struct PreviewImages: Equatable, Sendable {
    /// When each file was last changed, or nil if it isn't there.
    private var dates: [URL: Date?] = [:]

    /// Adds the dates to the `<img>` addresses in `html`, and returns the files it found.
    static func stamp(_ html: inout String, relativeTo baseDirectory: URL) -> PreviewImages {
        var images = PreviewImages()
        html = html.replacing(/(<img\b[^>]*?\bsrc=")([^"?#]+)"/) { match in
            let source = String(match.output.2)
            let address = source.replacing("&amp;", with: "&")
            guard let file = URL(string: address, relativeTo: baseDirectory)?.absoluteURL, file.isFileURL else {
                return String(match.output.0)
            }
            let date = modificationDate(of: file)
            images.dates[file] = .some(date)
            guard let date else { return String(match.output.0) }
            return "\(match.output.1)\(source)?v=\(Int(date.timeIntervalSince1970 * 1000))\""
        }
        return images
    }

    /// The same files as they are on disk now.
    var current: PreviewImages {
        var images = self
        for file in dates.keys {
            images.dates[file] = .some(Self.modificationDate(of: file))
        }
        return images
    }

    /// Asks the file system each time; a URL's own resource values can be cached.
    private static func modificationDate(of file: URL) -> Date? {
        let attributes = try? FileManager.default.attributesOfItem(atPath: file.path(percentEncoded: false))
        return attributes?[.modificationDate] as? Date
    }
}
