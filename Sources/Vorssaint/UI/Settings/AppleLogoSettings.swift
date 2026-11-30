// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import SwiftUI

/// The Apple Logo card on the Energy page: the logo's switch, brightness,
/// effect, battery and charging, Morse code, and the keyboard backlight.
struct AppleLogoCard: View {
    @ObservedObject private var l10n = L10n.shared
    @ObservedObject private var logo = AppleLogoService.shared
    @ObservedObject private var brightness = BrightnessService.shared
    @AppStorage(DefaultsKey.appleLogoMorseText) private var morseText = "SOS"
    @AppStorage(DefaultsKey.appleLogoMorseLoops) private var morseLoops = false
    @State private var sliderValue: Double = 1

    private var strings: AppleLogoStrings { AppleLogoStrings.localized(l10n.language) }

    var body: some View {
        SettingsCard(title: strings.title) {
            if AppleLogoService.isHardwareSupported {
                logoControls
            } else {
                SettingsRow(symbol: "apple.logo", title: strings.title, caption: strings.unsupported) {
                    EmptyView()
                }
            }
            Divider()
            keyboardRow
            Text(strings.credit)
                .font(.caption2)
                .foregroundStyle(.tertiary)
        }
        .onAppear {
            logo.refresh()
            sliderValue = logo.brightness
            brightness.refreshKeyboardLight()
        }
        .onChange(of: logo.brightness) { _, value in sliderValue = value }
    }

    @ViewBuilder private var logoControls: some View {
        SettingsRow(symbol: "apple.logo", title: strings.logoSwitch, caption: strings.sectionCaption) {
            Toggle(strings.logoSwitch, isOn: Binding(get: { logo.isOn }, set: { logo.setOn($0) }))
                .labelsHidden()
        }
        if let error = logo.lastError {
            Text(error)
                .font(.caption)
                .foregroundStyle(.orange)
                .padding(.leading, settingsRowTextInset)
        }
        if !logo.canControlDirectly {
            Text(strings.passwordNote)
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding(.leading, settingsRowTextInset)
        } else {
            directControls
        }
    }

    @ViewBuilder private var directControls: some View {
        SettingsRow(symbol: "sun.max", title: strings.brightness,
                    caption: logo.followsBattery ? strings.batteryCaption : strings.brightnessCaption) {
            Slider(value: $sliderValue, in: 0...1) { editing in
                if !editing { logo.setBrightness(sliderValue) }
            }
            .frame(width: 180)
            .disabled(logo.followsBattery || !logo.isOn)
            .onChange(of: sliderValue) { _, value in
                if abs(value - logo.brightness) > 0.001 { logo.setBrightness(value) }
            }
        }

        SettingsRow(symbol: "waveform.path", title: strings.effect,
                    caption: logo.effect == .sound ? strings.soundCaption : nil) {
            Picker(strings.effect, selection: Binding(get: { logo.effect }, set: { logo.setEffect($0) })) {
                ForEach(LogoEffect.allCases.filter { $0 != .sound || logo.canFollowSound }, id: \.self) {
                    Text(strings.title(for: $0)).tag($0)
                }
            }
            .labelsHidden()
            .fixedSize()
            .disabled(!logo.isOn || logo.morse != nil)
        }
        if logo.soundNeedsPermission {
            HStack {
                Text(strings.soundPermission).font(.caption).foregroundStyle(.secondary)
                Button(strings.openSettings) { logo.openSoundPermissionSettings() }
                    .controlSize(.small)
            }
            .padding(.leading, settingsRowTextInset)
        }

        SettingsRow(symbol: "battery.75percent", title: strings.battery, caption: strings.batteryCaption) {
            Toggle(strings.battery, isOn: Binding(get: { logo.followsBattery },
                                                  set: { logo.setFollowsBattery($0) }))
                .labelsHidden()
        }
        SettingsRow(symbol: "bolt.fill", title: strings.charging, caption: strings.chargingCaption) {
            Toggle(strings.charging, isOn: Binding(get: { logo.breathesWhileCharging },
                                                   set: { logo.setBreathesWhileCharging($0) }))
                .labelsHidden()
        }

        SettingsRow(symbol: "ellipsis.message", title: strings.morse, caption: nil) {
            HStack(spacing: 8) {
                TextField(strings.morsePlaceholder, text: $morseText)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 150)
                    .onSubmit { logo.playMorse(morseText, loops: morseLoops) }
                Toggle(strings.morseLoop, isOn: $morseLoops)
                    .toggleStyle(.checkbox)
                    .onChange(of: morseLoops) { _, loops in logo.setMorseLoops(loops) }
                if logo.morse != nil {
                    Button(strings.morseStop) { logo.stopMorse() }
                } else {
                    Button(strings.morsePlay) { logo.playMorse(morseText, loops: morseLoops) }
                        .disabled(morseText.trimmingCharacters(in: .whitespaces).isEmpty || !logo.isOn)
                }
            }
        }
    }

    @ViewBuilder private var keyboardRow: some View {
        if BrightnessService.keyboardLightIsSupported, brightness.keyboardLightEnabled != nil {
            SettingsRow(symbol: "light.max", title: strings.keyboard, caption: strings.keyboardCaption) {
                Toggle(strings.keyboard, isOn: Binding(
                    get: { brightness.keyboardLightEnabled ?? false },
                    set: { brightness.setKeyboardLightEnabled($0) }))
                    .labelsHidden()
            }
        } else {
            SettingsRow(symbol: "light.max", title: strings.keyboard, caption: strings.keyboardUnsupported) {
                EmptyView()
            }
        }
    }
}
