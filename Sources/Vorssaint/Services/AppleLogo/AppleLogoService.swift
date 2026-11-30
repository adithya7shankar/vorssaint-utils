// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import Combine

/// The illuminated Apple logo on the lid of a MacBook Pro with PROLED XDR
/// Display: on and off, brightness, effects, battery and charging indicators,
/// following the sound and Morse code. The hardware work is LogoLight's
/// (`LogoController`, adapted from github.com/Ark0N/LogoLight); this service
/// is the Vorssaint side: saved choices, sleep and wake, the battery, and
/// handing the logo back to macOS when the feature goes.
@MainActor
final class AppleLogoService: ObservableObject {
    static let shared = AppleLogoService()

    /// Whether this Mac has the illuminated logo. Read once: the hardware does not change.
    nonisolated static let isHardwareSupported: Bool = LogoStatusReader().read().isSupported

    @Published private(set) var status: LogoStatus = .unsupported
    /// What the switch shows while a change is on its way.
    @Published private(set) var requested: LogoIllumination?
    @Published private(set) var effect: LogoEffect = .none
    @Published private(set) var brightness: Double = 1
    @Published private(set) var followsBattery = false
    @Published private(set) var breathesWhileCharging = false
    @Published private(set) var isCharging = false
    @Published private(set) var morse: MorseMessage?
    @Published private(set) var lastError: String?
    @Published private(set) var soundNeedsPermission = false

    private var controller: LogoController?
    private var switchTask: Task<Void, Never>?
    private var queued: LogoIllumination?
    private var batteryObserver: BatteryObserver?
    private var observers: [NSObjectProtocol] = []
    private var timers: [Timer] = []
    private var wasBuiltInDisplayAwake: Bool?
    private let reader = LogoStatusReader()

    private init() {}

    var isRunning: Bool { controller != nil }
    var canControlDirectly: Bool { controller?.canControlDirectly ?? false }
    var canFollowSound: Bool { controller?.canFollowSound ?? false }
    var isOn: Bool { (requested ?? status.setting ?? .on) == .on }

    // MARK: - Lifecycle

    func syncWithPreferences() {
        let wanted = AppFeature.appleLogo.isAvailable && Self.isHardwareSupported
        if wanted, controller == nil {
            start()
        } else if !wanted, controller != nil {
            stop()
        }
    }

    /// Hands the logo back to macOS before the app quits: normal brightness and
    /// no effect, with the on/off setting left as the person chose it.
    func prepareForTermination() {
        controller?.restoreNormalLighting()
    }

    private func start() {
        let controller = LogoController.live()
        self.controller = controller
        let defaults = UserDefaults.standard
        let savedBrightness = defaults.object(forKey: DefaultsKey.appleLogoBrightness) != nil
            ? defaults.double(forKey: DefaultsKey.appleLogoBrightness) : nil
        let savedEffect = defaults.string(forKey: DefaultsKey.appleLogoEffect).flatMap(LogoEffect.init(rawValue:))
        // The sudoers fallback is never installed from here; without direct
        // control each switch asks for the password through macOS.
        controller.autoEnablesPasswordless = false
        controller.start(brightness: savedBrightness, effect: savedEffect ?? .none,
                         followsBattery: defaults.bool(forKey: DefaultsKey.appleLogoFollowsBattery),
                         breathesWhileCharging: defaults.bool(forKey: DefaultsKey.appleLogoBreathesWhileCharging))
        controller.onSoundFailed = { [weak self] error in self?.soundFailed(error) }
        controller.onMorseEnded = { [weak self] in self?.refresh() }
        controller.willPromptForPassword = { NSApp.activate(ignoringOtherApps: true) }

        batteryObserver = BatteryObserver { [weak self] in
            self?.controller?.batteryDidChange()
            self?.refresh()
        }
        observeDisplay()
        // corebrightnessd only reads the flat brightness mapping when the
        // display's brightness changes; one key read every 10 s keeps it.
        addTimer(every: 10) { [weak self] in self?.controller?.keepBrightnessUntied() }
        addTimer(every: 10) { [weak self] in self?.refresh() }
        refresh()
    }

    private func stop() {
        switchTask?.cancel()
        switchTask = nil
        queued = nil
        requested = nil
        controller?.restoreNormalLighting()
        controller = nil
        batteryObserver = nil
        let workspace = NSWorkspace.shared.notificationCenter
        for observer in observers {
            workspace.removeObserver(observer)
            NotificationCenter.default.removeObserver(observer)
        }
        observers = []
        timers.forEach { $0.invalidate() }
        timers = []
        status = .unsupported
    }

    private func addTimer(every interval: TimeInterval, _ body: @escaping @MainActor () -> Void) {
        let timer = Timer(timeInterval: interval, repeats: true) { _ in
            MainActor.assumeIsolated { body() }
        }
        timer.tolerance = interval / 5
        RunLoop.main.add(timer, forMode: .common)
        timers.append(timer)
    }

