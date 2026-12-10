import Foundation
import Observation

/// Compiles the editor's current text with build_newsletter.py (found next to
/// the newsletter or in the folder above it), through a BuildWorker that keeps the script loaded. The
/// Python script stays the single source of truth for the format.
@MainActor
@Observable
final class PreviewModel {
    private(set) var previewURL: URL?
    private(set) var html = ""
    /// The folder relative image paths resolve against.
    private(set) var baseDirectory: URL?
    /// Bumped after every successful build so the web view knows to update.
    private(set) var revision = 0
    private(set) var errorMessage: String?
    /// From the last successful build.
    private(set) var warnings: [BuildWarning] = []
    /// The {{placeholders}} still in the copy, from the last successful build.
    private(set) var placeholders: [String] = []
    /// What the script supports, for the theme picker and the block menus.
    private(set) var syntax = NewsletterSyntax.fallback
    /// A short-lived confirmation, like "Exported June.html".
    private(set) var status = ""
    /// Whether the Send window is open.
    var isShowingSend = false
    /// Whether the Most Watched window is open.
    var isShowingTopThree = false

    private var text = ""
    private var sourceURL: URL?
    private var isBuilding = false
    private var needsRebuild = false
    private var needsSyntax = true
    private var scriptModificationDate: Date?
    /// The image files in the last successful build.
    private var images = PreviewImages()
    private var worker: BuildWorker?
    private var statusTask: Task<Void, Never>?

    /// One folder per window, so two open newsletters don't overwrite each other.
    private let workDirectory = URL.temporaryDirectory
        .appending(path: "NewsletterPreview/\(UUID().uuidString)", directoryHint: .isDirectory)

    /// build_newsletter.py next to the newsletter or in the folder above it (where
    /// each newsletter has a folder of its own), or else the last one used, so
    /// new untitled newsletters preview before they're saved.
    private var scriptURL: URL? {
        if let sourceURL {
            let folder = sourceURL.deletingLastPathComponent()
            for candidate in [folder, folder.deletingLastPathComponent()] {
                let url = candidate.appending(path: "build_newsletter.py")
                if FileManager.default.fileExists(atPath: url.path) { return url }
            }
        }
        if let url = UserDefaults.standard.url(forKey: "lastScriptURL"),
           FileManager.default.fileExists(atPath: url.path) {
            return url
        }
        return nil
    }

    /// send_newsletter.py, beside build_newsletter.py.
    var sendScriptURL: URL? {
        guard let url = scriptURL?.deletingLastPathComponent().appending(path: "send_newsletter.py"),
              FileManager.default.fileExists(atPath: url.path) else { return nil }
        return url
    }

    /// make_top_three.py, beside build_newsletter.py.
    var topThreeScriptURL: URL? {
        guard let url = scriptURL?.deletingLastPathComponent().appending(path: "make_top_three.py"),
              FileManager.default.fileExists(atPath: url.path) else { return nil }
        return url
    }

    func update(text: String, sourceURL: URL?) {
        self.text = text
        self.sourceURL = sourceURL
        rebuild()
    }

    /// Rebuilds when build_newsletter.py itself is edited (e.g. the STYLES dict).
    func checkScriptForChanges() {
        guard let scriptURL else { return }
        let date = try? scriptURL.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
        if let date, let scriptModificationDate, date != scriptModificationDate {
            // The running worker has the old script loaded.
            stopWorker()
            rebuild()
        }
        scriptModificationDate = date
    }

    /// Rebuilds when an image in the newsletter is replaced, added or removed.
    func checkImagesForChanges() {
        let current = images.current
        guard current != images else { return }
        // Noted now, so a build that fails isn't tried again until the next change.
        images = current
        rebuild()
    }

    /// Stops Python and removes this window's temporary files. Call when the window closes.
    func close() {
        stopWorker()
        statusTask?.cancel()
        try? FileManager.default.removeItem(at: workDirectory)
    }

