// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint
// Parts adapted from Crisp (https://github.com/didriksg/Crisp, MIT); see LICENSE-Crisp.txt.

import AppKit
import ColorSync
import Combine
import CoreGraphics

/// One active display as the Displays feature sees it.
struct ControlledDisplay: Identifiable, Equatable {
    let id: CGDirectDisplayID
    let uuid: String
    let name: String
    let isBuiltIn: Bool
    let vendor: UInt32
    let product: UInt32
    var modes: [DisplayModeOption]
    var current: DisplayModeOption?
    /// 0, 90, 180 or 270.
    var rotation: Int
    var hdrSupported: Bool
    var hdrOn: Bool
    /// The built-in XDR panel's reference modes (Apple XDR Display, HDR Video, ...).
    var referenceModes: [ReferenceMode]
    var activeReferenceMode: Int?
    var adjustment: ImageAdjustment
    var hiDPIOverrideInstalled: Bool

    struct ReferenceMode: Identifiable, Equatable, Hashable {
        let index: Int
        let name: String
        var id: Int { index }
    }

    var resolutionChoices: [DisplayModeOption] {
        DisplayModeCatalog.resolutionChoices(from: modes, current: current)
    }

    /// Every size, the blurry low-resolution ones too, for "Show all resolutions".
    var allResolutionChoices: [DisplayModeOption] {
        DisplayModeCatalog.resolutionChoices(from: modes, current: current, includeLowResolution: true)
    }

    var refreshChoices: [DisplayModeOption] {
        guard let current else { return [] }
        return DisplayModeCatalog.refreshChoices(from: modes, for: current)
    }

    /// The largest unscaled mode: the panel's own pixels.
    var nativeSize: (width: Int, height: Int)? {
        let unscaled = modes.filter { !$0.isHiDPI && $0.pixelWidth == $0.width }
        guard let largest = unscaled.max(by: { $0.width * $0.height < $1.width * $1.height }) else { return nil }
        return (largest.width, largest.height)
    }
}

/// Resolution and HiDPI, refresh rate, rotation, HDR, XDR reference modes,
/// monitor input over DDC, image adjustment and saved display setups.
/// The display logic is adapted from Crisp; switching displays off and on,
/// brightness and monitor volume stay with Vorssaint's Brightness feature.
@MainActor
final class DisplayControlService: ObservableObject {
    static let shared = DisplayControlService()

    @Published private(set) var displays: [ControlledDisplay] = []
    @Published private(set) var busy: Set<CGDirectDisplayID> = []
    @Published private(set) var lastError: String?
    /// The input each monitor is on, from the last DDC read, by display uuid.
    @Published private(set) var inputs: [String: UInt16] = [:]
    @Published private(set) var presets: [DisplaySetupPreset] = []

    private var running = false
    private var screenObserver: NSObjectProtocol?
    private var wakeObserver: NSObjectProtocol?
    private var refreshWork: DispatchWorkItem?
    /// Each adjusted display's curve before the adjustment, by uuid.
    private var originalCurves: [String: (red: [CGGammaValue], green: [CGGammaValue], blue: [CGGammaValue])] = [:]
    /// Inputs to switch a monitor back to when it is switched on again, by uuid.
    private var returnInputs: [String: UInt16] = [:]
    private lazy var monitorPanel: NSObject? = {
        guard dlopen("/System/Library/PrivateFrameworks/MonitorPanel.framework/MonitorPanel", RTLD_LAZY) != nil,
              let type = NSClassFromString("MPDisplayMgr") as? NSObject.Type else { return nil }
        return type.init()
    }()

    private init() {}

    var isRunning: Bool { running }

    // MARK: - Lifecycle

    func syncWithPreferences() {
        let wanted = AppFeature.displayControl.isAvailable
        if wanted, !running { start() } else if !wanted, running { stop() }
    }

