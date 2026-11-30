// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// How urgently the charge is shown: amber for the early warning, red when low.
enum BatteryWarning: Equatable {
    case none, early, low
}

enum BatteryWarningSupport {
    static let defaultLowBatteryThreshold = 10
    static let defaultEarlyBatteryThreshold = 20

    /// Red at or below the low threshold, amber a little earlier when asked
    /// for. Neither shows while the Mac is plugged in. The switches are the
    /// stored preferences the (removed) Dynamic Island used to expose.
    static func menuBarWarning(percent: Int?, externalConnected: Bool,
                               in defaults: UserDefaults = .standard) -> BatteryWarning {
        guard defaults.object(forKey: DefaultsKey.notchLowBatteryMenuBar) as? Bool ?? true,
              defaults.bool(forKey: DefaultsKey.notchLowBatteryTint),
              !externalConnected, let percent else { return .none }
        let low = min(max(defaults.object(forKey: DefaultsKey.notchLowBatteryThreshold) as? Int
                          ?? defaultLowBatteryThreshold, 5), 50)
        if percent <= low { return .low }
        let early = min(max(defaults.object(forKey: DefaultsKey.notchLowBatteryEarlyThreshold) as? Int
                            ?? defaultEarlyBatteryThreshold, low + 1), 80)
        if defaults.bool(forKey: DefaultsKey.notchLowBatteryEarly), percent <= early { return .early }
        return .none
    }
}
