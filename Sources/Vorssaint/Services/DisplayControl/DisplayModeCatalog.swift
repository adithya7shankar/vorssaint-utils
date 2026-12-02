// SPDX-License-Identifier: MIT
// Adapted from Crisp (https://github.com/didriksg/Crisp), Copyright (c) 2026 Didrik Galteland.
// See LICENSE-Crisp.txt in this folder.

import CoreGraphics
import Foundation

/// One resolution a display can show: its size in points, its pixels and
/// refresh rate. The id is the IODisplayModeID, which macOS renumbers when the
/// list is rebuilt, so a saved choice keeps the attributes, not the id.
struct DisplayModeOption: Identifiable, Equatable, Hashable, Sendable {
    let id: Int32
    let width: Int
    let height: Int
    let pixelWidth: Int
    let pixelHeight: Int
    /// 0 is the display's default timing, shown as 60 Hz like System Settings.
    let refreshRate: Double
    let isHiDPI: Bool
    let isNative: Bool
    /// The variable-refresh twin of an otherwise identical mode.
    var isVariableRefresh = false
    /// The size macOS calls Default (the IOKit default-mode flag).
    var isDefault = false

    var sizeLabel: String { "\(width) × \(height)" }

    var refreshLabel: String {
        guard refreshRate > 0 else { return "60 Hz" }
        let rounded = refreshRate.rounded()
        let rate = abs(refreshRate - rounded) < 0.01 ? "\(Int(rounded)) Hz" : String(format: "%.2f Hz", refreshRate)
        return isVariableRefresh ? "Up to \(rate)" : rate
    }

    func sameShape(as other: DisplayModeOption) -> Bool {
        width == other.width && height == other.height && isHiDPI == other.isHiDPI
    }

    static func refreshMatches(_ a: Double, _ b: Double) -> Bool {
        a == 0 || b == 0 || abs(a - b) < 1
    }
}

/// The private CoreGraphics calls behind resolutions macOS hides from its own
/// list, rotation and mode switching. Looked up at run time: a macOS without
/// one just loses what it does.
enum DisplayPrivateAPI {
    private typealias ConfigureModeFn = @convention(c) (CGDisplayConfigRef?, CGDirectDisplayID, Int32) -> CGError
    private typealias ModeCountFn = @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Int32>) -> CGError
    private typealias ModeDescriptionFn = @convention(c) (CGDirectDisplayID, Int32, UnsafeMutableRawPointer, Int32) -> CGError
    private typealias RotationFn = @convention(c) (CGDirectDisplayID, Int32) -> CGError

    private static func symbol<T>(_ name: String) -> T? {
        guard let address = dlsym(UnsafeMutableRawPointer(bitPattern: -2) /* RTLD_DEFAULT */, name)
                ?? dlsym(dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY), name)
        else { return nil }
        return unsafeBitCast(address, to: T.self)
    }

    private static let configureMode: ConfigureModeFn? = symbol("CGSConfigureDisplayMode")
    private static let modeCount: ModeCountFn? = symbol("CGSGetNumberOfDisplayModes")
    private static let modeDescription: ModeDescriptionFn? = symbol("CGSGetDisplayModeDescriptionOfLength")
    private static let rotation: RotationFn? = symbol("SLSSetDisplayRotation")

    static var canRotate: Bool { rotation != nil }

    /// One row of the private mode table. The 212-byte record is read by
    /// offset rather than mapped onto a Swift struct, whose layout Swift
    /// does not promise.
    struct ModeRecord {
        let id: Int32
        let flags: UInt32
        let width: Int
        let height: Int
        let freq: Int
        let density: Float
        var isUsable: Bool { flags & 0x4000_0000 == 0 }
    }

    private static let recordLength = 212

    static func modeRecords(for displayID: CGDirectDisplayID) -> [ModeRecord] {
        guard let modeCount, let modeDescription else { return [] }
        var count: Int32 = 0
        guard modeCount(displayID, &count) == .success, count > 0 else { return [] }
        let buffer = UnsafeMutableRawPointer.allocate(byteCount: recordLength, alignment: 8)
        defer { buffer.deallocate() }
        var records: [ModeRecord] = []
        for index in 0..<count {
            buffer.initializeMemory(as: UInt8.self, repeating: 0, count: recordLength)
            guard modeDescription(displayID, index, buffer, Int32(recordLength)) == .success else { continue }
            records.append(ModeRecord(
                id: Int32(bitPattern: buffer.loadUnaligned(fromByteOffset: 0, as: UInt32.self)),
                flags: buffer.loadUnaligned(fromByteOffset: 4, as: UInt32.self),
                width: Int(buffer.loadUnaligned(fromByteOffset: 8, as: UInt32.self)),
                height: Int(buffer.loadUnaligned(fromByteOffset: 12, as: UInt32.self)),
                freq: Int(buffer.loadUnaligned(fromByteOffset: 190, as: UInt16.self)),
                density: buffer.loadUnaligned(fromByteOffset: 208, as: Float.self)))
        }
        return records
    }

    /// Applies a mode by number inside a configuration transaction; reaches
    /// the GPU-scaled HiDPI modes the public call cannot set.
    static func configure(modeID: Int32, on displayID: CGDirectDisplayID) -> Bool {
        guard let configureMode else { return false }
        var config: CGDisplayConfigRef?
        guard CGBeginDisplayConfiguration(&config) == .success, let config else { return false }
        guard configureMode(config, displayID, modeID) == .success else {
            CGCancelDisplayConfiguration(config)
            return false
        }
        return CGCompleteDisplayConfiguration(config, .permanently) == .success
    }

    /// Degrees: 0, 90, 180 or 270. Blocks for up to two seconds.
    static func setRotation(_ degrees: Int, on displayID: CGDirectDisplayID) -> Bool {
        rotation?(displayID, Int32(degrees)) == .success
    }
}