    private func start() {
        running = true
        presets = DisplaySetupPreset.load()
        SystemColorService.shared.start()
        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.scheduleRefresh(reapply: true) }
        }
        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.screensDidWakeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.scheduleRefresh(reapply: true) }
        }
        refresh()
        // Adjustments saved last time come back with the app.
        for display in displays where !display.adjustment.isNeutral {
            applyAdjustment(display.adjustment, to: display.id, save: false)
        }
    }

    private func stop() {
        running = false
        if let screenObserver { NotificationCenter.default.removeObserver(screenObserver) }
        if let wakeObserver { NSWorkspace.shared.notificationCenter.removeObserver(wakeObserver) }
        screenObserver = nil
        wakeObserver = nil
        refreshWork?.cancel()
        for display in displays where originalCurves[display.uuid] != nil {
            restoreOriginalCurve(of: display)
        }
        displays = []
    }

    private func scheduleRefresh(reapply: Bool) {
        refreshWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.running else { return }
                self.refresh()
                if reapply { self.reapplyAfterReconfiguration() }
            }
        }
        refreshWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8, execute: work)
    }

    // MARK: - Reading

    /// Screen notifications, wake and explicit changes rebuild the catalog.
    /// Reopening a page only needs the live settings if the mode is unchanged.
    func refresh(reuseModes: Bool = false) {
        guard running else { return }
        let updated = Self.activeDisplayIDs().map { id in
            read(id, reusing: reuseModes ? displays.first { $0.id == id } : nil)
        }
        if updated != displays { displays = updated }
        SystemColorService.shared.refresh()
    }

    private func read(_ id: CGDirectDisplayID, reusing previous: ControlledDisplay? = nil) -> ControlledDisplay {
        let uuid = Self.uuid(for: id) ?? "\(id)"
        let rotation = Int(CGDisplayRotation(id).rounded()) % 360
        let modes: [DisplayModeOption]
        let current: DisplayModeOption?
        if let previous, previous.uuid == uuid, previous.rotation == rotation,
           !previous.modes.isEmpty, let cached = previous.current,
           CGDisplayCopyDisplayMode(id)?.ioDisplayModeID == cached.id {
            modes = previous.modes
            current = cached
        } else {
            modes = DisplayModeCatalog.allModes(for: id)
            current = DisplayModeCatalog.currentMode(for: id, in: modes)
        }
        let panel = mpDisplay(for: id)
        let isBuiltIn = CGDisplayIsBuiltin(id) != 0
        let hdrSupported = !isBuiltIn && (panel?.value(forKey: "hasHDRModes") as? Bool) == true
        var referenceModes: [ControlledDisplay.ReferenceMode] = []
        var activeReference: Int?
        if let panel, (panel.value(forKey: "hasPresets") as? Bool) == true,
           let list = panel.value(forKey: "presets") as? [NSObject] {
            referenceModes = list.compactMap { preset in
                guard (preset.value(forKey: "isValid") as? Bool) == true,
                      let name = preset.value(forKey: "presetName") as? String,
                      let index = preset.value(forKey: "presetIndex") as? Int else { return nil }
                return ControlledDisplay.ReferenceMode(index: index, name: name)
            }
            activeReference = (panel.value(forKey: "activePreset") as? NSObject)?.value(forKey: "presetIndex") as? Int
        }
        let vendor = CGDisplayVendorNumber(id)
        let product = CGDisplayModelNumber(id)
        return ControlledDisplay(
            id: id, uuid: uuid, name: Self.name(for: id, builtIn: isBuiltIn),
            isBuiltIn: isBuiltIn, vendor: vendor, product: product,
            modes: modes, current: current, rotation: rotation,
            hdrSupported: hdrSupported,
            hdrOn: hdrSupported && (panel?.value(forKey: "preferHDRModes") as? Bool) == true,
            referenceModes: referenceModes, activeReferenceMode: activeReference,
            adjustment: Self.savedAdjustment(for: uuid),
            hiDPIOverrideInstalled: !isBuiltIn && HiDPIOverride.isInstalled(vendor: vendor, product: product))
    }

    private func mpDisplay(for id: CGDirectDisplayID) -> NSObject? {
        guard let list = monitorPanel?.value(forKey: "displays") as? [NSObject] else { return nil }
        return list.first { ($0.value(forKey: "displayID") as? UInt32) == id }
    }

    private func update(_ id: CGDirectDisplayID) {
        guard let index = displays.firstIndex(where: { $0.id == id }) else { return refresh() }
        displays[index] = read(id)
    }

    // MARK: - Resolution and refresh rate

    func setMode(_ mode: DisplayModeOption, on id: CGDirectDisplayID) {
        guard !busy.contains(id) else { return }
        busy.insert(id)
        lastError = nil
        Task.detached(priority: .userInitiated) {
            let ok = DisplayModeCatalog.apply(mode, on: id)
            await MainActor.run {
                self.busy.remove(id)
                if !ok { self.lastError = DisplayControlStrings.shared.modeFailed }
                self.update(id)
            }
        }
    }

    /// Keeps the current refresh rate when it exists at the new size.
    func setResolution(_ size: DisplayModeOption, on id: CGDirectDisplayID) {
        guard let display = displays.first(where: { $0.id == id }) else { return }
        let rate = display.current?.refreshRate ?? 0
        let target = display.modes.first {
            $0.sameShape(as: size) && DisplayModeOption.refreshMatches($0.refreshRate, rate)
                && $0.isVariableRefresh == (display.current?.isVariableRefresh ?? false)
        } ?? size
        setMode(target, on: id)
    }

    // MARK: - Rotation

    func setRotation(_ degrees: Int, on id: CGDirectDisplayID) {
        guard !busy.contains(id) else { return }
        busy.insert(id)
        Task.detached(priority: .userInitiated) {
            let ok = DisplayPrivateAPI.setRotation(degrees, on: id)
            await MainActor.run {
                self.busy.remove(id)
                if !ok { self.lastError = DisplayControlStrings.shared.rotationFailed }
                self.update(id)
            }
        }
    }

    // MARK: - HDR and reference modes

    func setHDR(_ on: Bool, on id: CGDirectDisplayID) {
        guard let panel = mpDisplay(for: id) else { return }
        let selector = NSSelectorFromString("setPreferHDRModes:")
        guard panel.responds(to: selector) else { return }
        typealias Fn = @convention(c) (NSObject, Selector, Bool) -> Void
        unsafeBitCast(panel.method(for: selector), to: Fn.self)(panel, selector, on)
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in self?.update(id) }
    }

    func setReferenceMode(_ index: Int, on id: CGDirectDisplayID) {
        guard let panel = mpDisplay(for: id),
              let list = panel.value(forKey: "presets") as? [NSObject],
              let preset = list.first(where: { ($0.value(forKey: "presetIndex") as? Int) == index }) else { return }
        _ = panel.perform(NSSelectorFromString("setActivePreset:"), with: preset)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in self?.update(id) }
    }

    // MARK: - Input over DDC

    func inputAvailable(for display: ControlledDisplay) -> Bool {
        !display.isBuiltIn && BrightnessService.shared.hasDDC(for: display.id)
    }

    func readInput(of display: ControlledDisplay) {
        guard inputAvailable(for: display) else { return }
        let uuid = display.uuid
        BrightnessService.shared.readVCP(DDCInputSource.vcp, for: display.id) { [weak self] current, _ in
            guard let current else { return }
            self?.inputs[uuid] = DDCInputSource.current(fromReply: current)
        }
    }

    /// Switches the monitor to another input. With `switchOff`, Vorssaint
    /// then switches the display off on this Mac (macOS otherwise keeps a
    /// blank screen in the arrangement) and switches it back to this Mac's
    /// input when it is switched on again.
    func switchInput(of display: ControlledDisplay, to value: UInt16, switchOff: Bool) {
        let uuid = display.uuid
        let returnInput = inputs[uuid]
        lastError = nil
        BrightnessService.shared.writeVCP(DDCInputSource.vcp, value: value, for: display.id) { [weak self] ok in
            guard let self else { return }
            guard ok else {
                self.lastError = DisplayControlStrings.shared.inputFailed
                return
            }
            self.inputs[uuid] = value
            guard switchOff, let returnInput, returnInput != value else { return }
            let brightness = BrightnessService.shared
            if let entry = brightness.displays.first(where: { $0.id == display.id }),
               entry.isActive, brightness.canToggleDisplay(entry) {
                self.returnInputs[uuid] = returnInput
                brightness.toggleDisplay(entry)
            }
        }
    }

    // MARK: - Image adjustment

    func setAdjustment(_ adjustment: ImageAdjustment, on id: CGDirectDisplayID) {
        guard let index = displays.firstIndex(where: { $0.id == id }) else { return }
        displays[index].adjustment = adjustment
        applyAdjustment(adjustment, to: id, save: true)
    }

    private func applyAdjustment(_ adjustment: ImageAdjustment, to id: CGDirectDisplayID, save: Bool) {
        guard let display = displays.first(where: { $0.id == id }) else { return }
        let uuid = display.uuid
        if save { Self.saveAdjustment(adjustment, for: uuid) }
        if adjustment.isNeutral {
            restoreOriginalCurve(of: display)
            return
        }
        if let original = originalCurves[uuid] {
            let curve = adjustment.curve(applyingTo: original)
            BrightnessService.shared.replacePictureCurve(for: id, red: curve.red, green: curve.green, blue: curve.blue)
            return
        }
        BrightnessService.shared.pictureCurve(for: id) { [weak self] original in
            guard let self, let original else { return }
            if self.originalCurves[uuid] == nil { self.originalCurves[uuid] = original }
            let base = self.originalCurves[uuid] ?? original
            // The newest choice wins if the sliders moved while this was read.
            let latest = self.displays.first(where: { $0.uuid == uuid })?.adjustment ?? adjustment
            guard !latest.isNeutral else { return }
            let curve = latest.curve(applyingTo: base)
            BrightnessService.shared.replacePictureCurve(for: id, red: curve.red, green: curve.green, blue: curve.blue)
        }
    }

    private func restoreOriginalCurve(of display: ControlledDisplay) {
        guard let original = originalCurves.removeValue(forKey: display.uuid) else { return }
        BrightnessService.shared.replacePictureCurve(for: display.id, red: original.red,
                                                     green: original.green, blue: original.blue)
    }

    /// After a reconnection or wake macOS puts every curve back, so the
    /// adjustments go on again, and a monitor switched back on returns to
    /// this Mac's input.
    /// The curves read before adjusting are kept: the baseline the
    /// brightness feature holds may already be the adjusted one.
    private func reapplyAfterReconfiguration() {
        for display in displays where !display.adjustment.isNeutral {
            applyAdjustment(display.adjustment, to: display.id, save: false)
        }
        for display in displays {
            guard let value = returnInputs[display.uuid] else { continue }
            writeReturnInput(value, to: display, attempt: 0)
        }
    }

    private func writeReturnInput(_ value: UInt16, to display: ControlledDisplay, attempt: Int) {
        // The brightness feature finds the monitor's DDC channel a moment
        // after the display returns.
        guard BrightnessService.shared.hasDDC(for: display.id) else {
            guard attempt < 8 else { returnInputs[display.uuid] = nil; return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in
                self?.writeReturnInput(value, to: display, attempt: attempt + 1)
            }
            return
        }
        returnInputs[display.uuid] = nil
        BrightnessService.shared.writeVCP(DDCInputSource.vcp, value: value, for: display.id) { [weak self] ok in
            if ok { self?.inputs[display.uuid] = value }
        }
    }

    private static func adjustmentKey(_ uuid: String) -> String { "displayControl.adjustment.\(uuid)" }

    private static func savedAdjustment(for uuid: String) -> ImageAdjustment {
        guard let data = UserDefaults.standard.data(forKey: adjustmentKey(uuid)),
              let value = try? JSONDecoder().decode(ImageAdjustment.self, from: data) else { return .neutral }
        return value
    }

    private static func saveAdjustment(_ adjustment: ImageAdjustment, for uuid: String) {
        if adjustment.isNeutral {
            UserDefaults.standard.removeObject(forKey: adjustmentKey(uuid))
        } else if let data = try? JSONEncoder().encode(adjustment) {
            UserDefaults.standard.set(data, forKey: adjustmentKey(uuid))
        }
    }

    // MARK: - HiDPI override

    func installHiDPI(_ ladder: HiDPIOverride.Ladder, on display: ControlledDisplay) {
        guard let native = display.nativeSize else {
            lastError = DisplayControlStrings.shared.noNativeSize
            return
        }
        busy.insert(display.id)
        lastError = nil
        Task {
            let error = await HiDPIOverride.install(ladder, vendor: display.vendor, product: display.product,
                                                    nativeWidth: native.width, nativeHeight: native.height)
            busy.remove(display.id)
            lastError = error
            try? await Task.sleep(nanoseconds: 1_000_000_000)
            update(display.id)
        }
    }

    func removeHiDPI(on display: ControlledDisplay) {
        busy.insert(display.id)
        lastError = nil
        Task {
            let error = await HiDPIOverride.remove(vendor: display.vendor, product: display.product)
            busy.remove(display.id)
            lastError = error
            update(display.id)
        }
    }

    // MARK: - Saved setups

    func saveCurrentSetup(named name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let colors = SystemColorService.shared
        var entries: [String: DisplaySetupPreset.Entry] = [:]
        for display in displays {
            let level = BrightnessService.shared.displays.first(where: { $0.id == display.id })?.brightness
            entries[display.uuid] = DisplaySetupPreset.Entry(
                width: display.current?.width, height: display.current?.height,
                hiDPI: display.current?.isHiDPI, refreshRate: display.current?.refreshRate,
                rotation: display.rotation, hdr: display.hdrSupported ? display.hdrOn : nil,
                referenceMode: display.activeReferenceMode,
                adjustment: display.adjustment, brightness: level)
        }
        let preset = DisplaySetupPreset(
            id: UUID(), name: trimmed, displays: entries,
            nightShift: colors.nightShiftAvailable ? colors.nightShiftEnabled : nil,
            trueTone: colors.trueToneAvailable ? colors.trueToneEnabled : nil)
        presets.removeAll { $0.name.caseInsensitiveCompare(trimmed) == .orderedSame }
        presets.append(preset)
        DisplaySetupPreset.save(presets)
    }

    func deletePreset(_ preset: DisplaySetupPreset) {
        presets.removeAll { $0.id == preset.id }
        DisplaySetupPreset.save(presets)
    }

    /// Applies what a setup saved to the displays that are here now; a
    /// display it does not know is left alone.
    func applyPreset(_ preset: DisplaySetupPreset) {
        lastError = nil
        let colors = SystemColorService.shared
        if let on = preset.nightShift, colors.nightShiftAvailable { colors.setNightShift(on) }
        if let on = preset.trueTone, colors.trueToneAvailable { colors.setTrueTone(on) }
        for display in displays {
            guard let entry = preset.displays[display.uuid] else { continue }
            if let hdr = entry.hdr, display.hdrSupported, hdr != display.hdrOn { setHDR(hdr, on: display.id) }
            if let reference = entry.referenceMode, reference != display.activeReferenceMode {
                setReferenceMode(reference, on: display.id)
            }
            if let adjustment = entry.adjustment, adjustment != display.adjustment {
                setAdjustment(adjustment, on: display.id)
            }
            if let level = entry.brightness, AppFeature.brightness.isAvailable {
                BrightnessService.shared.setBrightness(level, for: display.id)
            }
            let rotation = entry.rotation ?? display.rotation
            let mode = entry.width.flatMap { width in
                display.modes.first {
                    $0.width == width && $0.height == entry.height && $0.isHiDPI == (entry.hiDPI ?? $0.isHiDPI)
                        && DisplayModeOption.refreshMatches($0.refreshRate, entry.refreshRate ?? 0)
                }
            }
            let id = display.id
            let changesMode = mode != nil && mode?.id != display.current?.id
            let changesRotation = rotation != display.rotation && DisplayPrivateAPI.canRotate
            guard changesMode || changesRotation else { continue }
            busy.insert(id)
            Task.detached(priority: .userInitiated) {
                // Rotation first: it changes which sizes exist.
                if changesRotation { _ = DisplayPrivateAPI.setRotation(rotation, on: id) }
                if changesMode, let mode { _ = DisplayModeCatalog.apply(mode, on: id) }
                await MainActor.run {
                    self.busy.remove(id)
                    self.update(id)
                }
            }
        }
    }

    // MARK: - Display identity

    static func activeDisplayIDs() -> [CGDirectDisplayID] {
        var count: UInt32 = 0
        guard CGGetActiveDisplayList(0, nil, &count) == .success, count > 0 else { return [] }
        var ids = [CGDirectDisplayID](repeating: 0, count: Int(count))
        guard CGGetActiveDisplayList(count, &ids, &count) == .success else { return [] }
        // Mirrored displays follow their source.
        return ids.prefix(Int(count)).filter { CGDisplayMirrorsDisplay($0) == kCGNullDirectDisplay }
            .sorted { (CGDisplayIsMain($0) != 0 ? 0 : 1, $0) < (CGDisplayIsMain($1) != 0 ? 0 : 1, $1) }
    }

    static func uuid(for id: CGDirectDisplayID) -> String? {
        guard let uuid = CGDisplayCreateUUIDFromDisplayID(id)?.takeRetainedValue() else { return nil }
        return CFUUIDCreateString(nil, uuid) as String
    }

    private static func name(for id: CGDirectDisplayID, builtIn: Bool) -> String {
        let screen = NSScreen.screens.first {
            ($0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value == id
        }
        if let name = screen?.localizedName, !name.isEmpty { return name }
        return builtIn ? DisplayControlStrings.shared.builtInDisplay : DisplayControlStrings.shared.externalDisplay
    }
}

