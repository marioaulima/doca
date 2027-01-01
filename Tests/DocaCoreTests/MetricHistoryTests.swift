import Testing
@testable import DocaCore

@Suite struct MetricHistoryTests {
    @Test func keepsTheNewestValues() {
        var history = MetricHistory(capacity: 3)
        for value in 1...5 { history.append(Double(value)) }
        #expect(history.values == [3, 4, 5])
        #expect(history.peak == 5)
        #expect(history.average == 4)
    }

    @Test func anEmptyHistoryIsFlat() {
        let history = MetricHistory(capacity: 3)
        #expect(history.peak == 0)
        #expect(history.average == 0)
        #expect(history.normalized(ceiling: 100).isEmpty)
    }

    @Test func scalesToAFixedCeiling() {
        let history = MetricHistory(capacity: 4, values: [0, 50, 100, 150])
        #expect(history.normalized(ceiling: 100) == [0, 0.5, 1, 1])
    }

    @Test func scalesToItsPeakButNotBelowTheFloor() {
        let busy = MetricHistory(capacity: 4, values: [0, 200, 400])
        #expect(busy.normalized(floor: 100) == [0, 0.5, 1])
        // Background chatter must not look like a full-speed download.
        let quiet = MetricHistory(capacity: 4, values: [0, 10])
        #expect(quiet.normalized(floor: 100) == [0, 0.1])
    }

    @Test func ignoresValuesThatAreNotNumbers() {
        var history = MetricHistory(capacity: 3)
        history.append(.nan)
        history.append(-4)
        #expect(history.values == [0])
    }
}
