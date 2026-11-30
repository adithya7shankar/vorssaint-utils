// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import SwiftUI

/// The menu panel's Apple Logo section: the logo's switch, brightness and
/// effect, and the keyboard backlight. Everything else is in Settings.
struct AppleLogoSection: View {
    @ObservedObject private var l10n = L10n.shared
    @ObservedObject private var logo = AppleLogoService.shared
    @ObservedObject private var brightness = BrightnessService.shared
    @State private var sliderValue: Double = 1
    var collapsible = true

    private var strings: AppleLogoStrings { AppleLogoStrings.localized(l10n.language) }

    var body: some View {
        PanelSection(.appleLogo, title: strings.title, collapsible: collapsible) {
            VStack(alignment: .leading, spacing: 10) {
                if AppleLogoService.isHardwareSupported {
                    toggleRow(strings.logoSwitch, symbol: "apple.logo",
                              isOn: Binding(get: { logo.isOn }, set: { logo.setOn($0) }))
                    if logo.canControlDirectly {
                        HStack(spacing: 8) {
                            Image(systemName: "sun.min")
                                .font(.system(size: 10))
                                .foregroundStyle(.secondary)
                            Slider(value: $sliderValue, in: 0...1)
                                .controlSize(.small)
                                .disabled(logo.followsBattery || !logo.isOn)
                                .onChange(of: sliderValue) { _, value in
                                    if abs(value - logo.brightness) > 0.001 { logo.setBrightness(value) }
                                }
                            Image(systemName: "sun.max")
                                .font(.system(size: 10))
                                .foregroundStyle(.secondary)
                        }
                        HStack(spacing: 8) {
                            Image(systemName: "waveform.path")
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                                .frame(width: 16)
                            Text(strings.effect)
                                .font(.system(size: 11.5, weight: .medium))
                            Spacer(minLength: 0)
                            // A pop-up rather than segments: five segments are
                            // wider than the panel and push the whole card out.
                            Picker(strings.effect, selection: Binding(get: { logo.effect },
                                                                     set: { logo.setEffect($0) })) {
                                ForEach(LogoEffect.allCases.filter { $0 != .sound || logo.canFollowSound },
                                        id: \.self) {
                                    Text(strings.title(for: $0)).tag($0)
                                }
                            }
                            .pickerStyle(.menu)
                            .labelsHidden()
                            .controlSize(.small)
                            .fixedSize()
                            .disabled(!logo.isOn || logo.morse != nil)
                        }
                    }
                    if let error = logo.lastError {
                        Text(error)
                            .font(.system(size: 9.5))
                            .foregroundStyle(.orange)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                } else {
                    Text(strings.unsupported)
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                }
                if brightness.keyboardLightEnabled != nil {
                    Divider()
                    toggleRow(strings.keyboard, symbol: "light.max",
                              isOn: Binding(get: { brightness.keyboardLightEnabled ?? false },
                                            set: { brightness.setKeyboardLightEnabled($0) }))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .panelCard()
            .onAppear {
                logo.refresh()
                sliderValue = logo.brightness
                brightness.refreshKeyboardLight()
            }
            .onChange(of: logo.brightness) { _, value in sliderValue = value }
        }
    }

    private func toggleRow(_ title: String, symbol: String, isOn: Binding<Bool>) -> some View {
        HStack(spacing: 8) {
            Image(systemName: symbol)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .frame(width: 16)
            Text(title)
                .font(.system(size: 11.5, weight: .medium))
            Spacer(minLength: 0)
            Toggle(title, isOn: isOn)
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.mini)
        }
    }
}
