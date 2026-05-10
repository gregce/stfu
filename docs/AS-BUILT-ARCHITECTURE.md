# STFU As-Built Architecture

This document describes the current STFU implementation after the library split and menu bar app work.

## Product Surfaces

STFU ships three user-facing surfaces from one Swift package:

- `stfu`: command line executable and full app executable.
- `STFU.app`: regular Dock/window app installed into `/Applications`.
- `STFU Menu.app`: menu-bar-only app installed into `/Applications`, backed by the `stfu-menubar` executable.

The installer also adds `/usr/local/bin/stfu`, a wrapper that executes `/Applications/STFU.app/Contents/MacOS/stfu`.

## Swift Package Layout

`Package.swift` defines:

- `STFULib`: shared implementation target.
- `stfu`: executable target for CLI and full app launch.
- `STFUMenuBar`: executable target for the menu bar app.
- `STFULibTests`: focused pure behavior tests.

The executable entry points are intentionally thin:

- `Sources/stfu/main.swift` imports `STFULib` and calls `runSTFU()`.
- `Sources/STFUMenuBar/main.swift` imports `STFULib` and hosts `STFUMenuBarScene`.

## Shared Library Modules

`Sources/STFULib/Core.swift` contains CoreAudio process discovery, CLI option parsing, process naming, shell command helpers, and AppleScript string escaping.

`Sources/STFULib/SafariSupport.swift` contains Safari tab matching and close/focus support.

`Sources/STFULib/ChromiumSupport.swift` contains Chromium-family app detection, Accessibility traversal, audible tab matching, focus/close behavior, Accessibility permission checks, and diagnostics.

`Sources/STFULib/AppUI.swift` contains the full AppKit window app, shared offender model, scan orchestration, focus/close helpers, and close-all behavior.

`Sources/STFULib/MenuBarUI.swift` contains the SwiftUI `MenuBarExtra` surface, menu bar model, panel UI, inline confirmations, icon loading, pointer hover behavior, and quiet automatic refresh.

`Sources/STFULib/Run.swift` decides whether `stfu` should launch the full app or run the CLI:

- If invoked as an `.app` with no terminal stdout, it starts the full AppKit app.
- Otherwise it parses CLI flags and performs command-line actions.

## Audio Detection Flow

STFU reads CoreAudio process objects from `kAudioHardwarePropertyProcessObjectList`.

For each running output process it collects:

- CoreAudio object ID.
- PID.
- bundle ID where CoreAudio exposes one.
- display/process name.

The app then classifies each source:

- Safari-related WebContent processes are mapped to Safari tab metadata.
- Chromium-family helper processes are traced back to a browser app by bundle ID and process ancestry.
- Other sources are represented as app-level audio producers.

The shared `SoundOffender` value is a Sendable snapshot. It avoids storing AppKit or Accessibility handles in scan results. Browser and Accessibility handles are resolved again at action time.

## Browser Tab Handling

Safari tab detection uses Safari/WebContent PID relationships and AppleScript.

Chromium-family tab detection uses Accessibility:

- STFU finds running browser windows.
- It traverses visible Accessibility children.
- It identifies tab elements with audible indicators such as "Audio playing", "Mute tab", or speaker labels.
- It keeps tab title, label, tab index, app PID, app name, and bundle ID in the offender snapshot.

When focusing or closing a Chromium tab, STFU re-resolves the tab from the current browser Accessibility tree. If it cannot select the intended tab, it fails closed and leaves browser tabs untouched.

## Full App Surface

`STFU.app` is a regular AppKit app:

- Activation policy: regular.
- Main window: `SetupAppDelegate`.
- Visual header: `STFUPulpHeroView`.
- Source list: `NSTableView`.
- Actions: refresh, go to tab/app, close tab, quit app, open settings, and close all.

The full app scans on a background queue and applies results on the main actor with a generation guard. This keeps the UI responsive and prevents stale scans from overwriting newer results.

App quits and close-all actions show AppKit confirmation alerts because they can close tabs or quit processes.

## Menu Bar Surface

`STFU Menu.app` is a separate app bundle:

- Executable: `stfu-menubar`.
- Bundle ID: `dev.hamel.stfu.menubar` by default.
- `LSUIElement=true`, so it appears only in the menu bar and not in the Dock.
- Menu bar glyph: bundled `stfu-icon.png`, with a red dot overlay while sources are active.
- Fallback glyph: SF Symbol status image when the icon resource is unavailable.

The menu bar panel uses SwiftUI `MenuBarExtra` with `.window` style. It shows:

- Current source count.
- Last update time.
- Accessibility warning card when needed.
- Scrollable source rows.
- Row actions for focus and close/settings.
- Inline confirmation card for app quits and STFU Everything.
- Footer actions for refresh, opening the full app, and quitting the menu app.

Automatic refreshes are quiet: they update results without toggling the visible scanning state. Manual refresh and first launch can still show scanning feedback.

## Permission Model

STFU relies on macOS Accessibility for Chromium-family browser tab inspection.

Each app bundle has its own TCC identity:

- `STFU.app`: `dev.hamel.stfu`.
- `STFU Menu.app`: `dev.hamel.stfu.menubar`.
- CLI wrapper: runs the installed full app executable, so it uses the `STFU.app` identity.

Users may need to grant Accessibility separately to the full app and menu bar app.

Ad-hoc local builds are fragile for Accessibility because macOS stores grants against a code requirement. For ad-hoc signatures, that requirement is effectively a code hash, which changes on rebuild. Stable signing fixes this.

## Packaging

`scripts/package.sh` builds release binaries, assembles payloads, signs app bundles, creates a deterministic pkg, and creates a DMG.

The package payload contains:

- `/Applications/STFU.app`
- `/Applications/STFU Menu.app`
- `/usr/local/bin/stfu`

Important packaging variables:

- `VERSION`: artifact and bundle version.
- `IDENTIFIER`: default app identifier prefix, currently `dev.hamel.stfu`.
- `APP_BUNDLE_ID`: full app bundle ID override.
- `MENU_BUNDLE_ID`: menu app bundle ID override.
- `APP_SIGN_IDENTITY`: signs app bundles.
- `SIGN_IDENTITY`: signs the installer package.
- `DMG_SIGN_IDENTITY`: signs the DMG.
- `NOTARY_PROFILE`: notarizes and staples the DMG.

`scripts/verify.sh` runs tests, rebuilds or verifies artifacts, checks DMG integrity, checks package payload shape, prints checksums, and runs advisory or strict Gatekeeper checks.

## Release Path

The local release path is:

```sh
VERSION=0.1.0 just release
```

For a signed release candidate, set signing variables and strict verification:

```sh
APP_SIGN_IDENTITY="Developer ID Application: Hamel ..." \
SIGN_IDENTITY="Developer ID Installer: Hamel ..." \
DMG_SIGN_IDENTITY="Developer ID Application: Hamel ..." \
NOTARY_PROFILE="stfu-notary" \
STRICT_SIGNING=1 \
VERSION=0.1.0 \
just release
```

The GitHub Actions workflow builds and uploads CI artifacts. It does not mutate GitHub Releases.

## Test Strategy

Automated tests focus on pure behavior:

- Option parsing.
- AppleScript escaping.
- Tab title cleanup.
- Audible indicator matching.
- bundle/helper matching.
- close identity contract.
- menu bar status text and action labels.

Manual tests remain required for real browser/CoreAudio/Accessibility behavior because STFU depends on actual macOS windows, audio processes, and TCC grants.

Use `TEST_PLAN.md` for scenario testing.
