//
//  SystemMetricsService.swift
//  Doca
//

import Combine
import Foundation
import Observation

/// Current readings and their recent history.
struct SystemMetrics {
    /// Two minutes, at one reading every two seconds.
    static let historyLength = 60
    static let sampleInterval: TimeInterval = 2

    var snapshot: SystemStatusSnapshot?
    var cpu = MetricHistory(capacity: historyLength)
    var memory = MetricHistory(capacity: historyLength)
    var download = MetricHistory(capacity: historyLength)
    var upload = MetricHistory(capacity: historyLength)

    mutating func record(_ snapshot: SystemStatusSnapshot) {
        self.snapshot = snapshot
        // The very first reading has nothing to compare with and says 0%.
        if !cpu.values.isEmpty || snapshot.cpuUsagePercent > 0 {
            cpu.append(snapshot.cpuUsagePercent)
        }
        memory.append(snapshot.memoryUsagePercent)
        download.append(snapshot.receivedBytesPerSecond)
        upload.append(snapshot.sentBytesPerSecond)
    }

    /// Made-up readings for the gallery.
    static let sample: SystemMetrics = {
        func wave(_ index: Int, _ speed: Double, _ shift: Double) -> Double {
            (sin(Double(index) * speed + shift) + 1) / 2
        }
        let total: UInt64 = 17_179_869_184
        var metrics = SystemMetrics()
        for index in 0..<historyLength {
            let burst = pow(wave(index, 0.21, 1.2), 3)
            let memory = 58 + 9 * wave(index, 0.07, 3.6)
            metrics.record(SystemStatusSnapshot(
                cpuUsagePercent: 14 + 22 * wave(index, 0.33, 0.4) + 26 * burst * wave(index, 1.1, 0),
                memoryUsagePercent: memory,
                usedMemoryBytes: UInt64(Double(total) * memory / 100),
                totalMemoryBytes: total,
                receivedBytesPerSecond: 350_000 + 7_800_000 * burst * (0.6 + 0.4 * wave(index, 0.9, 2)),
                sentBytesPerSecond: 90_000 + 1_100_000 * pow(wave(index, 0.27, 4.4), 4)
            ))
        }
        return metrics
    }()
}

/// Remembers the readings that `SystemStatusService` already publishes. It
/// does not measure anything itself.
@Observable
final class SystemMetricsService {
    static let shared = SystemMetricsService()

    private(set) var metrics = SystemMetrics()
    @ObservationIgnored private var subscription: AnyCancellable?

    private init() {
        subscription = SystemStatusService.shared.$snapshot
            .compactMap { $0 }
            .sink { [weak self] snapshot in self?.metrics.record(snapshot) }
    }
}
