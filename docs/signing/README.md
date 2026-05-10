# STFU Signing README For Hamel

This is the Hamel-specific signing runbook for STFU local builds, release candidates, and Accessibility troubleshooting.

## Why Signing Matters

STFU needs macOS Accessibility permission to inspect Chromium-family browser tab strips. macOS grants that permission through TCC using the app's code requirement.

For Developer ID or Apple Development signed apps, the requirement is stable across rebuilds.

For ad-hoc signed apps, the requirement is effectively the binary `cdhash`. Every rebuild changes that hash, so Accessibility can appear enabled in System Settings while `AXIsProcessTrusted()` returns false for the current binary.

That failure mode looks like this:

- System Settings shows `STFU` or `STFU Menu` toggled on.
- The app still says `Accessibility needed`.
- `stfu --doctor` says Accessibility is not granted.
- `codesign -dr - /Applications/STFU.app` prints a `cdhash H"..."` requirement.

## Bundle IDs

Default bundle identifiers:

- Full app: `dev.hamel.stfu`
- Menu bar app: `dev.hamel.stfu.menubar`
- Installer package: `dev.hamel.stfu.installer`

The menu bar app is a separate app bundle, so it needs its own Accessibility grant.

## Find Available Signing Identities

```sh
security find-identity -v -p codesigning
```

For local permission-sensitive testing, prefer an `Apple Development` identity.

For public distribution, use:

- `Developer ID Application: ...`
- `Developer ID Installer: ...`

## Local Signed Build

Use this when testing Accessibility flows locally:

```sh
APP_SIGN_IDENTITY="Apple Development: Hamel ..." \
VERSION=0.1.0 \
just install-local
```

Then launch both apps from `/Applications`:

```sh
open /Applications/STFU.app
open "/Applications/STFU Menu.app"
```

Grant Accessibility to each surface in:

```text
System Settings > Privacy & Security > Accessibility
```

Run:

```sh
/usr/local/bin/stfu --doctor
```

Expected:

- CoreAudio process detection works.
- Accessibility permission is granted.
- Chrome Accessibility inspection works when Chrome is running.

## Release Candidate Build

Use Developer ID signing for release candidates:

```sh
APP_SIGN_IDENTITY="Developer ID Application: Hamel ... (TEAMID)" \
SIGN_IDENTITY="Developer ID Installer: Hamel ... (TEAMID)" \
DMG_SIGN_IDENTITY="Developer ID Application: Hamel ... (TEAMID)" \
NOTARY_PROFILE="stfu-notary" \
STRICT_SIGNING=1 \
VERSION=0.1.0 \
scripts/verify.sh
```

`scripts/verify.sh` rebuilds by default, runs unit tests, packages both apps, verifies the DMG/pkg, and fails strict signing checks when `STRICT_SIGNING=1`.

## Release Build

The local release script is the authoritative release path:

```sh
APP_SIGN_IDENTITY="Developer ID Application: Hamel ... (TEAMID)" \
SIGN_IDENTITY="Developer ID Installer: Hamel ... (TEAMID)" \
DMG_SIGN_IDENTITY="Developer ID Application: Hamel ... (TEAMID)" \
NOTARY_PROFILE="stfu-notary" \
STRICT_SIGNING=1 \
VERSION=0.1.0 \
just release
```

Do not replace an existing tag unless that release is intentionally being replaced:

```sh
FORCE=1 VERSION=0.1.0 just release
```

## Notary Profile

Create a notarytool profile once on the release machine:

```sh
xcrun notarytool store-credentials stfu-notary \
  --apple-id "APPLE_ID_EMAIL" \
  --team-id "TEAMID" \
  --password "APP_SPECIFIC_PASSWORD"
```

The package script uses:

```sh
xcrun notarytool submit "$DMG_PATH" --keychain-profile "$NOTARY_PROFILE" --wait
xcrun stapler staple "$DMG_PATH"
```

## Inspect A Built App

Check the full app:

```sh
codesign -dv --verbose=4 /Applications/STFU.app 2>&1
codesign -dr - /Applications/STFU.app 2>&1
spctl -a -vv /Applications/STFU.app
```

Check the menu bar app:

```sh
codesign -dv --verbose=4 "/Applications/STFU Menu.app" 2>&1
codesign -dr - "/Applications/STFU Menu.app" 2>&1
spctl -a -vv "/Applications/STFU Menu.app"
```

For a healthy signed build:

- `Signature` should not be `adhoc`.
- `TeamIdentifier` should be set.
- The designated requirement should not be only `cdhash H"..."`.

## Accessibility Troubleshooting

If the app says Accessibility is needed even though System Settings shows it enabled:

1. Confirm you are launching `/Applications/STFU.app` or `/Applications/STFU Menu.app`, not a copied build payload.
2. Quit the relevant app.
3. Remove the old Accessibility row if macOS allows it, or toggle it off and on.
4. Relaunch the app from `/Applications`.
5. Run `/usr/local/bin/stfu --doctor`.

For local ad-hoc builds, toggling may be needed after every rebuild. Prefer the local signed build flow above.

Reset the full app grant:

```sh
tccutil reset Accessibility dev.hamel.stfu
```

Reset the menu bar app grant:

```sh
tccutil reset Accessibility dev.hamel.stfu.menubar
```

After resetting, relaunch the app and grant Accessibility again.

## Current Packaging Behavior

`scripts/package.sh` defaults to ad-hoc app signing:

```sh
APP_SIGN_IDENTITY="${APP_SIGN_IDENTITY:--}"
```

That default is useful for quick local artifacts but is not stable for repeated Accessibility testing. Set `APP_SIGN_IDENTITY` whenever testing browser tab detection or preparing a release candidate.

Package signing is separate:

- `APP_SIGN_IDENTITY` signs `.app` bundles.
- `SIGN_IDENTITY` signs the `.pkg`.
- `DMG_SIGN_IDENTITY` signs the `.dmg`.

Accessibility trust depends on the app bundle signature, not the pkg signature.
