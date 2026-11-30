# Trimmed, no-telemetry build

This branch (`trimmed-no-telemetry`) is a personal build of Vorssaint 3.4.4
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

## Build

```sh
./build.sh            # release build into build/stage/Vorssaint.app
./build.sh --install  # also installs into /Applications
```

The test target (`./build.sh --test`) was not updated and does not build:
many of its sources and tests cover the removed features.
