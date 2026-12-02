// SPDX-License-Identifier: MIT
// Adapted from Crisp (https://github.com/didriksg/Crisp), Copyright (c) 2026 Didrik Galteland.
// See LICENSE-Crisp.txt in this folder.

import CoreGraphics
import Foundation

/// A display's picture adjustment. Sliders run -100...100 with 0 neutral.
struct ImageAdjustment: Codable, Equatable, Sendable {
    var contrast: Double = 0
    var gamma: Double = 0
    var gain: Double = 0
    /// Positive is warmer (down to 2000 K), negative cooler (up to 12000 K).
    var temperature: Double = 0
    var inverted = false

    static let neutral = ImageAdjustment()
    var isNeutral: Bool { self == .neutral }

    /// The display's curve with this adjustment applied on top. Composing onto
    /// the display's own curve keeps its colour profile; Crisp writes a fresh
    /// formula instead, which drops it.
    func curve(applyingTo original: (red: [CGGammaValue], green: [CGGammaValue], blue: [CGGammaValue]))
        -> (red: [CGGammaValue], green: [CGGammaValue], blue: [CGGammaValue]) {
        let exponent = pow(2.0, -gamma / 100)
        let globalGain = max(0, 1 + gain / 100)
        let tint = Self.temperatureFactors(temperature)
        let shift = contrast / 250
        func channel(_ source: [CGGammaValue], tint: Double) -> [CGGammaValue] {
            let count = source.count
            guard count > 1 else { return source }
            var low = -shift
            var high = globalGain * tint + shift
            if inverted { swap(&low, &high) }
            return (0..<count).map { index in
                let input = Double(index) / Double(count - 1)
                let mapped = max(0, min(1, low + (high - low) * pow(input, exponent)))
                return Self.sample(source, at: mapped)
            }
        }
        return (channel(original.red, tint: tint.r),
                channel(original.green, tint: tint.g),
                channel(original.blue, tint: tint.b))
    }

    /// The original curve's value at `position` (0...1), linearly interpolated.
    private static func sample(_ table: [CGGammaValue], at position: Double) -> CGGammaValue {
        let scaled = position * Double(table.count - 1)
        let lower = Int(scaled.rounded(.down))
        let upper = min(lower + 1, table.count - 1)
        let fraction = CGGammaValue(scaled - Double(lower))
        return table[lower] + (table[upper] - table[lower]) * fraction
    }

    /// Per-channel multipliers, normalised so 6500 K is (1, 1, 1) (Tanner Helland's fit).
    private static func temperatureFactors(_ slider: Double) -> (r: Double, g: Double, b: Double) {
        guard slider != 0 else { return (1, 1, 1) }
        let kelvin = slider > 0 ? 6500 - slider / 100 * 4500 : 6500 - slider / 100 * 5500
        let target = rgb(kelvin)
        let white = rgb(6500)
        return (white.0 > 0 ? target.0 / white.0 : target.0,
                white.1 > 0 ? target.1 / white.1 : target.1,
                white.2 > 0 ? target.2 / white.2 : target.2)
    }

    private static func rgb(_ kelvin: Double) -> (Double, Double, Double) {
        let t = max(1000, min(40000, kelvin)) / 100
        let r = t <= 66 ? 1 : max(0, min(1, 1.292936186 * pow(t - 60, -0.1332047592)))
        let g = t <= 66
            ? max(0, min(1, 0.390081579 * log(t) - 0.631841444))
            : max(0, min(1, 1.129890861 * pow(t - 60, -0.0755148492)))
        let b: Double = t >= 66 ? 1 : (t <= 19 ? 0 : max(0, min(1, 0.543206789 * log(t - 10) - 1.196254089)))
        return (r, g, b)
    }
}