/// A saved display setup: per display (by uuid) its resolution, rotation,
/// HDR, reference mode, image adjustment and brightness, plus Night Shift
/// and True Tone.
struct DisplaySetupPreset: Codable, Identifiable, Equatable {
    struct Entry: Codable, Equatable {
        var width: Int?
        var height: Int?
        var hiDPI: Bool?
        var refreshRate: Double?
        var rotation: Int?
        var hdr: Bool?
        var referenceMode: Int?
        var adjustment: ImageAdjustment?
        var brightness: Double?
    }

    let id: UUID
    var name: String
    var displays: [String: Entry]
    var nightShift: Bool?
    var trueTone: Bool?

    static func load() -> [DisplaySetupPreset] {
        guard let data = UserDefaults.standard.data(forKey: DefaultsKey.displayControlPresets),
              let presets = try? JSONDecoder().decode([DisplaySetupPreset].self, from: data) else { return [] }
        return presets
    }

    static func save(_ presets: [DisplaySetupPreset]) {
        if let data = try? JSONEncoder().encode(presets) {
            UserDefaults.standard.set(data, forKey: DefaultsKey.displayControlPresets)
        }
    }
}

/// Input select over DDC (VCP 0x60) and the usual connector values.
enum DDCInputSource {
    static let vcp: UInt8 = 0x60
    /// DisplayPort 1 and 2, HDMI 1 and 2, USB-C (0x1B, outside MCCS but what most monitors use).
    static let standard: [UInt16] = [0x0F, 0x10, 0x11, 0x12, 0x1B]

    private static let names: [UInt16: String] = [
        0x01: "VGA 1", 0x02: "VGA 2", 0x03: "DVI 1", 0x04: "DVI 2",
        0x0F: "DisplayPort 1", 0x10: "DisplayPort 2",
        0x11: "HDMI 1", 0x12: "HDMI 2", 0x1B: "USB-C"
    ]

    static func name(for value: UInt16) -> String {
        names[value] ?? String(format: "Input 0x%02X", value)
    }

    /// MCCS keeps the input in the low byte; some monitors set flags above it.
    static func current(fromReply value: UInt16) -> UInt16 { value & 0xFF }

    static func options(including current: UInt16?) -> [UInt16] {
        guard let current, !standard.contains(current) else { return standard }
        return [current] + standard
    }
}
