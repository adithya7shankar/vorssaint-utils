// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

/// Text for the Apple Logo feature. English only for now: every language
/// falls back to it.
struct AppleLogoStrings {
    let title = "Apple Logo"
    let hubDescription = "Turn the glowing Apple logo on the lid off or dim it, with effects, a battery gauge and Morse code"
    let sectionCaption = "The illuminated logo on the back of the lid. Its on/off setting is kept by macOS for every account."
    let unsupported = "This Mac has no illuminated Apple logo."
    let logoSwitch = "Logo light"
    let brightness = "Brightness"
    let brightnessCaption = "Your display's brightness no longer changes the logo; it still adapts to the light around you."
    let effect = "Effect"
    let none = "None"
    let breathe = "Breathe"
    let pulse = "Pulse"
    let heartbeat = "Heartbeat"
    let sound = "Sound"
    let soundCaption = "The logo glows with whatever your Mac plays. Nothing is recorded."
    let soundPermission = "Allow Vorssaint under System Audio Recording Only to follow the sound."
    let openSettings = "Open System Settings"
    let battery = "Show battery charge"
    let batteryCaption = "Full brightness when the battery is full, dimming as it runs down."
    let charging = "Breathe while charging"
    let chargingCaption = "Like the old MacBook sleep light, then back to your effect."
    let morse = "Morse code"
    let morsePlaceholder = "Message"
    let morsePlay = "Play"
    let morseStop = "Stop"
    let morseLoop = "Loop"
    let keyboard = "Keyboard backlight"
    let keyboardCaption = "Turn the keyboard's backlight off or back on."
    let keyboardUnsupported = "This Mac's keyboard backlight can't be controlled."
    let passwordNote = "This Mac can't change the logo directly, so each switch asks for your password and brightness and effects are unavailable."
    let credit = "Logo control adapted from LogoLight by Ark0N (MIT)."

    static func localized(_ language: AppLanguage) -> AppleLogoStrings { AppleLogoStrings() }

    func title(for effect: LogoEffect) -> String {
        switch effect {
        case .none: return none
        case .breathe: return breathe
        case .pulse: return pulse
        case .heartbeat: return heartbeat
        case .sound: return sound
        }
    }
}