/// Lists and applies display modes: the public list, plus the HiDPI modes
/// macOS keeps out of it, with the variable-refresh twins told apart.
enum DisplayModeCatalog {
    private static let options = [kCGDisplayShowDuplicateLowResolutionModes: true] as CFDictionary

    static func allModes(for displayID: CGDirectDisplayID) -> [DisplayModeOption] {
        guard let raw = CGDisplayCopyAllDisplayModes(displayID, options) as? [CGDisplayMode], !raw.isEmpty else {
            return []
        }
        let records = DisplayPrivateAPI.modeRecords(for: displayID)
        let variable = variableModeIDs(records)
        let nativeWidth = nativePixelWidth(raw)
        var seen = Set<Int32>()
        var modes: [DisplayModeOption] = raw.compactMap { mode in
            guard seen.insert(mode.ioDisplayModeID).inserted, mode.isUsableForDesktopGUI() else { return nil }
            return DisplayModeOption(id: mode.ioDisplayModeID, width: mode.width, height: mode.height,
                                     pixelWidth: mode.pixelWidth, pixelHeight: mode.pixelHeight,
                                     refreshRate: mode.refreshRate, isHiDPI: mode.pixelWidth > mode.width,
                                     isNative: mode.pixelWidth >= nativeWidth,
                                     isVariableRefresh: variable.contains(mode.ioDisplayModeID),
                                     isDefault: mode.ioFlags & 0x4 != 0)
        }
        // HiDPI modes at the panel's own aspect that only the private list carries.
        let aspect = nativeAspect(raw)
        for record in records where record.isUsable && record.density >= 1.5 && !seen.contains(record.id) {
            guard record.height > 0 else { continue }
            if aspect > 0, abs(Double(record.width) / Double(record.height) - aspect) / aspect >= 0.02 { continue }
            seen.insert(record.id)
            let pixelWidth = Int((Float(record.width) * record.density).rounded())
            let pixelHeight = Int((Float(record.height) * record.density).rounded())
            modes.append(DisplayModeOption(id: record.id, width: record.width, height: record.height,
                                           pixelWidth: pixelWidth, pixelHeight: pixelHeight,
                                           refreshRate: Double(record.freq), isHiDPI: pixelWidth > record.width,
                                           isNative: pixelWidth >= nativeWidth,
                                           isVariableRefresh: variable.contains(record.id),
                                           isDefault: record.flags & 0x4 != 0))
        }
        return modes.sorted { lhs, rhs in
            if lhs.width != rhs.width { return lhs.width > rhs.width }
            if lhs.height != rhs.height { return lhs.height > rhs.height }
            if lhs.isHiDPI != rhs.isHiDPI { return lhs.isHiDPI }
            if lhs.refreshRate != rhs.refreshRate { return lhs.refreshRate > rhs.refreshRate }
            return lhs.isVariableRefresh && !rhs.isVariableRefresh
        }
    }

