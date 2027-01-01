//
//  PendingLaunches.swift
//  Doca
//

/// The apps that were asked to open and have not answered yet.
///
/// Every launch has its own number, so the time limit or a late answer of one
/// launch cannot end the next one of the same app.
nonisolated struct PendingLaunches: Sendable {
    private var numbers: [String: Int] = [:]
    private var lastNumber = 0

    var apps: Set<String> { Set(numbers.keys) }

    /// - Returns: The number to end the launch with. Nil if the app is already
    ///   on its way.
    mutating func begin(_ app: String) -> Int? {
        guard numbers[app] == nil else { return nil }
        lastNumber += 1
        numbers[app] = lastNumber
        return lastNumber
    }

    mutating func end(_ number: Int, of app: String) {
        if numbers[app] == number { numbers[app] = nil }
    }
}
