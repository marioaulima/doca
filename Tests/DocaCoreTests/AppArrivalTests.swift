@testable import DocaCore
import Testing

@Suite struct AppArrivalTests {
    private func action(hasDockIcon: Bool = true, isLaunched: Bool = true, isKnown: Bool = false) -> AppArrival {
        AppArrival.action(hasDockIcon: hasDockIcon, isLaunched: isLaunched, isKnown: isKnown)
    }

    /// A menu bar app that got its icon before anyone observed it used to stay
    /// out of the dock.
    @Test func anIconNobodyReportedIsShown() {
        #expect(action() == .show)
    }

    /// Otherwise every ordinary launch would be handled twice, and the app asked
    /// for its windows before it can answer.
    @Test func anAppThatIsStillStartingIsLookedAtAgainLater() {
        #expect(action(isLaunched: false) == .waitForLaunch)
        #expect(action(isLaunched: true) == .show)
    }

    @Test func anAnnouncedAppIsNotHandledAgain() {
        #expect(action(isKnown: true) == .ignore)
        #expect(action(isLaunched: false, isKnown: true) == .ignore)
    }

    @Test func aProcessWithoutAnIconIsLeftAlone() {
        #expect(action(hasDockIcon: false) == .ignore)
        #expect(action(hasDockIcon: false, isLaunched: false) == .ignore)
    }
}