    /// The modes worth offering: one per size and HiDPI flag (at the best
    /// refresh rate), sizes a desktop can use, in the panel's orientation.
    static func resolutionChoices(from modes: [DisplayModeOption], current: DisplayModeOption?,
                                  includeLowResolution: Bool = false) -> [DisplayModeOption] {
        var best: [String: DisplayModeOption] = [:]
        var order: [String] = []
        // Where HiDPI sizes exist, the blurry unscaled copies of them are left
        // out (System Settings' "low resolution" modes); the panel's own
        // native size and whatever is showing now stay.
        let hasHiDPI = !includeLowResolution && modes.contains(where: \.isHiDPI)
        for mode in modes {
            guard min(mode.width, mode.height) >= 600, max(mode.width, mode.height) >= 800 else { continue }
            if hasHiDPI, !mode.isHiDPI, !mode.isNative, current.map({ !mode.sameShape(as: $0) }) ?? true { continue }
            if let current, mode.width != mode.height, current.width != current.height,
               (mode.width > mode.height) != (current.width > current.height) { continue }
            let key = "\(mode.width)x\(mode.height)-\(mode.isHiDPI)"
            if best[key] == nil { order.append(key) }
            // Prefer the current refresh rate, then the highest fixed rate.
            if let existing = best[key] {
                let keepsCurrent = current.map { existing.sameShape(as: $0)
                    && DisplayModeOption.refreshMatches(existing.refreshRate, $0.refreshRate) } ?? false
                if keepsCurrent { continue }
                if mode.refreshRate > existing.refreshRate
                    || (current.map { mode.sameShape(as: $0) && DisplayModeOption.refreshMatches(mode.refreshRate, $0.refreshRate) } ?? false) {
                    best[key] = mode
                }
            } else {
                best[key] = mode
            }
        }
        return order.compactMap { best[$0] }
    }

    /// The handful of sizes System Settings shows as tiles, from Larger Text
    /// to More Space: sharp (HiDPI) sizes at the panel's own shape, at most
    /// five, always keeping the smallest, the largest, the default and the
    /// current one. A monitor without HiDPI sizes gets its own sizes instead.
    static func scaledChoices(from modes: [DisplayModeOption], current: DisplayModeOption?) -> [DisplayModeOption] {
        let all = resolutionChoices(from: modes, current: current)
        let native = all.filter { !$0.isHiDPI && $0.isNative }.first ?? all.first
        let aspect = native.map { Double($0.width) / Double(max($0.height, 1)) } ?? 0
        func sameShape(_ mode: DisplayModeOption) -> Bool {
            aspect <= 0 || abs(Double(mode.width) / Double(max(mode.height, 1)) - aspect) / aspect < 0.02
        }
        let hiDPI = all.filter { $0.isHiDPI && sameShape($0) }
        var pool = (hiDPI.count >= 2 ? hiDPI : all.filter { !$0.isHiDPI && sameShape($0) })
            .sorted { $0.width < $1.width }
        guard pool.count > 5 else { return pool }
        let defaultKey = modes.first(where: \.isDefault).map { "\($0.width)x\($0.height)" }
        func key(_ mode: DisplayModeOption) -> String { "\(mode.width)x\(mode.height)" }
        var keep = Set([0, pool.count - 1])
        if let index = pool.firstIndex(where: { key($0) == defaultKey }) { keep.insert(index) }
        if let current, let index = pool.firstIndex(where: { $0.sameShape(as: current) }) { keep.insert(index) }
        // Fill the rest with the sizes farthest from those already kept.
        while keep.count < 5 {
            let next = pool.indices.filter { !keep.contains($0) }
                .max { a, b in keep.map { abs($0 - a) }.min()! < keep.map { abs($0 - b) }.min()! }
            guard let next else { break }
            keep.insert(next)
        }
        pool = keep.sorted().map { pool[$0] }
        return pool
    }

