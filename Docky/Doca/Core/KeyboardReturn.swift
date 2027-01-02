//
//  KeyboardReturn.swift
//  Doca
//

/// Who gets the keyboard when a window of Doca that had it goes away.
nonisolated enum KeyboardReturn {
    /// The app that had it before, or the first of `others` when that one was
    /// hidden or quit in the meantime. `others` is slow to find out, so it is
    /// only asked when it matters.
    static func app<App>(
        previous: App,
        others: () -> [App],
        canTakeKeyboard: (App) -> Bool
    ) -> App? {
        canTakeKeyboard(previous) ? previous : others().first(where: canTakeKeyboard)
    }
}
