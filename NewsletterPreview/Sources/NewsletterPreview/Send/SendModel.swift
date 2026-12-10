import Foundation
import Observation

/// The Send window's state: the Tautulli users, who's checked, and sending.
/// The sending itself is send_newsletter.py's job.
@MainActor
@Observable
final class SendModel {
    enum Phase: Equatable {
        case loading
        case ready
        case failed(String)
    }

    private(set) var phase = Phase.loading
    private(set) var recipients: [Recipient] = []
    var subject: String
    private(set) var isSending = false
    /// The outcome of the last send, or why it couldn't go.
    private(set) var result: String?
    private(set) var resultIsError = false
    /// Why the choices couldn't be saved, if they couldn't.
    private(set) var saveError: String?

    private let preview: PreviewModel

    init(preview: PreviewModel, subject: String) {
        self.preview = preview
        self.subject = subject
    }

    var receiving: [Recipient] { recipients.filter(\.willReceive) }

    /// Checked rows with nowhere valid to send it.
    var missingEmails: [Recipient] { recipients.filter { $0.include && !$0.hasValidEmail } }

    var canSend: Bool {
        phase == .ready && !isSending && !receiving.isEmpty && preview.placeholders.isEmpty
            && !subject.trimmingCharacters(in: .whitespaces).isEmpty
    }

    /// Why it can't go to everyone yet, if there are {{placeholders}} left.
    var placeholderMessage: String? { Self.placeholderMessage(for: preview.placeholders) }

    static func placeholderMessage(for placeholders: [String]) -> String? {
        guard !placeholders.isEmpty else { return nil }
        guard placeholders.count <= 3 else { return "\(placeholders.count) placeholders still to fill in before you can send." }
        return "Fill in \(placeholders.formatted(.list(type: .and))) before you can send."
    }

    // MARK: Loading

    /// Asks the script for the users, which asks Tautulli on Hyperdrive.
    func load() async {
        phase = .loading
        guard let script = preview.sendScriptURL else {
            phase = .failed("Can't find send_newsletter.py. It needs to be in the same folder as build_newsletter.py.")
            return
        }
        do {
            let output = try await ScriptRunner.run([script.path, "--users"])
            guard output.succeeded else {
                phase = .failed(output.failureMessage)
                return
            }
            recipients = try JSONDecoder().decode([Recipient].self, from: Data(output.output.utf8))
            phase = .ready
        } catch let error as DecodingError {
            phase = .failed("The user list from send_newsletter.py isn't in the expected format. (\(error))")
        } catch {
            phase = .failed(error.localizedDescription)
        }
    }

    // MARK: Choosing

    func setInclude(_ include: Bool, for id: Recipient.ID) {
        update(id) { $0.include = include }
    }

    func setOverride(_ override: String, for id: Recipient.ID) {
        update(id) { $0.override = override }
    }

    /// Checks or unchecks everyone who has an email.
    func setAll(_ include: Bool) {
        for index in recipients.indices where recipients[index].hasValidEmail || !include {
            recipients[index].include = include
        }
        save()
    }

    private func update(_ id: Recipient.ID, _ change: (inout Recipient) -> Void) {
        guard let index = recipients.firstIndex(where: { $0.id == id }) else { return }
        change(&recipients[index])
        save()
    }

    private func save() {
        do {
            try RecipientSettings.save(recipients)
            saveError = nil
        } catch {
            saveError = "Couldn't save your changes. \(error.localizedDescription)"
        }
    }

    // MARK: Sending

    /// Sends it to just you, with "Test:" in front of the subject.
    func sendTest() async {
        await run(["--test"]) { _ in "Sent a test to you." }
    }

    /// BCCs everyone checked. Returns whether it went.
    @discardableResult
    func sendToEveryone() async -> Bool {
        let people = receiving.map { ["name": $0.name, "email": $0.email] }
        let file = preview.temporaryFile(named: "recipients.json")
        do {
            try JSONSerialization.data(withJSONObject: people).write(to: file, options: .atomic)
        } catch {
            finish("Couldn't prepare the recipient list. \(error.localizedDescription)", isError: true)
            return false
        }
        // The addresses don't need to stay on disk once it's gone.
        defer { try? FileManager.default.removeItem(at: file) }
        let count = people.count
        return await run(["--recipients", file.path]) { _ in "Sent to \(count) \(count == 1 ? "person" : "people")." }
    }

    @discardableResult
    private func run(_ mode: [String], success: (ScriptRunner.Output) -> String) async -> Bool {
        guard let script = preview.sendScriptURL else {
            finish("Can't find send_newsletter.py. It needs to be in the same folder as build_newsletter.py.", isError: true)
            return false
        }
        isSending = true
        result = nil
        defer { isSending = false }
        do {
            // Export first, so what goes out matches the editor.
            let html = try await preview.exportHTML()
            let output = try await ScriptRunner.run(
                [script.path, html.path, "--subject", subject.trimmingCharacters(in: .whitespaces)] + mode)
            guard output.succeeded else {
                finish(output.failureMessage, isError: true)
                return false
            }
            // It went out; say so even if the copy for Sent couldn't be saved.
            let warning = output.errors.split(whereSeparator: \.isNewline)
                .first { $0.contains("couldn't save a copy") }
            finish(success(output) + (warning.map { " " + $0 } ?? ""), isError: warning != nil)
            return true
        } catch {
            finish(error.localizedDescription, isError: true)
            return false
        }
    }

    private func finish(_ message: String, isError: Bool) {
        result = message
        resultIsError = isError
    }
}
