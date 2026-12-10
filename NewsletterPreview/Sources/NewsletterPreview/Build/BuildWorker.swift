import Foundation

/// A long-running python3 that has loaded build_newsletter.py once and turns
/// newsletter source into HTML on request. Starting Python costs ~30 ms; a
/// build in an already-running one costs ~1 ms, which is what makes the
/// preview keep up with every keystroke.
///
/// One request at a time: the caller waits for each reply before sending the next.
actor BuildWorker {
    enum WorkerError: Error {
        case failed(String)
        /// Python exited (or was stopped); a new worker is needed.
        case exited(String)

        var message: String {
            switch self {
            case .failed(let message), .exited(let message): message
            }
        }
    }

    struct Output: Sendable {
        let html: String
        let warnings: [BuildWarning]
        /// The {{placeholders}} still in the copy, which keep it from being sent.
        var placeholders: [String] = []
    }

    private struct Request: Encodable {
        var src: String?
        /// The newsletter's folder, which the script makes shared paths (like the header images) relative to.
        var folder: String?
        var describe: Bool?
    }

    private struct Response: Decodable {
        let html: String?
        let warnings: [BuildWarning]?
        let placeholders: [String]?
        let syntax: NewsletterSyntax?
        let error: String?
    }

    /// Reads one JSON request per line and answers with one JSON line:
    /// {"src": ...} → {"html": ..., "warnings": [...], "placeholders": [...]} and
    /// {"describe": true} → {"syntax": ...}, or {"error": traceback}.
    /// Uses build_preview() and describe() when the script has them, and passes
    /// the folder only to a build_preview() that takes one, so older copies of
    /// the script still preview.
    private static let driver = """
        import importlib.util, inspect, json, sys, traceback
        # Replies go to the real stdout; anything the script prints goes to
        # stderr instead, so a stray print() can't break the protocol.
        replies = sys.stdout
        sys.stdout = sys.stderr
        try:
            spec = importlib.util.spec_from_file_location("build_newsletter", sys.argv[1])
            module = importlib.util.module_from_spec(spec)
            spec.loader.exec_module(module)
            load_error = None
        except Exception:
            load_error = traceback.format_exc()
        for line in sys.stdin:
            try:
                if load_error:
                    raise RuntimeError(load_error)
                request = json.loads(line)
                if request.get("describe"):
                    describe = getattr(module, "describe", None)
                    reply = {"syntax": describe() if describe else None}
                elif hasattr(module, "build_preview"):
                    takes_folder = "folder" in inspect.signature(module.build_preview).parameters
                    folder = {"folder": request["folder"]} if takes_folder and request.get("folder") else {}
                    html, warnings = module.build_preview(request["src"], **folder)
                    reply = {"html": html, "warnings": warnings}
                    if hasattr(module, "placeholders"):
                        reply["placeholders"] = module.placeholders(request["src"], **folder)
                else:
                    reply = {"html": module.build(request["src"])}
            except Exception:
                reply = {"error": load_error or traceback.format_exc()}
            replies.write(json.dumps(reply) + "\\n")
            replies.flush()
        """

    let scriptURL: URL
    private let timeout: Duration
    private let process = Process()
    private let input: FileHandle
    private let errorOutput: FileHandle
    private let errors = OutputTail(limit: 64 * 1024)
    private var lines: AsyncLineSequence<FileHandle.AsyncBytes>.AsyncIterator
    private var isWaiting = false
    private var timedOut = false

    /// `timeout` bounds each build, so a script stuck in a loop gets stopped
    /// instead of freezing the preview.
    init(scriptURL: URL, timeout: Duration = .seconds(10)) throws {
        self.scriptURL = scriptURL
        self.timeout = timeout
        let stdin = Pipe()
        let stdout = Pipe()
        let stderr = Pipe()
        process.executableURL = URL(filePath: "/usr/bin/env")
        process.arguments = ["python3", "-c", Self.driver, scriptURL.path]
        process.currentDirectoryURL = scriptURL.deletingLastPathComponent()

        // Apps launched from Finder don't inherit the shell's PATH.
        var environment = ProcessInfo.processInfo.environment
        environment["PATH"] = "/opt/homebrew/bin:/usr/local/bin:" + (environment["PATH"] ?? "/usr/bin:/bin")
        process.environment = environment

        process.standardInput = stdin
        process.standardOutput = stdout
        process.standardError = stderr

        // Drain stderr as it arrives. If nothing read it, a script that prints
        // a lot would fill the pipe and stall mid-build.
        let errors = errors
        stderr.fileHandleForReading.readabilityHandler = { handle in
            let chunk = handle.availableData
            if chunk.isEmpty {
                handle.readabilityHandler = nil
            } else {
                errors.append(chunk)
            }
        }
        try process.run()

        input = stdin.fileHandleForWriting
        errorOutput = stderr.fileHandleForReading
        lines = stdout.fileHandleForReading.bytes.lines.makeAsyncIterator()
    }

    func build(_ source: String, folder: URL? = nil) async throws(WorkerError) -> Output {
        let response = try await send(Request(src: source, folder: folder?.path))
        guard let html = response.html else {
            throw .failed(response.error?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "The newsletter couldn't be built.")
        }
        return Output(html: html, warnings: response.warnings ?? [], placeholders: response.placeholders ?? [])
    }

    /// The themes and blocks the script supports, or nil if it's an older copy without describe().
    func describe() async throws(WorkerError) -> NewsletterSyntax? {
        let response = try await send(Request(describe: true))
        if let error = response.error {
            throw .failed(error.trimmingCharacters(in: .whitespacesAndNewlines))
        }
        return response.syntax
    }

    func stop() {
        if process.isRunning { process.terminate() }
    }

    private func send(_ request: Request) async throws(WorkerError) -> Response {
        guard !isWaiting else { throw .failed("The last build hasn't finished yet.") }
        isWaiting = true
        defer { isWaiting = false }

        // Runs while this actor is suspended waiting for the reply below.
        let watchdog = Task {
            try await Task.sleep(for: timeout)
            stopForTimeout()
        }
        defer { watchdog.cancel() }

        do {
            var data = try JSONEncoder().encode(request)
            data.append(UInt8(ascii: "\n"))
            try input.write(contentsOf: data)

            var iterator = lines
            let line = try await iterator.next()
            lines = iterator

            guard let line else { throw WorkerError.exited(await exitMessage()) }
            do {
                return try JSONDecoder().decode(Response.self, from: Data(line.utf8))
            } catch {
                // Something other than the driver wrote to stdout; start over with a clean worker.
                stop()
                throw WorkerError.exited(await exitMessage())
            }
        } catch let error as WorkerError {
            throw error
        } catch {
            throw .exited(await exitMessage())
        }
    }

    private func stopForTimeout() {
        timedOut = true
        stop()
    }

    /// Why Python stopped: waits briefly for it to exit, then reads the rest of stderr.
    private func exitMessage() async -> String {
        for _ in 0..<50 where process.isRunning {
            try? await Task.sleep(for: .milliseconds(10))
        }
        if !process.isRunning {
            // It has exited, so this reaches end-of-file right away.
            errorOutput.readabilityHandler = nil
            errors.append((try? errorOutput.readToEnd()) ?? Data())
        }
        if timedOut {
            return "build_newsletter.py took longer than \(timeout.formatted(.units(allowed: [.seconds], width: .wide))) and was stopped. Check it for an infinite loop."
        }
        let message = errors.text.trimmingCharacters(in: .whitespacesAndNewlines)
        return message.isEmpty ? "The newsletter script quit unexpectedly." : message
    }
}
