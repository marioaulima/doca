//
//  DockEdge+SwiftUI.swift
//  Doca
//

import SwiftUI

extension DockEdge {
    /// Keeps a dock's content against this edge, and at its start, center or
    /// end along it.
    func contentAlignment(_ alignment: DockAlignment) -> Alignment {
        if isVertical {
            let vertical: VerticalAlignment = switch alignment {
            case .start: .top
            case .center: .center
            case .end: .bottom
            }
            return Alignment(horizontal: self == .left ? .leading : .trailing, vertical: vertical)
        }
        let horizontal: HorizontalAlignment = switch alignment {
        case .start: .leading
        case .center: .center
        case .end: .trailing
        }
        return Alignment(horizontal: horizontal, vertical: self == .top ? .top : .bottom)
    }
}

extension Tile {
    /// Parts of the dock that are not something to click.
    var isStructural: Bool {
        switch content {
        case .divider, .spacer, .flexibleSpacer: true
        default: false
        }
    }
}
