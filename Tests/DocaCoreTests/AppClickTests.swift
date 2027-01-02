import Testing
@testable import DocaCore

@Suite struct AppClickTests {
    private func action(
        isStarting: Bool = false,
        isFrontmost: Bool = false,
        visible: Int = 0,
        minimized: Int = 0,
        elsewhere: Bool = false
    ) -> AppClick {
        AppClick.action(
            isStarting: isStarting,
            isFrontmost: isFrontmost,
            windows: .init(visible: visible, minimized: minimized),
            hasWindowOnAnotherSpace: { elsewhere }
        )
    }

    @Test func aRunningAppWithoutWindowsIsNotLaunchedAgain() {
        #expect(action() == .reopen)
        #expect(action(isFrontmost: true) == .reopen)
    }

    @Test func anAppThatIsStillStartingKeepsIgnoringClicks() {
        #expect(action(isStarting: true) == .launch)
    }

    @Test func windowsOnAnotherSpaceAreGoneToInsteadOfReopened() {
        #expect(action(elsewhere: true) == .activate)
    }

    @Test func windowsOnAnotherSpaceComeBeforeAMinimizedOne() {
        #expect(action(minimized: 1, elsewhere: true) == .activate)
        #expect(action(minimized: 1) == .restoreMinimized)
    }

    /// Activating it again wouldn't go anywhere, so the click would do nothing.
    @Test func theAppInFrontRestoresItsMinimizedWindow() {
        #expect(action(isFrontmost: true, minimized: 1, elsewhere: true) == .restoreMinimized)
    }

    @Test func aVisibleWindowBringsTheAppForward() {
        #expect(action(visible: 1, minimized: 1) == .activate)
        #expect(action(isFrontmost: true, visible: 1, minimized: 1) == .frontmostBehavior)
    }

    /// The click then goes to the window that was found, since activating the
    /// app in front doesn't go anywhere.
    @Test func otherSpacesAreSearchedForTheAppInFront() {
        var searched = false
        let action = AppClick.action(isStarting: false, isFrontmost: true, windows: .init(visible: 0, minimized: 0)) {
            searched = true
            return true
        }
        #expect(action == .activate)
        #expect(searched)
    }

    @Test func otherSpacesAreNotSearchedWithAWindowInSight() {
        _ = AppClick.action(isStarting: false, isFrontmost: false, windows: .init(visible: 1, minimized: 0)) {
            Issue.record("searched other Spaces")
            return false
        }
    }

    @Test func withoutAccessibilityTheAppIsOnlyActivated() {
        let action = AppClick.action(isStarting: false, isFrontmost: true, windows: nil) {
            Issue.record("searched other Spaces")
            return true
        }
        #expect(action == .activate)
    }
}