    func rebuild() {
        guard let scriptURL else {
            errorMessage = "Can't find build_newsletter.py. Save the newsletter in the folder with the script, or in a folder inside it."
            return
        }
        guard !isBuilding else {
            needsRebuild = true
            return
        }
        UserDefaults.standard.set(scriptURL, forKey: "lastScriptURL")

        if worker?.scriptURL != scriptURL {
            stopWorker()
            do {
                worker = try BuildWorker(scriptURL: scriptURL)
                needsSyntax = true
            } catch {
                errorMessage = "Couldn't start Python. \(error.localizedDescription)"
                return
            }
        }
        guard let worker else { return }
        isBuilding = true

        let baseDirectory = (sourceURL ?? scriptURL).deletingLastPathComponent()
        let outputURL = workDirectory.appending(path: "preview.html")
        Task {
            // Each worker is asked once what the script supports, before its first build.
            if needsSyntax {
                needsSyntax = false
                syntax = (try? await worker.describe()) ?? .fallback
            }
            let result = await Self.compile(text: text, worker: worker, baseDirectory: baseDirectory, output: outputURL)
            isBuilding = false
            apply(result, from: worker, baseDirectory: baseDirectory, outputURL: outputURL)

            if needsRebuild {
                needsRebuild = false
                rebuild()
            }
        }
    }

    private func apply(_ result: Result<Compiled, BuildWorker.WorkerError>, from worker: BuildWorker,
                       baseDirectory: URL, outputURL: URL) {
        // On failure, keep showing the last good render underneath the error.
        switch result {
        case .success(let output):
            errorMessage = nil
            warnings = output.warnings
            placeholders = output.placeholders
            html = output.html
            images = output.images
            self.baseDirectory = baseDirectory
            previewURL = outputURL
            revision += 1
        case .failure(.exited(let message)):
            // Start a fresh worker on the next edit (e.g. once a syntax error in the script is fixed).
            errorMessage = message
            if self.worker === worker {
                self.worker = nil
            }
        case .failure(.failed(let message)):
            errorMessage = message
        }
    }

    private func stopWorker() {
        if let worker {
            Task { await worker.stop() }
        }
        worker = nil
    }

    /// Writes the real .html next to the newsletter from the editor's current
    /// text, exactly as running the script by hand would.
    func export() {
        Task {
            do {
                let outputURL = try await exportHTML()
                showStatus("Exported \(outputURL.lastPathComponent)")
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }

    /// Exports, and returns where the .html went. Sending uses this, so what
    /// goes out always matches the editor, saved or not.
    func exportHTML() async throws -> URL {
        guard let sourceURL, let scriptURL else {
            throw ScriptRunner.LaunchError(message: "Save the newsletter first.")
        }
        let inputURL = workDirectory.appending(path: "export.txt")
        let outputURL = sourceURL.deletingPathExtension().appendingPathExtension("html")
        try Self.write(text, to: inputURL)
        let result = try await ScriptRunner.run([scriptURL.path, inputURL.path, outputURL.path])
        guard result.succeeded else {
            let errors = result.errors.trimmingCharacters(in: .whitespacesAndNewlines)
            throw ScriptRunner.LaunchError(message: errors.isEmpty ? result.failureMessage : errors)
        }
        return outputURL
    }

    /// A file for one-off script input, in this window's temporary folder.
    func temporaryFile(named name: String) -> URL {
        workDirectory.appending(path: name)
    }

    func showStatus(_ message: String) {
        status = message
        statusTask?.cancel()
        statusTask = Task {
            try? await Task.sleep(for: .seconds(4))
            guard !Task.isCancelled else { return }
            status = ""
        }
    }

    private struct Compiled {
        let html: String
        let warnings: [BuildWarning]
        let placeholders: [String]
        let images: PreviewImages
    }

    private nonisolated static func compile(text: String, worker: BuildWorker, baseDirectory: URL,
                                            output: URL) async -> Result<Compiled, BuildWorker.WorkerError> {
        do {
            let built = try await worker.build(text, folder: baseDirectory)
            var html = built.html
            let images = PreviewImages.stamp(&html, relativeTo: baseDirectory)
            // The preview lives in a temp folder, so point relative image paths
            // back at the newsletter's own folder.
            if let head = html.range(of: "<head>") {
                html.insert(contentsOf: "\n  <base href=\"\(baseDirectory.absoluteString)\">", at: head.upperBound)
            }
            // The web view's first load reads this file; later updates use the string.
            try? write(html, to: output)
            return .success(Compiled(html: html, warnings: built.warnings, placeholders: built.placeholders,
                                     images: images))
        } catch {
            return .failure(error)
        }
    }

    private nonisolated static func write(_ text: String, to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try text.write(to: url, atomically: true, encoding: .utf8)
    }
}
