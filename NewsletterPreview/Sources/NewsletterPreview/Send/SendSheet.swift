import SwiftUI

/// Sends the newsletter: every Tautulli user with a checkbox, and an email
/// field for anyone who wants it somewhere other than their Plex email.
struct SendSheet: View {
    @State private var send: SendModel
    @State private var isConfirming = false
    @Environment(\.dismiss) private var dismiss
    private let preview: PreviewModel

    init(preview: PreviewModel, subject: String) {
        self.preview = preview
        _send = State(initialValue: SendModel(preview: preview, subject: subject))
    }

    var body: some View {
        VStack(spacing: 0) {
            Form {
                TextField("Subject", text: $send.subject)
            }
            .formStyle(.grouped)
            .scrollDisabled(true)
            .frame(height: 76)

            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)

            Divider()
            footer
                .padding(16)
        }
        .frame(minWidth: 760, idealWidth: 820, minHeight: 560, idealHeight: 680)
        .task { await send.load() }
        .confirmationDialog(confirmationTitle, isPresented: $isConfirming) {
            Button("Send") {
                Task {
                    if await send.sendToEveryone() {
                        preview.showStatus(send.result ?? "Sent.")
                        dismiss()
                    }
                }
            }
        } message: {
            Text("Everyone is BCC'd, so nobody sees anyone else's address.")
        }
    }

    @ViewBuilder
    private var content: some View {
        switch send.phase {
        case .loading:
            ProgressView("Getting your users from Tautulli…")
        case .failed(let message):
            ContentUnavailableView {
                Label("Couldn't Load Your Users", systemImage: "person.crop.circle.badge.exclamationmark")
            } description: {
                Text(message)
            } actions: {
                Button("Try Again") { Task { await send.load() } }
            }
        case .ready:
            table
        }
    }

    private var table: some View {
        Table(send.recipients) {
            TableColumn("") { recipient in
                Toggle("Send to \(recipient.name)", isOn: includeBinding(for: recipient))
                    .labelsHidden()
                    .disabled(!recipient.hasValidEmail && !recipient.include)
            }
            .width(24)

            TableColumn("Name") { recipient in
                VStack(alignment: .leading, spacing: 1) {
                    Text(recipient.name)
                    if recipient.username != recipient.name {
                        Text(recipient.username)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .opacity(recipient.include ? 1 : 0.5)
            }
            .width(min: 140, ideal: 200)

            TableColumn("Email") { recipient in
                EmailField(recipient: recipient, override: overrideBinding(for: recipient))
            }
        }
    }

    private var footer: some View {
        HStack(spacing: 12) {
            if send.phase == .ready {
                Text("\(send.receiving.count) of \(send.recipients.count) selected")
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                Button("Select All") { send.setAll(true) }
                Button("Select None") { send.setAll(false) }
            }
            Spacer()
            if send.isSending {
                ProgressView()
                    .controlSize(.small)
            }
            if let message = statusMessage {
                Text(message.text)
                    .foregroundStyle(message.isError ? AnyShapeStyle(.red) : AnyShapeStyle(.secondary))
                    .lineLimit(2)
                    .textSelection(.enabled)
            }
            Button("Cancel", role: .cancel) { dismiss() }
                .keyboardShortcut(.cancelAction)
            Button("Send Test to Me") { Task { await send.sendTest() } }
                .disabled(send.isSending || send.subject.trimmingCharacters(in: .whitespaces).isEmpty)
                .help("Sends just to you, with \u{201C}Test:\u{201D} in front of the subject")
            Button(sendTitle) { isConfirming = true }
                .keyboardShortcut(.defaultAction)
                .disabled(!send.canSend)
        }
    }

    private var sendTitle: String {
        let count = send.receiving.count
        return "Send to \(count) \(count == 1 ? "Person" : "People")…"
    }

    private var confirmationTitle: String {
        let count = send.receiving.count
        return "Send \u{201C}\(send.subject)\u{201D} to \(count) \(count == 1 ? "person" : "people")?"
    }

    /// The last send's outcome, or else a heads-up about checked rows with no email.
    private var statusMessage: (text: String, isError: Bool)? {
        if let result = send.result {
            return (result, send.resultIsError)
        }
        if let saveError = send.saveError {
            return (saveError, true)
        }
        let missing = send.missingEmails
        if !missing.isEmpty {
            let names = missing.map(\.name).formatted(.list(type: .and))
            return ("No valid email for \(names), so they'll be skipped.", true)
        }
        return nil
    }

    private func includeBinding(for recipient: Recipient) -> Binding<Bool> {
        Binding {
            send.recipients.first { $0.id == recipient.id }?.willReceive ?? false
        } set: {
            send.setInclude($0, for: recipient.id)
        }
    }

    private func overrideBinding(for recipient: Recipient) -> Binding<String> {
        Binding {
            send.recipients.first { $0.id == recipient.id }?.override ?? ""
        } set: {
            send.setOverride($0, for: recipient.id)
        }
    }
}

/// Shows the Plex email as the field's placeholder; typing replaces it for
/// newsletters, and clearing the field goes back to it.
private struct EmailField: View {
    let recipient: Recipient
    @Binding var override: String

    var body: some View {
        HStack(spacing: 6) {
            TextField("Email", text: $override,
                      prompt: Text(recipient.plexEmail.isEmpty ? "No email in Plex" : recipient.plexEmail))
                .labelsHidden()
                .textFieldStyle(.plain)
                .textContentType(.emailAddress)
                .foregroundStyle(recipient.isOverridden && !recipient.hasValidEmail ? .red : .primary)
            if recipient.isOverridden {
                Button("Use Plex Email", systemImage: "arrow.uturn.backward.circle.fill") { override = "" }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.borderless)
                    .foregroundStyle(.secondary)
                    .help(recipient.plexEmail.isEmpty
                          ? "Clear this email"
                          : "Go back to their Plex email, \(recipient.plexEmail)")
            }
        }
        .help(recipient.isOverridden
              ? "Replaces their Plex email\(recipient.plexEmail.isEmpty ? "" : ", \(recipient.plexEmail)")"
              : "Type an email here to send their newsletters there instead")
    }
}
