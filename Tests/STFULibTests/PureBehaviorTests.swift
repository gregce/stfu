import XCTest
@testable import STFULib

final class PureBehaviorTests: XCTestCase {
    func testParseOptionsRecognizesAllNonHelpFlags() {
        let options = parseOptions([
            "--dry-run",
            "--list",
            "--all",
            "--verbose",
            "--bundle-id",
            "com.google.Chrome",
            "--doctor",
            "--request-accessibility"
        ], emitErrors: false)

        XCTAssertEqual(options?.dryRun, true)
        XCTAssertEqual(options?.list, true)
        XCTAssertEqual(options?.all, true)
        XCTAssertEqual(options?.verbose, true)
        XCTAssertEqual(options?.bundleID, "com.google.Chrome")
        XCTAssertEqual(options?.doctor, true)
        XCTAssertEqual(options?.requestAccessibility, true)
    }

    func testParseOptionsRejectsUnknownArgumentsAndMissingBundleValue() {
        XCTAssertNil(parseOptions(["--wat"], emitErrors: false))
        XCTAssertNil(parseOptions(["--bundle-id"], emitErrors: false))
    }

    func testAppleScriptStringEscapesQuotesAndBackslashes() {
        XCTAssertEqual(
            appleScriptString(#"Google "Chrome" \ Audio"#),
            #""Google \"Chrome\" \\ Audio""#
        )
    }

    func testTabTitlePrefersFirstAccessibilityTextPartAndDropsAudioSuffix() {
        XCTAssertEqual(
            tabTitle(from: "Example Video - Audio playing | button | Mute tab"),
            "Example Video"
        )
        XCTAssertEqual(tabTitle(from: "  Standalone title  "), "Standalone title")
        XCTAssertEqual(tabTitle(from: "  |  Speaker  "), "Speaker")
    }

    func testAudibleIndicatorTextMatchesPlayingSignalsButNotMutedState() {
        XCTAssertTrue(isAudibleIndicatorText("Audio playing"))
        XCTAssertTrue(isAudibleIndicatorText("Mute tab"))
        XCTAssertTrue(isAudibleIndicatorText("Speaker"))

        XCTAssertFalse(isAudibleIndicatorText("Unmute site"))
        XCTAssertFalse(isAudibleIndicatorText("Muted"))
        XCTAssertFalse(isAudibleIndicatorText("No media indicator"))
    }

    func testBundleFilterMatchesExactBundleAndHelperPrefixesOnly() {
        XCTAssertTrue(matchesBundleFilter(
            AudioProcess(objectID: 0, pid: 101, bundleID: "com.google.Chrome", name: "Chrome"),
            filter: "com.google.Chrome"
        ))
        XCTAssertTrue(matchesBundleFilter(
            AudioProcess(objectID: 0, pid: 102, bundleID: "com.google.Chrome.helper", name: "Helper"),
            filter: "com.google.Chrome"
        ))

        XCTAssertFalse(matchesBundleFilter(
            AudioProcess(objectID: 0, pid: 103, bundleID: "com.google.ChromeBeta", name: "Chrome Beta"),
            filter: "com.google.Chrome"
        ))
        XCTAssertFalse(matchesBundleFilter(
            AudioProcess(objectID: 0, pid: 104, bundleID: nil, name: "Unknown"),
            filter: "com.google.Chrome"
        ))
    }

    func testChromiumRelatedShortCircuitsForExactBundleAndHelperPrefix() {
        XCTAssertTrue(isChromiumRelated(
            AudioProcess(objectID: 0, pid: 201, bundleID: "com.brave.Browser", name: "Brave"),
            appBundleID: "com.brave.Browser"
        ))
        XCTAssertTrue(isChromiumRelated(
            AudioProcess(objectID: 0, pid: 202, bundleID: "com.brave.Browser.helper", name: "Brave Helper"),
            appBundleID: "com.brave.Browser"
        ))
    }

    func testCloseKeyShapeDocumentsCloseAllIdentityContract() {
        XCTAssertEqual(
            closeKey(for: SoundOffender(name: "Safari tab", detail: "Example", kind: .safariTab(301))),
            "safari:301"
        )
        XCTAssertEqual(
            closeKey(for: SoundOffender(
                name: "Music",
                detail: "App audio source",
                kind: .app(AudioProcess(objectID: 0, pid: 302, bundleID: "com.apple.Music", name: "Music"))
            )),
            "app:302"
        )
        XCTAssertEqual(
            closeKey(for: SoundOffender(
                name: "Google Chrome",
                detail: "Needs Accessibility.",
                kind: .blockedBrowser(appName: "Google Chrome", bundleID: "com.google.Chrome")
            )),
            "blocked:Google Chrome:com.google.Chrome"
        )
        XCTAssertEqual(
            closeKey(for: SoundOffender(
                name: "Google Chrome Tab 2",
                detail: "Example Video",
                kind: .chromiumTab(
                    appName: "Google Chrome",
                    bundleID: "com.google.Chrome",
                    appPID: 304,
                    tabIndex: 2,
                    title: "Example Video",
                    label: "Example Video - Audio playing"
                )
            )),
            "chromium:Google Chrome:com.google.Chrome:304:2:Example Video"
        )
    }

    func testMenuBarStatusTextAndSymbolsStayPredictable() {
        XCTAssertEqual(menuBarPrimaryLine(count: 0, isScanning: true, scanErrorMessage: nil), "Scanning sound sources...")
        XCTAssertEqual(menuBarPrimaryLine(count: 0, isScanning: false, scanErrorMessage: nil), "No active sound sources.")
        XCTAssertEqual(menuBarPrimaryLine(count: 1, isScanning: false, scanErrorMessage: nil), "1 sound source")
        XCTAssertEqual(menuBarPrimaryLine(count: 2, isScanning: false, scanErrorMessage: nil), "2 sound sources")
        XCTAssertEqual(menuBarPrimaryLine(count: 2, isScanning: false, scanErrorMessage: "boom"), "Could not read audio sources.")

        XCTAssertEqual(menuBarStatusSystemImage(count: 0, isScanning: true, scanErrorMessage: nil), "waveform.path.ecg")
        XCTAssertEqual(menuBarStatusSystemImage(count: 0, isScanning: false, scanErrorMessage: nil), "speaker.slash")
        XCTAssertEqual(menuBarStatusSystemImage(count: 1, isScanning: false, scanErrorMessage: nil), "speaker.wave.3.fill")
        XCTAssertEqual(menuBarStatusSystemImage(count: 0, isScanning: false, scanErrorMessage: "boom"), "exclamationmark.triangle.fill")
    }

    func testMenuBarActionTitlesMatchDesktopUtility() {
        let app = SoundOffender(
            name: "Music",
            detail: "App audio source",
            kind: .app(AudioProcess(objectID: 0, pid: 401, bundleID: "com.apple.Music", name: "Music"))
        )
        let tab = SoundOffender(name: "Safari tab", detail: "Example", kind: .safariTab(402))
        let blocked = SoundOffender(
            name: "Google Chrome",
            detail: "Needs Accessibility.",
            kind: .blockedBrowser(appName: "Google Chrome", bundleID: "com.google.Chrome")
        )

        XCTAssertEqual(offenderFocusActionTitle(for: tab), "Go to Tab")
        XCTAssertEqual(offenderCloseActionTitle(for: tab), "Close Tab")
        XCTAssertEqual(offenderFocusActionTitle(for: app), "Go to App")
        XCTAssertEqual(offenderCloseActionTitle(for: app), "Quit App")
        XCTAssertTrue(requiresDestructiveConfirmation(app))
        XCTAssertEqual(offenderFocusActionTitle(for: blocked), nil)
        XCTAssertEqual(offenderCloseActionTitle(for: blocked), "Open Settings")
        XCTAssertFalse(requiresDestructiveConfirmation(blocked))
    }

}
