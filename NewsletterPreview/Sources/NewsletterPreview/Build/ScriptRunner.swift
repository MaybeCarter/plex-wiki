import Foundation

/// Runs a Python script to the end, for one-off jobs like exporting and
/// sending. (Previews go through BuildWorker, which keeps Python running.)
enum ScriptRunner {
    struct Output: Sendable {
        var status: Int32
        var output: String
        var errors: String

        var succeeded: Bool { status == 0 }

        /// What went wrong, for showing to a person: the script's last line of
        /// errors (where sys.exit messages and exception summaries land).
        var failureMessage: String {
            let lines = errors.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }
            return lines.last(where: { !$0.isEmpty }) ?? "The script quit with exit code \(status)."
        }
    }

    /// How far along a script is, from a line it prints on stderr like
    /// "progress 0.420 Reading the play history…".
    struct Progress: Sendable, Equatable {
        var fraction: Double
        var message: String

        init(fraction: Double, message: String) {
            self.fraction = fraction
            self.message = message
        }

        init?(line: some StringProtocol) {
            let parts = line.split(separator: " ", maxSplits: 2)
            guard parts.count >= 2, parts[0] == "progress", let fraction = Double(parts[1]) else { return nil }
            self.init(fraction: min(max(fraction, 0), 1), message: parts.count > 2 ? String(parts[2]) : "")
        }
    }

    struct LaunchError: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }

    /// Runs python3 with the given arguments and collects what it prints.
    /// Progress lines on stderr go to `progress` instead of into the errors.
    /// With `stopsWhenCancelled`, cancelling the task ends the script; leave it
    /// off for anything that mustn't stop halfway, like sending.
    nonisolated static func run(_ arguments: [String], stopsWhenCancelled: Bool = false,
                                progress: (@Sendable (Progress) -> Void)? = nil) async throws -> Output {
        let process = Process()
        process.executableURL = URL(filePath: "/usr/bin/env")
        process.arguments = ["python3"] + arguments

        // Apps launched from Finder don't inherit the shell's PATH.
        var environment = ProcessInfo.processInfo.environment
        environment["PATH"] = "/opt/homebrew/bin:/usr/local/bin:" + (environment["PATH"] ?? "/usr/bin:/bin")
        process.environment = environment

        let output = Pipe()
        let errors = Pipe()
        process.standardOutput = output
        process.standardError = errors
        // Anything that asks for input gets end-of-file instead of waiting forever.
        process.standardInput = FileHandle.nullDevice

        do {
            try process.run()
        } catch {
            throw LaunchError(message: "Couldn't start Python. \(error.localizedDescription)")
        }

        // Read both until Python closes them (when it exits), so a long
        // output can never fill a pipe and leave Python waiting.
        let running = RunningProcess(process)
        return await withTaskCancellationHandler {
            async let outputData = readAll(output.fileHandleForReading)
            async let errorText = readErrors(errors.fileHandleForReading, progress: progress)
            let (outputBytes, errorString) = await (outputData, errorText)
            while process.isRunning {
                try? await Task.sleep(for: .milliseconds(10))
            }
            return Output(status: process.terminationStatus,
                          output: String(decoding: outputBytes, as: UTF8.self),
                          errors: errorString)
        } onCancel: {
            if stopsWhenCancelled {
                running.stop()
            }
        }
    }

    /// The process, for stopping it from the cancellation handler, which may run on any thread.
    private final class RunningProcess: @unchecked Sendable {
        private let process: Process

        init(_ process: Process) {
            self.process = process
        }

        func stop() {
            if process.isRunning {
                process.terminate()
            }
        }
    }

    /// Reads stderr a line at a time, passing progress lines on as they come.
    private nonisolated static func readErrors(_ handle: FileHandle,
                                               progress: (@Sendable (Progress) -> Void)?) async -> String {
        guard let progress else {
            return String(decoding: await readAll(handle), as: UTF8.self)
        }
        // FileHandle.bytes holds pipe data back until a buffer fills, which
        // would freeze the progress bar, so take each chunk as it arrives.
        let chunks = AsyncStream<Data> { continuation in
            handle.readabilityHandler = { handle in
                let data = handle.availableData
                if data.isEmpty {
                    handle.readabilityHandler = nil
                    continuation.finish()
                } else {
                    continuation.yield(data)
                }
            }
        }
        var lines: [String] = []
        var pending = Data()
        func take(_ line: Data) {
            let text = String(decoding: line, as: UTF8.self)
            if let update = Progress(line: text) {
                progress(update)
            } else {
                lines.append(text)
            }
        }
        for await chunk in chunks {
            pending.append(chunk)
            while let newline = pending.firstIndex(of: UInt8(ascii: "\n")) {
                take(pending[..<newline])
                pending = Data(pending[pending.index(after: newline)...])
            }
        }
        if !pending.isEmpty {
            take(pending)
        }
        return lines.joined(separator: "\n")
    }

    private nonisolated static func readAll(_ handle: FileHandle) async -> Data {
        var data = Data()
        do {
            for try await chunk in handle.bytes {
                data.append(chunk)
            }
        } catch {
            // Keep whatever arrived.
        }
        return data
    }
}
