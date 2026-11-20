import Foundation

/// One Tautulli user in the Send window: whether they get the newsletter,
/// and where.
struct Recipient: Identifiable, Equatable, Sendable {
    /// Tautulli's user ID, which the settings are kept by.
    let id: Int
    /// Their Tautulli name.
    let name: String
    let username: String
    /// The email on their Plex account, which can be one they don't read.
    let plexEmail: String
    /// An email they asked to get the newsletter at instead. Empty uses `plexEmail`.
    var override: String
    var include: Bool

    var email: String {
        let typed = override.trimmingCharacters(in: .whitespaces)
        return typed.isEmpty ? plexEmail : typed
    }

    var isOverridden: Bool {
        !override.trimmingCharacters(in: .whitespaces).isEmpty
    }

    var hasValidEmail: Bool {
        email.wholeMatch(of: /[^@\s]+@[^@\s]+\.[^@\s]+/) != nil
    }

    /// Checked and with somewhere to send it.
    var willReceive: Bool {
        include && hasValidEmail
    }
}

extension Recipient: Decodable {
    /// The shape `send_newsletter.py --users` prints.
    private enum CodingKeys: String, CodingKey {
        case id, name, username, plexEmail = "plex_email", override, include
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(Int.self, forKey: .id)
        name = try container.decode(String.self, forKey: .name)
        username = try container.decodeIfPresent(String.self, forKey: .username) ?? ""
        plexEmail = try container.decodeIfPresent(String.self, forKey: .plexEmail) ?? ""
        override = try container.decodeIfPresent(String.self, forKey: .override) ?? ""
        include = try container.decodeIfPresent(Bool.self, forKey: .include) ?? false
    }
}

/// Who's checked and any replacement emails, kept between newsletters in a
/// file send_newsletter.py reads too. It lives outside the repo, which is
/// public, since these are people's addresses.
enum RecipientSettings {
    static let fileURL = URL.applicationSupportDirectory
        .appending(path: "NewsletterPreview/recipients.json")

    /// The file's contents with these people's choices written in. Anyone else
    /// already in it (say, someone who's inactive in Tautulli right now) keeps theirs.
    static func data(for recipients: [Recipient], merging existing: Data?) throws -> Data {
        var users: [String: Any] = [:]
        if let existing, let json = try? JSONSerialization.jsonObject(with: existing) as? [String: Any],
           let saved = json["users"] as? [String: Any] {
            users = saved
        }
        for recipient in recipients {
            var entry: [String: Any] = ["include": recipient.include]
            let override = recipient.override.trimmingCharacters(in: .whitespaces)
            if !override.isEmpty {
                entry["email"] = override
            }
            users[String(recipient.id)] = entry
        }
        return try JSONSerialization.data(withJSONObject: ["users": users], options: [.prettyPrinted, .sortedKeys])
    }

    static func save(_ recipients: [Recipient], to url: URL = fileURL) throws {
        let data = try data(for: recipients, merging: try? Data(contentsOf: url))
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: url, options: .atomic)
    }
}
