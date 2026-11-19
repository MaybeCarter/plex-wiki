// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "NewsletterPreview",
    platforms: [.macOS(.v26)],
    targets: [
        .executableTarget(name: "NewsletterPreview"),
        .testTarget(name: "NewsletterPreviewTests", dependencies: ["NewsletterPreview"]),
    ]
)
