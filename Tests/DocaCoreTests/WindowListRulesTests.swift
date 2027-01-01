import Foundation
import Testing
@testable import DocaCore

@Suite struct WindowListRulesTests {
    private struct Window: Identifiable, Equatable {
        let id: Int
        let app: String
        var title = ""
    }

    private let mail = Window(id: 1, app: "mail")
    private let notes = Window(id: 2, app: "notes")
    private let draft = Window(id: 3, app: "mail")

    @Test func readUpdatesInPlaceAndAppendsNewWindows() {
        let renamed = Window(id: 1, app: "mail", title: "Inbox")
        let added = Window(id: 4, app: "mail")
        let merged = WindowListRules.merge([mail, notes, draft], read: [added, draft, renamed]) { $0.app == "mail" }
        #expect(merged == [renamed, notes, draft, added])
    }

    @Test func windowsMissingFromTheReadAreGone() {
        let merged = WindowListRules.merge([mail, notes, draft], read: [draft]) { $0.app == "mail" }
        #expect(merged == [notes, draft])
    }

    @Test func appWithNoWindowsLosesItsOwnOnly() {
        #expect(WindowListRules.merge([mail, notes], read: []) { $0.app == "mail" } == [notes])
    }

    @Test func sameWindowReadTwiceIsKeptOnce() {
        #expect(WindowListRules.merge([], read: [mail, mail]) { _ in true } == [mail])
    }

    @Test func detailsNeverAddOrRemoveWindows() {
        let renamed = Window(id: 1, app: "mail", title: "Inbox")
        let closed = Window(id: 9, app: "mail", title: "Closed")
        #expect(WindowListRules.patch([mail, notes], with: [renamed, closed]) == [renamed, notes])
    }

    // MARK: - Focus order

    @Test func focusedWindowGoesFirst() {
        var order = FocusOrder<Int>()
        let moment = order.nextMoment()
        #expect(order.focus(3, at: moment, in: [1, 2, 3]) == [3, 1, 2])
    }

    @Test func lateAnswerDoesNotOvertakeANewerFocus() {
        var order = FocusOrder<Int>()
        let first = order.nextMoment()
        let second = order.nextMoment()
        let ids = order.focus(2, at: second, in: [1, 2, 3])
        #expect(ids == [2, 1, 3])
        #expect(order.focus(3, at: first, in: ids) == [2, 3, 1])
    }

    @Test func lateAnswerDoesNotMoveAWindowFocusedSince() {
        var order = FocusOrder<Int>()
        let old = order.nextMoment()
        var ids = order.focus(1, at: order.nextMoment(), in: [1, 2, 3])
        ids = order.focus(2, at: order.nextMoment(), in: ids)
        #expect(order.focus(2, at: old, in: ids) == [2, 1, 3])
    }

    @Test func focusOnAnUnknownWindowChangesNothing() {
        var order = FocusOrder<Int>()
        #expect(order.focus(9, at: order.nextMoment(), in: [1, 2]) == [1, 2])
    }

    // MARK: - Minimized order

    @Test func lastMinimizedWinsWhateverTheListOrder() {
        var order = MinimizeOrder<Int>()
        order.update(minimized: [1])
        order.update(minimized: [1, 2])
        #expect(order.mostRecent(among: [1, 2]) == 2)
        #expect(order.mostRecent(among: [2, 1]) == 2)
    }

    @Test func restoredAndMinimizedAgainCountsAsNew() {
        var order = MinimizeOrder<Int>()
        order.update(minimized: [1])
        order.update(minimized: [1, 2])
        order.update(minimized: [2])
        order.update(minimized: [1, 2])
        #expect(order.mostRecent(among: [1, 2]) == 1)
    }

    /// At launch nobody saw the windows being minimized. The list has the most
    /// recently used first, so that one is the best guess.
    @Test func windowsFoundMinimizedTogetherFollowTheList() {
        var order = MinimizeOrder<Int>()
        order.update(minimized: [5, 6, 7])
        #expect(order.mostRecent(among: [7, 6, 5]) == 5)
    }

    @Test func mostRecentOnlyLooksAtTheAppsOwnWindows() {
        var order = MinimizeOrder<Int>()
        order.update(minimized: [1])
        order.update(minimized: [2, 1])
        #expect(order.mostRecent(among: [1]) == 1)
        #expect(order.mostRecent(among: []) == nil)
    }
}