    // MARK: - State

    func refresh() {
        guard let controller else { return }
        status = controller.status()
        effect = controller.effect
        brightness = controller.brightness
        followsBattery = controller.followsBattery
        breathesWhileCharging = controller.breathesWhileCharging
        isCharging = controller.isCharging
        morse = controller.morse
    }

    // MARK: - Actions

    func setOn(_ on: Bool) {
        guard controller != nil else { return }
        let target: LogoIllumination = on ? .on : .off
        requested = target
        lastError = nil
        guard switchTask == nil else {
            queued = target
            return
        }
        switchTask = Task { [weak self] in
            var next: LogoIllumination? = target
            while let target = next, let self, let controller = self.controller {
                do {
                    _ = try await controller.set(target)
                } catch LogoLightError.cancelled {
                    // The password dialog was closed.
                } catch {
                    self.lastError = error.localizedDescription
                }
                next = self.queued == target ? nil : self.queued
                self.queued = nil
            }
            self?.switchTask = nil
            self?.requested = nil
            self?.refresh()
        }
    }

    func setBrightness(_ value: Double) {
        guard let controller else { return }
        controller.setBrightness(value)
        UserDefaults.standard.set(value, forKey: DefaultsKey.appleLogoBrightness)
        brightness = controller.brightness
    }

    func setEffect(_ effect: LogoEffect) {
        guard let controller else { return }
        soundNeedsPermission = false
        controller.setEffect(effect)
        UserDefaults.standard.set(effect.rawValue, forKey: DefaultsKey.appleLogoEffect)
        refresh()
    }

    func setFollowsBattery(_ follows: Bool) {
        controller?.setFollowsBattery(follows)
        UserDefaults.standard.set(follows, forKey: DefaultsKey.appleLogoFollowsBattery)
        refresh()
    }

    func setBreathesWhileCharging(_ breathes: Bool) {
        controller?.setBreathesWhileCharging(breathes)
        UserDefaults.standard.set(breathes, forKey: DefaultsKey.appleLogoBreathesWhileCharging)
        refresh()
    }

    @discardableResult
    func playMorse(_ text: String, loops: Bool) -> Bool {
        UserDefaults.standard.set(text, forKey: DefaultsKey.appleLogoMorseText)
        UserDefaults.standard.set(loops, forKey: DefaultsKey.appleLogoMorseLoops)
        let started = controller?.playMorse(text, loops: loops) ?? false
        refresh()
        return started
    }

    func setMorseLoops(_ loops: Bool) {
        UserDefaults.standard.set(loops, forKey: DefaultsKey.appleLogoMorseLoops)
        controller?.setMorseLoops(loops)
        refresh()
    }

    func stopMorse() {
        controller?.stopMorse()
        refresh()
    }

    func openSoundPermissionSettings() {
        Permissions.shared.openAudioCaptureSettings()
    }

    /// The Sound effect could not start; the controller dropped it.
    private func soundFailed(_ error: Error) {
        UserDefaults.standard.set(LogoEffect.none.rawValue, forKey: DefaultsKey.appleLogoEffect)
        if case .cannotListen = error as? SoundError { soundNeedsPermission = true }
        lastError = error.localizedDescription
        refresh()
    }

    // MARK: - Sleep and wake

    /// Effects pause while the display or the Mac sleeps, or the built-in
    /// display goes away, and pick up again when it is back.
    private func observeDisplay() {
        let workspace = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.screensDidSleepNotification, NSWorkspace.willSleepNotification] {
            observers.append(workspace.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.displayDidSleep() }
            })
        }
        for name in [NSWorkspace.screensDidWakeNotification, NSWorkspace.didWakeNotification] {
            observers.append(workspace.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.scheduleWake() }
            })
        }
        wasBuiltInDisplayAwake = reader.isDisplayAwake()
        observers.append(NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.screensDidChange() }
        })
    }

    private func screensDidChange() {
        guard let controller, let isAwake = reader.isDisplayAwake() else { return }
        defer { wasBuiltInDisplayAwake = isAwake }
        guard let wasAwake = wasBuiltInDisplayAwake, wasAwake != isAwake else { return }
        if !isAwake {
            displayDidSleep()
            scheduleWake()
        } else if controller.animator?.isPlaying != true {
            scheduleWake()
        }
    }

    private func displayDidSleep() {
        controller?.displayDidSleep()
        wasBuiltInDisplayAwake = false
    }

    /// A system wake posts more than one notification, and corebrightnessd
    /// relights the logo itself first, so a wake is handled once, a second later.
    private func scheduleWake() {
        controller?.scheduleWake(after: 1) { [weak self] in
            guard let self else { return }
            wasBuiltInDisplayAwake = reader.isDisplayAwake()
            refresh()
        }
    }
}
