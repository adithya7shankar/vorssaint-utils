// SPDX-License-Identifier: MIT
// Adapted from Crisp (https://github.com/didriksg/Crisp), Copyright (c) 2026 Didrik Galteland.
// See LICENSE-Crisp.txt in this folder.

import Foundation

/// Night Shift and True Tone, through CoreBrightness's CBBlueLightClient and
/// CBTrueToneClient. Loaded at run time; either one missing just hides its switch.
@MainActor
final class SystemColorService: ObservableObject {
    static let shared = SystemColorService()

    @Published private(set) var nightShiftEnabled = false
    @Published private(set) var trueToneEnabled = false
    @Published private(set) var nightShiftAvailable = false
    /// Changes at run time: True Tone is unavailable while the lid is closed.
    @Published private(set) var trueToneAvailable = false

    private var blueLightClient: NSObject?
    private var trueToneClient: NSObject?
    private var started = false

    private init() {}

    /// Loads the clients the first time something asks.
    func start() {
        guard !started else { return }
        started = true
        guard dlopen("/System/Library/PrivateFrameworks/CoreBrightness.framework/CoreBrightness", RTLD_LAZY) != nil
        else { return }
        if let type = NSClassFromString("CBBlueLightClient") as? NSObject.Type {
            blueLightClient = type.init()
            nightShiftAvailable = true
        }
        if let type = NSClassFromString("CBTrueToneClient") as? NSObject.Type {
            trueToneClient = type.init()
        }
        // Each client calls this block when its state changes anywhere.
        let onChange: @convention(block) () -> Void = { [weak self] in
            DispatchQueue.main.async { self?.refresh() }
        }
        let selector = NSSelectorFromString("setStatusNotificationBlock:")
        for client in [blueLightClient, trueToneClient].compactMap({ $0 }) where client.responds(to: selector) {
            typealias Fn = @convention(c) (NSObject, Selector, @convention(block) () -> Void) -> Void
            unsafeBitCast(client.method(for: selector), to: Fn.self)(client, selector, onChange)
        }
        // The display service refreshes both clients after reading the screens.
    }

    /// Reads the current state. The reads are XPC round trips, so they run
    /// off the main thread.
    func refresh() {
        let clients = ClientBox(blue: blueLightClient, trueTone: trueToneClient)
        DispatchQueue.global(qos: .userInitiated).async {
            var nightShift: Bool?
            if let client = clients.blue {
                let selector = NSSelectorFromString("getBlueLightStatus:")
                if client.responds(to: selector) {
                    var status = [UInt8](repeating: 0, count: 64)
                    typealias Fn = @convention(c) (NSObject, Selector, UnsafeMutableRawPointer) -> Bool
                    let ok = status.withUnsafeMutableBytes {
                        unsafeBitCast(client.method(for: selector), to: Fn.self)(client, selector, $0.baseAddress!)
                    }
                    // {BOOL active, BOOL enabled, ...}
                    if ok { nightShift = status[1] != 0 }
                }
            }
            var trueTone: Bool?
            var trueToneAvailable = false
            if let client = clients.trueTone {
                trueToneAvailable = Self.boolCall(client, "supported") && Self.boolCall(client, "available")
                if trueToneAvailable { trueTone = Self.boolCall(client, "enabled") }
            }
            DispatchQueue.main.async {
                if let nightShift, nightShift != self.nightShiftEnabled { self.nightShiftEnabled = nightShift }
                if self.trueToneAvailable != trueToneAvailable { self.trueToneAvailable = trueToneAvailable }
                if let trueTone, trueTone != self.trueToneEnabled { self.trueToneEnabled = trueTone }
            }
        }
    }

    func setNightShift(_ on: Bool) {
        guard let client = blueLightClient else { return }
        Self.setBoolCall(client, "setEnabled:", on)
        nightShiftEnabled = on
    }

    func setTrueTone(_ on: Bool) {
        guard let client = trueToneClient else { return }
        Self.setBoolCall(client, "setEnabled:", on)
        trueToneEnabled = on
    }

    private nonisolated static func boolCall(_ object: NSObject, _ name: String) -> Bool {
        let selector = NSSelectorFromString(name)
        guard object.responds(to: selector) else { return false }
        typealias Fn = @convention(c) (NSObject, Selector) -> Bool
        return unsafeBitCast(object.method(for: selector), to: Fn.self)(object, selector)
    }

    private nonisolated static func setBoolCall(_ object: NSObject, _ name: String, _ value: Bool) {
        let selector = NSSelectorFromString(name)
        guard object.responds(to: selector) else { return }
        typealias Fn = @convention(c) (NSObject, Selector, Bool) -> Void
        unsafeBitCast(object.method(for: selector), to: Fn.self)(object, selector, value)
    }
}

/// The CoreBrightness clients are XPC proxies, safe to message from any thread.
private struct ClientBox: @unchecked Sendable {
    let blue: NSObject?
    let trueTone: NSObject?
}
