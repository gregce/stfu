# 2026-05-10 STFU Menu Bar Implementation

This branch builds on the open hardening PR and adds a second macOS surface for STFU.

## What Changed

- Added `stfu-menubar`, a SwiftUI `MenuBarExtra` executable that shares `STFULib`.
- Added `STFU Menu.app`, an `LSUIElement` bundle that appears only in the menu bar and uses the bundled STFU icon as its menu bar glyph.
- Reused the full app scanner and actions so menu rows can focus tabs/apps, close noisy tabs, quit noisy apps after confirmation, open Accessibility settings, and STFU all closable sources.
- Kept automatic refreshes quiet so the menu bar item does not visibly flutter while the background scanner runs.
- Updated packaging, local install shortcuts, verification checks, README, and the scenario test plan for the second app bundle.

## Validation

- `swift test`
- `swift build -c release`
- `scripts/verify.sh`