    /// The refresh rates offered at one size.
    static func refreshChoices(from modes: [DisplayModeOption], for size: DisplayModeOption) -> [DisplayModeOption] {
        var seen = Set<String>()
        return modes.filter { $0.sameShape(as: size) }.filter {
            seen.insert("\(Int($0.refreshRate.rounded()))-\($0.isVariableRefresh)").inserted
        }
    }

    static func currentMode(for displayID: CGDirectDisplayID, in modes: [DisplayModeOption]) -> DisplayModeOption? {
        guard let mode = CGDisplayCopyDisplayMode(displayID) else { return nil }
        if let listed = modes.first(where: { $0.id == mode.ioDisplayModeID }) { return listed }
        return DisplayModeOption(id: mode.ioDisplayModeID, width: mode.width, height: mode.height,
                                 pixelWidth: mode.pixelWidth, pixelHeight: mode.pixelHeight,
                                 refreshRate: mode.refreshRate, isHiDPI: mode.pixelWidth > mode.width,
                                 isNative: false)
    }

    /// Applies a mode, through the public call when it can, else by number.
    /// Blocks; call off the main thread.
    static func apply(_ mode: DisplayModeOption, on displayID: CGDirectDisplayID) -> Bool {
        if let raw = (CGDisplayCopyAllDisplayModes(displayID, options) as? [CGDisplayMode])?
            .first(where: { $0.ioDisplayModeID == mode.id }) {
            var config: CGDisplayConfigRef?
            if CGBeginDisplayConfiguration(&config) == .success, let config {
                if CGConfigureDisplayWithDisplayMode(config, displayID, raw, nil) == .success,
                   CGCompleteDisplayConfiguration(config, .permanently) == .success {
                    return true
                }
                CGCancelDisplayConfiguration(config)
            }
        }
        return DisplayPrivateAPI.configure(modeID: mode.id, on: displayID)
    }

    // MARK: - Helpers

    private static func nativePixelWidth(_ raw: [CGDisplayMode]) -> Int {
        raw.filter { $0.pixelWidth == $0.width }.map(\.pixelWidth).max() ?? raw.map(\.pixelWidth).max() ?? 0
    }

    private static func nativeAspect(_ raw: [CGDisplayMode]) -> Double {
        let unscaled = raw.filter { $0.pixelWidth == $0.width && $0.pixelHeight == $0.height }
        let candidates = unscaled.isEmpty ? raw : unscaled
        guard let largest = candidates.max(by: { $0.pixelWidth * $0.pixelHeight < $1.pixelWidth * $1.pixelHeight }),
              largest.height > 0 else { return 0 }
        return Double(largest.width) / Double(largest.height)
    }

    /// The variable member of each exact duplicate pair: the default-flagged
    /// twin is the fixed one, else the lower mode number is the variable one.
    private static func variableModeIDs(_ records: [DisplayPrivateAPI.ModeRecord]) -> Set<Int32> {
        var groups: [String: [DisplayPrivateAPI.ModeRecord]] = [:]
        for record in records where record.isUsable {
            groups["\(record.width)x\(record.height)@\(record.freq)@\(String(format: "%.2f", record.density))",
                   default: []].append(record)
        }
        var variable = Set<Int32>()
        for pair in groups.values where pair.count == 2 {
            let defaulted = pair.filter { $0.flags & 0x4 != 0 }
            if defaulted.count == 1, let other = pair.first(where: { $0.flags & 0x4 == 0 }) {
                variable.insert(other.id)
            } else if let first = pair.min(by: { $0.id < $1.id }) {
                variable.insert(first.id)
            }
        }
        return variable
    }
}
