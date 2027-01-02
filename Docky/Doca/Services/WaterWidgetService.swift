//
//  WaterWidgetService.swift
//  Doca
//

import Foundation
import Observation

/// The water log that every water widget shows.
@Observable
final class WaterWidgetService {
    static let shared = WaterWidgetService()

    private(set) var log: WaterLog {
        didSet { WidgetStateStore.save(log, .water) }
    }

    private init() {
        log = WidgetStateStore.load(.water) ?? WaterLog()
    }

    var glassesToday: Int { log.glasses(at: .now, calendar: .current) }

    func addGlass() { log.add(at: .now, calendar: .current) }

    func removeGlass() { log.remove(at: .now, calendar: .current) }

    func resetToday() { log.reset(at: .now, calendar: .current) }
}
