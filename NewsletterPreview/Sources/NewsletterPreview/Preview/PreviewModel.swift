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
    /// What the script supports, for the theme picker and Insert Block menu.
    private(set) var syntax = NewsletterSyntax.fallback
    /// A short-lived confirmation, like "Exported June.html".
    private(set) var status = ""

    private var text = ""
    private var sourceURL: URL?
    private var isBuilding = false
    private var needsRebuild = false
    private var needsSyntax = true
    private var scriptModificationDate: Date?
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

    /// Stops Python and removes this window's temporary files. Call when the window closes.
    func close() {
        stopWorker()
        statusTask?.cancel()
        try? FileManager.default.removeItem(at: workDirectory)
    }

    func rebuild() {
        guard let scriptURL else {
            errorMessage = "Couldn't find build_newsletter.py. Save this newsletter in the script's folder, or in a folder inside it."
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
                errorMessage = "Couldn't start python3: \(error.localizedDescription)"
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

    private func apply(_ result: Result<BuildWorker.Output, BuildWorker.WorkerError>, from worker: BuildWorker,
                       baseDirectory: URL, outputURL: URL) {
        // On failure, keep showing the last good render underneath the error.
        switch result {
        case .success(let output):
            errorMessage = nil
            warnings = output.warnings
            html = output.html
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
        guard let sourceURL, let scriptURL else {
            errorMessage = "Save the newsletter before exporting."
            return
        }
        let inputURL = workDirectory.appending(path: "export.txt")
        let outputURL = sourceURL.deletingPathExtension().appendingPathExtension("html")
        Task {
            do {
                try Self.write(text, to: inputURL)
            } catch {
                errorMessage = error.localizedDescription
                return
            }
            if let error = await Self.runPython([scriptURL.path, inputURL.path, outputURL.path]) {
                errorMessage = error
            } else {
                showStatus("Exported \(outputURL.lastPathComponent)")
            }
        }
    }

    private func showStatus(_ message: String) {
        status = message
        statusTask?.cancel()
        statusTask = Task {
            try? await Task.sleep(for: .seconds(4))
            guard !Task.isCancelled else { return }
            status = ""
        }
    }

    private nonisolated static func compile(text: String, worker: BuildWorker, baseDirectory: URL,
                                            output: URL) async -> Result<BuildWorker.Output, BuildWorker.WorkerError> {
        do {
            let built = try await worker.build(text, folder: baseDirectory)
            var html = built.html
            // The preview lives in a temp folder, so point relative image paths
            // back at the newsletter's own folder.
            if let head = html.range(of: "<head>") {
                html.insert(contentsOf: "\n  <base href=\"\(baseDirectory.absoluteString)\">", at: head.upperBound)
            }
            // The web view's first load reads this file; later updates use the string.
            try? write(html, to: output)
            return .success(BuildWorker.Output(html: html, warnings: built.warnings))
        } catch {
            return .failure(error)
        }
    }

    private nonisolated static func write(_ text: String, to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try text.write(to: url, atomically: true, encoding: .utf8)
    }

    /// Runs python3 with the given arguments; returns stderr on failure, nil on success.
    private nonisolated static func runPython(_ arguments: [String]) async -> String? {
        let process = Process()
        process.executableURL = URL(filePath: "/usr/bin/env")
        process.arguments = ["python3"] + arguments

        // Apps launched from Finder don't inherit the shell's PATH.
        var environment = ProcessInfo.processInfo.environment
        environment["PATH"] = "/opt/homebrew/bin:/usr/local/bin:" + (environment["PATH"] ?? "/usr/bin:/bin")
        process.environment = environment

        let stderr = Pipe()
        process.standardOutput = FileHandle.nullDevice
        process.standardError = stderr

        do {
            try process.run()
        } catch {
            return error.localizedDescription
        }

        // Read stderr until Python closes it (when it exits), so a long
        // traceback can never fill the pipe and leave Python waiting.
        var output = Data()
        do {
            for try await byte in stderr.fileHandleForReading.bytes {
                output.append(byte)
            }
        } catch {
            // Fall through with whatever arrived.
        }
        while process.isRunning {
            try? await Task.sleep(for: .milliseconds(10))
        }

        guard process.terminationStatus != 0 else { return nil }
        let errors = String(decoding: output, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        return errors.isEmpty ? "build_newsletter.py exited with status \(process.terminationStatus)" : errors
    }
}
