// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import SwiftUI

/// The Displays cards on the Energy page: Night Shift and True Tone, one
/// card per display, and saved setups.
struct DisplayControlCards: View {
    @ObservedObject private var service = DisplayControlService.shared
    @ObservedObject private var colors = SystemColorService.shared
    @State private var presetName = ""

    private let strings = DisplayControlStrings.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            SettingsCard(title: strings.title) {
                if colors.nightShiftAvailable {
                    SettingsRow(symbol: "moon.circle", title: strings.nightShift, caption: strings.nightShiftCaption) {
                        Toggle(strings.nightShift, isOn: Binding(get: { colors.nightShiftEnabled },
                                                                 set: { colors.setNightShift($0) }))
                            .labelsHidden()
                    }
                }
                if colors.trueToneAvailable {
                    SettingsRow(symbol: "sun.haze", title: strings.trueTone, caption: strings.trueToneCaption) {
                        Toggle(strings.trueTone, isOn: Binding(get: { colors.trueToneEnabled },
                                                               set: { colors.setTrueTone($0) }))
                            .labelsHidden()
                    }
                }
                if let error = service.lastError {
                    Text(error)
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
                Text(strings.pageCaption)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Text(strings.credit)
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
            ForEach(service.displays) { display in
                DisplayCard(display: display)
            }
            presetsCard
        }
        .onAppear { service.refresh(reuseModes: true) }
    }

