//
//  DockVisibility.swift
//  Doca
//

import Observation

/// Tells views and the windows beside a dock whether it is out. Changes when
/// the dock starts to come or go, and not when it arrives.
@Observable
final class DockVisibility {
    var isShown = true
}
