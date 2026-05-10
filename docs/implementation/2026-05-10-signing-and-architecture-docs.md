# 2026-05-10 Signing And Architecture Docs

This commit adds the PR-facing documentation needed to review and maintain the menu bar follow-up.

## What Changed

- Added `docs/AS-BUILT-ARCHITECTURE.md` to describe the current CLI, full app, menu bar app, shared library, packaging, and permission model.
- Added `docs/signing/README.md` as the Hamel signing runbook for local dev, release candidates, notarization, and Accessibility troubleshooting.
- Documented the ad-hoc signing failure mode where macOS Accessibility grants become stale after a rebuild because TCC stores the old code hash.

## Validation

- Documentation-only change.
- Verified the docs match the current SwiftPM targets, bundle IDs, package script variables, and app payload.
