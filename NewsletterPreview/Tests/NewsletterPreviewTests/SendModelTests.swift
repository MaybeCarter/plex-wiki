import Testing
@testable import NewsletterPreview

@MainActor
struct SendModelTests {
    @Test func saysWhatIsLeftToFillIn() {
        #expect(SendModel.placeholderMessage(for: []) == nil)
        #expect(SendModel.placeholderMessage(for: ["{{52}}"]) == "Fill in {{52}} before you can send.")
        #expect(SendModel.placeholderMessage(for: Array(repeating: "{{1}}", count: 57))
            == "57 placeholders still to fill in before you can send.")
    }
}
