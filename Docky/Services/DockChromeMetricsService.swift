//
//  DockChromeMetricsService.swift
//  Docky
//
//  How the dock drawn right now differs from the resting one, measured from
//  the row of tiles after every layout. The window reads it to know whether
//  the pointer is on the dock. Kept on its own service so the writer (tile
//  view) is NOT an observer — otherwise every write would re-render the tile
//  view it just measured.
//

import CoreGraphics
import Foundation
import Observation

@Observable
final class DockChromeMetricsService {
    /// How much longer than `chromeSize` the dock is: magnified icons, and
    /// tiles that are still closing. Negative while a tile opens.
    private(set) var alongAxisGrowth: CGFloat = 0

    /// How far the dock is from where its alignment alone would put it. Zero
    /// for a centered stack, which grows evenly both ways.
    private(set) var alongAxisOffset: CGFloat = 0

    func setAlongAxis(growth: CGFloat, offset: CGFloat) {
        if abs(alongAxisGrowth - growth) > 0.0001 {
            alongAxisGrowth = growth
        }
        if abs(alongAxisOffset - offset) > 0.0001 {
            alongAxisOffset = offset
        }
    }
}