    private var presetsCard: some View {
        SettingsCard(title: strings.presets) {
            Text(strings.presetsCaption)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if service.presets.isEmpty {
                Text(strings.noPresets)
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            ForEach(service.presets) { preset in
                HStack {
                    Image(systemName: "rectangle.on.rectangle")
                        .foregroundStyle(.secondary)
                        .frame(width: 20)
                    Text(preset.name)
                    Spacer()
                    Button(strings.applyPreset) { service.applyPreset(preset) }
                    Button(role: .destructive) {
                        service.deletePreset(preset)
                    } label: {
                        Image(systemName: "trash")
                    }
                    .buttonStyle(.borderless)
                    .help(strings.deletePreset)
                }
            }
            HStack {
                TextField(strings.presetName, text: $presetName)
                    .textFieldStyle(.roundedBorder)
                    .frame(maxWidth: 240)
                    .onSubmit(save)
                Button(strings.savePreset, action: save)
                    .disabled(presetName.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
    }

    private func save() {
        service.saveCurrentSetup(named: presetName)
        presetName = ""
    }
}

/// One display's resolution, refresh rate, rotation, HDR, reference mode,
/// input, HiDPI override and picture.
private struct DisplayCard: View {
    let display: ControlledDisplay
    @ObservedObject private var service = DisplayControlService.shared
    @AppStorage(DefaultsKey.displayControlSwitchOffAfterInput) private var switchOffAfterInput = true
    @State private var adjustment = ImageAdjustment.neutral
    @State private var showsPicture = false

    private let strings = DisplayControlStrings.shared
    private var busy: Bool { service.busy.contains(display.id) }

    var body: some View {
        SettingsCard(title: display.name) {
            resolutionRow
            if display.refreshChoices.count > 1 { refreshRow }
            if DisplayPrivateAPI.canRotate { rotationRow }
            if display.hdrSupported {
                SettingsRow(symbol: "sparkles.tv", title: strings.hdr, caption: strings.hdrCaption) {
                    Toggle(strings.hdr, isOn: Binding(get: { display.hdrOn },
                                                      set: { service.setHDR($0, on: display.id) }))
                        .labelsHidden()
                }
            }
            if !display.referenceModes.isEmpty { referenceRow }
            if service.inputAvailable(for: display) { inputRows }
            if !display.isBuiltIn { hiDPIRow }
            DisclosureGroup(isExpanded: $showsPicture) {
                pictureControls
            } label: {
                Label(strings.imageAdjustment, systemImage: "camera.filters")
            }
        }
        .onAppear {
            adjustment = display.adjustment
            service.readInput(of: display)
        }
        .onChange(of: display.adjustment) { _, value in adjustment = value }
    }

    // MARK: - Rows

    private var resolutionRow: some View {
        VStack(alignment: .leading, spacing: 10) {
            SettingsRow(symbol: "rectangle.expand.vertical", title: strings.resolution,
                        caption: strings.resolutionCaption) {
                EmptyView()
            }
            DisplayResolutionTiles(display: display)
                .frame(maxWidth: 520)
                .padding(.leading, settingsRowTextInset)
        }
    }

    private var refreshRow: some View {
        SettingsRow(symbol: "speedometer", title: strings.refreshRate, caption: nil) {
            Picker(strings.refreshRate, selection: Binding(
                get: { display.current?.id ?? 0 },
                set: { id in
                    if let mode = display.modes.first(where: { $0.id == id }) { service.setMode(mode, on: display.id) }
                })) {
                ForEach(display.refreshChoices) { mode in
                    Text(mode.refreshLabel).tag(mode.id)
                }
            }
            .labelsHidden()
            .fixedSize()
            .disabled(busy)
        }
    }

    private var rotationRow: some View {
        SettingsRow(symbol: "rotate.right", title: strings.rotation, caption: nil) {
            Picker(strings.rotation, selection: Binding(get: { display.rotation },
                                                        set: { service.setRotation($0, on: display.id) })) {
                ForEach([0, 90, 180, 270], id: \.self) { degrees in
                    Text(strings.rotationLabel(degrees)).tag(degrees)
                }
            }
            .labelsHidden()
            .fixedSize()
            .disabled(busy)
        }
    }

    private var referenceRow: some View {
        SettingsRow(symbol: "slider.horizontal.below.square.filled.and.square", title: strings.referenceMode,
                    caption: strings.referenceModeCaption) {
            Picker(strings.referenceMode, selection: Binding(
                get: { display.activeReferenceMode ?? -1 },
                set: { service.setReferenceMode($0, on: display.id) })) {
                ForEach(display.referenceModes) { mode in
                    Text(mode.name).tag(mode.index)
                }
            }
            .labelsHidden()
            .fixedSize()
        }
    }

    @ViewBuilder private var inputRows: some View {
        let current = service.inputs[display.uuid]
        SettingsRow(symbol: "cable.connector.horizontal", title: strings.input, caption: strings.inputCaption) {
            Menu(current.map(DDCInputSource.name(for:)) ?? strings.inputUnknown) {
                ForEach(DDCInputSource.options(including: current), id: \.self) { value in
                    Button {
                        service.switchInput(of: display, to: value, switchOff: switchOffAfterInput)
                    } label: {
                        if value == current {
                            Label(DDCInputSource.name(for: value), systemImage: "checkmark")
                        } else {
                            Text(DDCInputSource.name(for: value))
                        }
                    }
                }
            }
            .fixedSize()
        }
        SettingsRow(symbol: "power", title: strings.switchOffAfterInput, caption: strings.switchOffAfterInputCaption) {
            Toggle(strings.switchOffAfterInput, isOn: $switchOffAfterInput)
                .labelsHidden()
        }
    }

    private var hiDPIRow: some View {
        SettingsRow(symbol: "textformat.size", title: strings.hiDPIOverride, caption: strings.hiDPIOverrideCaption) {
            if display.hiDPIOverrideInstalled {
                HStack(spacing: 8) {
                    Text(strings.hiDPIInstalled)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Button(strings.hiDPIRemove) { service.removeHiDPI(on: display) }
                }
                .disabled(busy)
            } else {
                Menu(strings.hiDPIStandard) {
                    Button(strings.hiDPIStandard) { service.installHiDPI(.standard, on: display) }
                    Button(strings.hiDPISmooth) { service.installHiDPI(.smooth, on: display) }
                }
                .fixedSize()
                .disabled(busy)
            }
        }
    }

    private var pictureControls: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(strings.imageAdjustmentCaption)
                .font(.caption)
                .foregroundStyle(.secondary)
            slider(strings.contrast, value: $adjustment.contrast)
            slider(strings.gamma, value: $adjustment.gamma)
            slider(strings.gain, value: $adjustment.gain)
            slider(strings.temperature, value: $adjustment.temperature)
            HStack {
                Toggle(strings.invert, isOn: $adjustment.inverted)
                    .toggleStyle(.checkbox)
                Spacer()
                Button(strings.reset) { adjustment = .neutral }
                    .disabled(adjustment.isNeutral)
            }
        }
        .padding(.top, 6)
        .onChange(of: adjustment) { _, value in
            if value != display.adjustment { service.setAdjustment(value, on: display.id) }
        }
    }

    private func slider(_ title: String, value: Binding<Double>) -> some View {
        HStack {
            Text(title).frame(width: 80, alignment: .leading)
            Slider(value: value, in: -100...100, step: 1)
            Text("\(Int(value.wrappedValue))")
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .frame(width: 36, alignment: .trailing)
        }
    }
}
