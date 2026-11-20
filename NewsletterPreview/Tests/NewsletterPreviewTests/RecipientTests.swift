import Foundation
import Testing
@testable import NewsletterPreview

struct RecipientTests {
    private func recipient(plex: String = "plex@example.com", override: String = "", include: Bool = true) -> Recipient {
        Recipient(id: 7, name: "Pat Doe", username: "patd", plexEmail: plex, override: override, include: include)
    }

    @Test func decodesWhatTheScriptPrints() throws {
        let json = """
            [{"id": 12, "name": "Pat Doe", "username": "patd", "plex_email": "spam@example.com",
              "override": "pat@example.com", "email": "pat@example.com", "include": true}]
            """
        let people = try JSONDecoder().decode([Recipient].self, from: Data(json.utf8))
        #expect(people == [Recipient(id: 12, name: "Pat Doe", username: "patd", plexEmail: "spam@example.com",
                                     override: "pat@example.com", include: true)])
    }

    @Test func usesThePlexEmailUntilOneIsTyped() {
        #expect(recipient().email == "plex@example.com")
        #expect(!recipient().isOverridden)
        #expect(recipient(override: "  new@example.com ").email == "new@example.com")
        #expect(recipient(override: "   ").email == "plex@example.com")
    }

    @Test func onlyCheckedPeopleWithAValidEmailReceiveIt() {
        #expect(recipient().willReceive)
        #expect(!recipient(include: false).willReceive)
        #expect(!recipient(plex: "").willReceive)
        #expect(!recipient(override: "not an email").willReceive)
        #expect(recipient(plex: "", override: "pat@example.com").willReceive)
    }

    @Test func settingsKeepOverridesAndChoicesByID() throws {
        let data = try RecipientSettings.data(
            for: [recipient(override: "new@example.com"),
                  Recipient(id: 8, name: "Sam", username: "sam", plexEmail: "sam@example.com", override: "", include: false)],
            merging: nil)
        let users = try #require(JSONSerialization.jsonObject(with: data) as? [String: [String: [String: Any]]])["users"]
        #expect(users?["7"]?["email"] as? String == "new@example.com")
        #expect(users?["7"]?["include"] as? Bool == true)
        #expect(users?["8"]?["email"] == nil)
        #expect(users?["8"]?["include"] as? Bool == false)
    }

    @Test func settingsKeepPeopleNotInTheList() throws {
        let existing = Data(#"{"users": {"99": {"email": "away@example.com", "include": false}}}"#.utf8)
        let data = try RecipientSettings.data(for: [recipient()], merging: existing)
        let users = try #require(JSONSerialization.jsonObject(with: data) as? [String: [String: [String: Any]]])["users"]
        #expect(users?["99"]?["email"] as? String == "away@example.com")
        #expect(users?["7"] != nil)
    }

    @Test func scriptReadsTheSettingsTheAppWrites() throws {
        // send_newsletter.py reads the same file; check the shape it expects.
        let data = try RecipientSettings.data(for: [recipient(override: "new@example.com", include: false)], merging: nil)
        let script = """
            import json, sys
            users = json.load(sys.stdin).get('users', {})
            saved = users.get('7', {})
            print((saved.get('email') or '').strip(), saved.get('include', True))
            """
        let process = Process()
        process.executableURL = URL(filePath: "/usr/bin/env")
        process.arguments = ["python3", "-c", script]
        let input = Pipe(), output = Pipe()
        process.standardInput = input
        process.standardOutput = output
        try process.run()
        input.fileHandleForWriting.write(data)
        try input.fileHandleForWriting.close()
        process.waitUntilExit()
        let printed = String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        #expect(printed.trimmingCharacters(in: .whitespacesAndNewlines) == "new@example.com False")
    }
}
