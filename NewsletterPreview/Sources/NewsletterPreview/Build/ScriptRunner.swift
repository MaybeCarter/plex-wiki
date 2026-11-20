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
            return lines.last(where: { !$0.isEmpty }) ?? "The script stopped with status \(status)."
        }
    }

    struct LaunchError: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }

    /// Runs python3 with the given arguments and collects what it prints.
    nonisolated static func run(_ arguments: [String]) async throws -> Output {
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
            throw LaunchError(message: "Couldn't start python3: \(error.localizedDescription)")
        }

        // Read both until Python closes them (when it exits), so a long
        // output can never fill a pipe and leave Python waiting.
        async let outputData = readAll(output.fileHandleForReading)
        async let errorData = readAll(errors.fileHandleForReading)
        let (outputBytes, errorBytes) = await (outputData, errorData)
        while process.isRunning {
            try? await Task.sleep(for: .milliseconds(10))
        }
        return Output(status: process.terminationStatus,
                      output: String(decoding: outputBytes, as: UTF8.self),
                      errors: String(decoding: errorBytes, as: UTF8.self))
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
