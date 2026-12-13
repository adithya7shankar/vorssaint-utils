// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import SwiftUI

/// The menu panel's Displays section: each display's brightness, power and
/// monitor speakers, Night Shift and True Tone, each display's resolution as
/// System Settings shows it, its refresh rate, and saved setups. Everything
/// else is in Settings.
struct DisplayControlSection: View {
    @ObservedObject private var service = DisplayControlService.shared
    @ObservedObject private var colors = SystemColorService.shared
    @ObservedObject private var features = FeatureRuntime.shared
    @AppStorage(DefaultsKey.brightnessControlEnabled) private var brightnessEnabled = false
    var collapsible = true

    private let strings = DisplayControlStrings.shared

    var body: some View {
        PanelSection(.displayControl, title: strings.title, collapsible: collapsible) {
            VStack(alignment: .leading, spacing: 10) {
                // Brightness lives here rather than in a section of its own.
                if AppFeature.brightness.isAvailable, brightnessEnabled {
                    BrightnessPanelContent()
                }
                if colors.nightShiftAvailable || colors.trueToneAvailable {
                    VStack(alignment: .leading, spacing: 8) {
                        if colors.nightShiftAvailable {
                            toggle(strings.nightShift, symbol: "moon.circle",
                                   isOn: Binding(get: { colors.nightShiftEnabled }, set: { colors.setNightShift($0) }))
                        }
                        if colors.trueToneAvailable {
                            toggle(strings.trueTone, symbol: "sun.haze",
                                   isOn: Binding(get: { colors.trueToneEnabled }, set: { colors.setTrueTone($0) }))
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .panelCard()
                }
                ForEach(service.displays) { display in
                    displayCard(display)
                }
                if !service.presets.isEmpty {
                    HStack(spacing: 8) {
                        Image(systemName: "rectangle.on.rectangle")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                            .frame(width: 16)
                        Text(strings.presets)
                            .font(.system(size: 11.5, weight: .medium))
                        Spacer(minLength: 0)
                        Menu(strings.applyPreset) {
                            ForEach(service.presets) { preset in
                                Button(preset.name) { service.applyPreset(preset) }
                            }
                        }
                        .menuStyle(.borderlessButton)
                        .controlSize(.small)
                        .fixedSize()
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .panelCard()
                }
                if let error = service.lastError {
                    Text(error)
                        .font(.system(size: 9.5))
                        .foregroundStyle(.orange)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .onAppear { service.refresh() }
        }
    }

    private func displayCard(_ display: ControlledDisplay) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: display.isBuiltIn ? "laptopcomputer" : "display")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .frame(width: 16)
                Text(display.name)
                    .font(.system(size: 11.5, weight: .medium))
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer(minLength: 4)
                // A mode switch takes a moment while the display retimes.
                if service.busy.contains(display.id) {
                    ProgressView()
                        .controlSize(.mini)
                        .transition(.opacity)
                }
                if display.refreshChoices.count > 1 {
                    Menu(display.current?.refreshLabel ?? "—") {
                        ForEach(display.refreshChoices) { mode in
                            Button {
                                service.setMode(mode, on: display.id)
                            } label: {
                                if mode.id == display.current?.id {
                                    Label(mode.refreshLabel, systemImage: "checkmark")
                                } else {
                                    Text(mode.refreshLabel)
                                }
                            }
                        }
                    }
                    .menuStyle(.borderlessButton)
                    .controlSize(.small)
                    .fixedSize()
                    .disabled(service.busy.contains(display.id))
                }
            }
            DisplayResolutionTiles(display: display, compact: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .panelCard()
        .animation(.easeOut(duration: 0.15), value: service.busy.contains(display.id))
    }

    private func toggle(_ title: String, symbol: String, isOn: Binding<Bool>) -> some View {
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

