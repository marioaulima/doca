@testable import DocaCore
import Testing

@Suite struct KeyboardReturnTests {
    private func app(previous: String, others: [String] = [], unable: Set<String> = []) -> String? {
        KeyboardReturn.app(previous: previous, others: { others }, canTakeKeyboard: { !unable.contains($0) })
    }

    @Test func theAppThatHadItGetsItBack() {
        #expect(app(previous: "Notes", others: ["Mail"]) == "Notes")
    }

    /// "Hide App" in the switcher on the app in front used to leave the
    /// keyboard with Doca, which had no window left.
    @Test func aHiddenAppPassesItToTheNextOne() {
        #expect(app(previous: "Notes", others: ["Mail", "Safari"], unable: ["Notes"]) == "Mail")
    }

    /// The windows of the hidden app can still be listed for a moment.
    @Test func otherHiddenAppsAreSkippedToo() {
        #expect(app(previous: "Notes", others: ["Notes", "Mail", "Safari"], unable: ["Notes", "Mail"]) == "Safari")
    }

    @Test func nobodyGetsItWithoutAnotherApp() {
        #expect(app(previous: "Notes", unable: ["Notes"]) == nil)
    }

    @Test func otherAppsAreNotLookedUpWithoutNeed() {
        _ = KeyboardReturn.app(previous: "Notes", others: {
            Issue.record("looked up the other apps")
            return []
        }, canTakeKeyboard: { _ in true })
    }
}
