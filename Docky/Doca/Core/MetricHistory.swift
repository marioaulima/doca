//
//  MetricHistory.swift
//  Doca
//

import Foundation

/// The newest readings of one system metric, oldest first, for a sparkline.
nonisolated struct MetricHistory: Equatable, Sendable {
    let capacity: Int
    private(set) var values: [Double]

    init(capacity: Int, values: [Double] = []) {
        self.capacity = max(1, capacity)
        self.values = Array(values.suffix(max(1, capacity)))
    }

    var peak: Double { values.max() ?? 0 }
    var average: Double { values.isEmpty ? 0 : values.reduce(0, +) / Double(values.count) }

    mutating func append(_ value: Double) {
        guard value.isFinite else { return }
        values.append(max(0, value))
        if values.count > capacity { values.removeFirst(values.count - capacity) }
    }

    /// Values from 0 to 1 against a fixed top, such as 100%.
    func normalized(ceiling: Double) -> [Double] {
        guard ceiling > 0 else { return values.map { _ in 0 } }
        return values.map { min(1, $0 / ceiling) }
    }

    /// Values from 0 to 1 against their own peak. The floor keeps small noise
    /// from filling the chart.
    func normalized(floor: Double) -> [Double] {
        normalized(ceiling: max(floor, peak))
    }
}
