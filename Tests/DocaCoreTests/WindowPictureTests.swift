import Foundation
import Testing
@testable import DocaCore

@Suite struct WindowPictureTests {
    private let now = Date(timeIntervalSinceReferenceDate: 1_000_000)
    private let size = CGSize(width: 800, height: 600)

    private func picture(age: TimeInterval) -> WindowPicture {
        WindowPicture(takenAt: now - age, title: "Inbox", size: size)
    }

    @Test func freshPictureIsKept() {
        #expect(!picture(age: 0.2).isOutdated(title: "Inbox", size: size, now: now))
    }

    @Test func oldPictureIsTakenAgain() {
        #expect(picture(age: 2).isOutdated(title: "Inbox", size: size, now: now))
    }

    @Test func resizeAlwaysNeedsANewPicture() {
        let other = CGSize(width: 400, height: 600)
        #expect(picture(age: 0.1).isOutdated(title: "Inbox", size: other, now: now))
    }

    /// Some apps animate their title many times a second.
    @Test func titleChangesAreLimited() {
        #expect(!picture(age: 0.1).isOutdated(title: "Sent", size: size, now: now))
        #expect(picture(age: 0.6).isOutdated(title: "Sent", size: size, now: now))
    }
}
