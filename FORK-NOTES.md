# Trimmed, no-telemetry build

This branch (`trimmed-no-telemetry`) is a personal build of Vorssaint 3.4.6
with everything that contacts Vorssaint's servers or GitHub on its own taken
out, plus a few large features removed to keep the app small.

## Removed

**Network connections to Vorssaint and GitHub**

- Feedback form (posted to `screenshots.vorssaint.com/v1/feedback`), its
  window, menu panel button, Settings card and Command Bar commands.
- Temporary screenshot links (uploads to `screenshots.vorssaint.com`), the
  upload shortcut, the share-link UI in the quick preview and editor, and the
  "Temporary links" section in Settings.
- Self-update: update checks and downloads from the GitHub Releases API, the
  update banner, the Updates section in About, the "Check for Updates" menu
  item and the update preview window.
- The AI price list fetched from `raw.githubusercontent.com` (went with the
  AI agents feature below).
- Social and donation links (website, Discord, X, Buy Me a Coffee) and the
  Support page.

**Features**

- Dynamic Island / notch (all of it: music, lyrics and cover lookups, calendar,
  notifications, timer, downloads, mascot, AI agents usage, lock screen,
  Claude/Codex account limits).
- Screen recorder, its editor, presets and share links, plus the media tools'
  "edit video" button that opened the recorder editor.
- Fan control and its privileged helper daemon (the fan RPM readout in the
  system monitor stays).
- Onboarding, What's New, update highlights and showcase windows. A clean
  install starts with the default feature set and is marked set up.
- Calendar and microphone permissions and entitlements, which only those
  features used.

## Still makes network requests (only when you use the feature)

- App Updates (Homebrew cask API, iTunes lookup, apps' own Sparkle feeds).
- Homebrew actions and its analytics *read* API (download counts).
- Network speed test (`speed.cloudflare.com`).
- Radial menu link slices load the linked site's favicon.

## Added: Apple Logo

For the MacBook Pro with PROLED XDR Display (Energy page and the menu panel;
install it from Features). Ported from [LogoLight](https://github.com/Ark0N/LogoLight)
by Ark0N (MIT, see `Sources/Vorssaint/Services/AppleLogo/LICENSE-LogoLight.txt`).

- Turn the lid's glowing logo off and on with a fade, and set its brightness.
- Breathe, Pulse, Heartbeat and Sound effects (Sound needs System Audio
  Recording Only permission).
- Show the battery charge on the logo, and breathe while charging.
- Flash a Morse code message, once or on a loop.
- A keyboard backlight switch next to it.

It talks to `corebrightnessd` through a private CoreBrightness interface, with
no password. On a Mac where that interface is missing, the on/off switch falls
back to Apple's documented `defaults` command and asks for your password; the
password-free sudoers rule LogoLight can install is never installed here.

## Added: Displays

Display controls ported from [Crisp](https://github.com/didriksg/Crisp) by
Didrik Galteland (MIT, see `Sources/Vorssaint/Services/DisplayControl/LICENSE-Crisp.txt`).
They are on the Energy page and in the menu panel. This build installs the
feature by default (and once over an existing setup that had it off); it can
still be uninstalled from Features.

- Resolution, including the sharp HiDPI sizes macOS keeps out of its own list,
  plus refresh rate (variable refresh told apart) and rotation.
- An override file that gives an external monitor extra HiDPI sizes or fine
  16-point scaling steps. It asks for the administrator password once.
- An HDR switch for HDR monitors, and the built-in XDR panel's reference modes.
- Monitor input switching over DDC. Vorssaint can then switch the display off
  on this Mac and switch it back to this Mac's input when it returns.
- Night Shift and True Tone switches.
- Picture adjustment (contrast, gamma, gain, warmth, invert). It is applied on
  top of the colour profile and shares the curve with software dimming.
- Saved setups that apply resolution, rotation, HDR, reference mode, picture,
  brightness, Night Shift and True Tone in one click.

Brightness, monitor volume and switching displays off were already in Vorssaint,
so Crisp's versions were not ported. This build installs Vorssaint's Brightness feature
once alongside Displays and folds it in: while Displays is installed, its
sliders, power buttons, monitor volume and options sit at the top of the
Displays panel section and Settings page, with no Brightness section or sidebar
row of their own. The brightness keys follow the pointer by default (they
adjust the display the cursor is on; needs Accessibility). Neither were virtual displays, arrangement,
`crispctl` or Shortcuts actions. Most monitor features have only been checked
against the built-in display so far.

## Updating from upstream

Upstream lives at `https://github.com/vorssaint/vorssaint-utils` (remote
`upstream`). Merge its `main`; when it touches a removed feature, keep the
removal. 3.4.6 came in this way. Two things from that merge to know:

- `Services/Notch/NotchAppFullscreen.swift` is kept on its own: the app
  switcher uses it to notice a fullscreen game. It has no island code.
- New upstream additions that only served removed features (Cursor agent usage,
  calendar permission reader, island resting glass, recorder audio on quit)
  were left out.

## Build

```sh
./build.sh            # release build into build/stage/Vorssaint.app
./build.sh --install  # also installs into /Applications
```

The test target (`./build.sh --test`) was not updated and does not build:
many of its sources and tests cover the removed features.
