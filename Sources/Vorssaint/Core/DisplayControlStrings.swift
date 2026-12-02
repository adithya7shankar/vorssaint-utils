// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

/// Text for the Displays feature. English only for now: every language
/// falls back to it.
struct DisplayControlStrings {
    static let shared = DisplayControlStrings()

    let title = "Displays"
    let hubDescription = "Sharp HiDPI resolutions, refresh rate, rotation, HDR, monitor inputs, Night Shift and True Tone, picture adjustment and saved setups"
    let pageCaption = "Resolutions include the sharp HiDPI sizes macOS hides. Brightness, monitor volume and switching displays off stay under Brightness."
    let builtInDisplay = "Built-in Display"
    let externalDisplay = "External Display"

    let nightShift = "Night Shift"
    let nightShiftCaption = "Warmer colours, using the schedule and strength from System Settings."
    let trueTone = "True Tone"
    let trueToneCaption = "Adapts colours to the light around you. Unavailable while the lid is closed."

    let resolution = "Resolution"
    let resolutionCaption = "HiDPI sizes are sharp; the others are scaled."
    let hiDPITag = "HiDPI"
    let lowResolutionTag = "Low resolution"
    let largerText = "Larger Text"
    let moreSpace = "More Space"
    let defaultSize = "Default"
    let looksLikeFormat = "Looks like %@"
    let showAllResolutions = "Show all resolutions"
    let nativeTag = "Native"
    let refreshRate = "Refresh rate"
    let rotation = "Rotation"
    let rotationStandard = "Standard"
    let hdr = "HDR"
    let hdrCaption = "Switches the monitor between SDR and HDR."
    let referenceMode = "Reference mode"
    let referenceModeCaption = "The display presets from System Settings."

    let input = "Input"
    let inputCaption = "Switches the monitor's input over DDC, to another computer on HDMI for instance."
    let inputUnknown = "Unknown"
    let switchOffAfterInput = "Switch off here after switching input"
    let switchOffAfterInputCaption = "macOS otherwise keeps the blank screen in the arrangement. Switching it on again under Brightness returns it to this Mac."

    let hiDPIOverride = "Extra HiDPI resolutions"
    let hiDPIOverrideCaption = "Installs a display override so a monitor gets sharp HiDPI sizes. Asks for the administrator password once; replug the monitor if the sizes don't appear."
    let hiDPIStandard = "Add HiDPI sizes"
    let hiDPISmooth = "Add fine scaling steps"
    let hiDPIRemove = "Remove override"
    let hiDPIInstalled = "Override installed"

    let imageAdjustment = "Picture"
    let imageAdjustmentCaption = "Applied on top of the colour profile while Vorssaint runs."
    let contrast = "Contrast"
    let gamma = "Gamma"
    let gain = "Gain"
    let temperature = "Warmth"
    let invert = "Invert colours"
    let reset = "Reset"

    let presets = "Saved setups"
    let presetsCaption = "Resolution, rotation, HDR, reference mode, picture, brightness, Night Shift and True Tone, applied in one click."
    let presetName = "Setup name"
    let savePreset = "Save current"
    let applyPreset = "Apply"
    let deletePreset = "Delete"
    let noPresets = "No saved setups yet."

    let modeFailed = "macOS did not accept that display mode."
    let rotationFailed = "macOS did not rotate the display."
    let inputFailed = "The monitor did not take the input change."
    let noNativeSize = "Vorssaint could not find this monitor's native resolution."
    let credit = "Display controls adapted from Crisp by Didrik Galteland (MIT)."

    func rotationLabel(_ degrees: Int) -> String {
        degrees == 0 ? rotationStandard : "\(degrees)°"
    }
}
