import AppKit
import Foundation
import SwiftUI

public struct STFUMenuBarScene: Scene {
    @StateObject private var model = STFUMenuBarModel()

    public init() {}

    public var body: some Scene {
        MenuBarExtra {
            STFUMenuBarView(model: model)
        } label: {
            STFUMenuBarLabel(
                systemImage: model.menuBarSystemImage,
                hasActiveSources: model.hasActiveSources
            )
            .accessibilityLabel(model.menuBarAccessibilityLabel)
            .help(model.menuBarHelp)
        }
        .menuBarExtraStyle(.window)
    }
}

func stfuMenuBarIconImage(bundle: Bundle = .main) -> NSImage? {
    let candidates = [
        ("stfu-icon", "png"),
        ("STFU", "icns")
    ]

    for candidate in candidates {
        guard let url = bundle.url(forResource: candidate.0, withExtension: candidate.1),
              let image = NSImage(contentsOf: url) else {
            continue
        }
        image.size = NSSize(width: 18, height: 18)
        return image
    }

    return nil
}

func offenderFocusActionTitle(for offender: SoundOffender) -> String? {
    switch offender.kind {
    case .safariTab, .chromiumTab:
        return "Go to Tab"
    case .unresolvedBrowser, .app:
        return "Go to App"
    case .blockedBrowser:
        return nil
    }
}

func offenderCloseActionTitle(for offender: SoundOffender) -> String? {
    switch offender.kind {
    case .safariTab, .chromiumTab:
        return "Close Tab"
    case .app:
        return "Quit App"
    case .unresolvedBrowser:
        return nil
    case .blockedBrowser:
        return "Open Settings"
    }
}

func offenderCloseSystemImage(for offender: SoundOffender) -> String {
    switch offender.kind {
    case .safariTab, .chromiumTab:
        return "xmark"
    case .app:
        return "power"
    case .unresolvedBrowser:
        return "questionmark"
    case .blockedBrowser:
        return "gear"
    }
}

func requiresDestructiveConfirmation(_ offender: SoundOffender) -> Bool {
    if case .app = offender.kind {
        return true
    }
    return false
}

func menuBarPrimaryLine(count: Int, isScanning: Bool, scanErrorMessage: String?) -> String {
    if scanErrorMessage != nil {
        return "Could not read audio sources."
    }
    if isScanning {
        return "Scanning sound sources..."
    }
    if count == 0 {
        return "No active sound sources."
    }
    return "\(count) sound source\(count == 1 ? "" : "s")"
}

func menuBarStatusSystemImage(count: Int, isScanning: Bool, scanErrorMessage: String?) -> String {
    if scanErrorMessage != nil {
        return "exclamationmark.triangle.fill"
    }
    if isScanning {
        return "waveform.path.ecg"
    }
    if count == 0 {
        return "speaker.slash"
    }
    return "speaker.wave.3.fill"
}

@MainActor
final class STFUMenuBarModel: ObservableObject {
    @Published private(set) var offenders: [SoundOffender] = []
    @Published private(set) var scanErrorMessage: String?
    @Published private(set) var isScanning = false
    @Published private(set) var isClosingAll = false
    @Published private(set) var lastUpdated: Date?

    private var refreshGeneration = 0
    private var refreshTimer: Timer?
    private let automaticRefreshInterval: TimeInterval = 8.0

    init() {
        refresh(showScanning: true)
        refreshTimer = Timer.scheduledTimer(withTimeInterval: automaticRefreshInterval, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.refresh(showScanning: false)
            }
        }
    }

    var hasActiveSources: Bool {
        !offenders.isEmpty
    }

    var closableOffenders: [SoundOffender] {
        offenders.filter(isClosableOffender)
    }

    var needsAccessibility: Bool {
        offenders.contains { offender in
            if case .blockedBrowser = offender.kind {
                return true
            }
            return false
        }
    }

    var primaryLine: String {
        menuBarPrimaryLine(count: offenders.count, isScanning: isScanning, scanErrorMessage: scanErrorMessage)
    }

    var menuBarSystemImage: String {
        menuBarStatusSystemImage(count: offenders.count, isScanning: isScanning, scanErrorMessage: scanErrorMessage)
    }

    var menuBarAccessibilityLabel: String {
        hasActiveSources ? "STFU has active sound sources" : "STFU"
    }

    var menuBarHelp: String {
        hasActiveSources ? primaryLine : "STFU"
    }

    func refresh(showScanning: Bool = true) {
        if isScanning && !showScanning {
            return
        }

        refreshGeneration += 1
        let generation = refreshGeneration
        if showScanning {
            isScanning = true
            scanErrorMessage = nil
        }

        DispatchQueue.global(qos: .userInitiated).async {
            let result = Result { try soundOffenders() }
            DispatchQueue.main.async { [weak self] in
                guard let self, self.refreshGeneration == generation else {
                    return
                }
                self.applyScanResult(result)
            }
        }
    }

    func focus(_ offender: SoundOffender) {
        _ = focusOffender(offender)
    }

    func close(_ offender: SoundOffender) {
        _ = closeOffender(offender)
        scheduleRefresh()
    }

    func closeAll(_ targets: [SoundOffender]) {
        let allowedKeys = Set(targets.filter(isClosableOffender).map { closeKey(for: $0) })
        guard !allowedKeys.isEmpty else {
            NSSound.beep()
            return
        }
        isClosingAll = true
        closeNextOffender(allowedKeys: allowedKeys, attempted: [])
    }

    func openDesktopApp() {
        let bundleDirectory = Bundle.main.bundleURL.deletingLastPathComponent()
        let candidates = [
            bundleDirectory.appendingPathComponent("STFU.app"),
            URL(fileURLWithPath: "/Applications/STFU.app")
        ]

        for candidate in candidates where FileManager.default.fileExists(atPath: candidate.path) {
            NSWorkspace.shared.open(candidate)
            return
        }

        NSSound.beep()
    }

    func openAccessibilitySettingsFromMenu() {
        openAccessibilitySettings()
    }

    private func applyScanResult(_ result: Result<[SoundOffender], Error>) {
        isScanning = false
        lastUpdated = Date()

        switch result {
        case let .success(newOffenders):
            offenders = newOffenders
            scanErrorMessage = nil
        case let .failure(error):
            offenders = []
            scanErrorMessage = String(describing: error)
        }
    }

    private func scheduleRefresh() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { [weak self] in
            self?.refresh(showScanning: false)
        }
    }

    private func closeNextOffender(allowedKeys: Set<String>, attempted: Set<String>) {
        DispatchQueue.global(qos: .userInitiated).async {
            let current = ((try? soundOffenders()) ?? []).filter { offender in
                isClosableOffender(offender) && allowedKeys.contains(closeKey(for: offender))
            }
            guard let offender = current.first(where: { !attempted.contains(closeKey(for: $0)) }) else {
                DispatchQueue.main.async { [weak self] in
                    guard let self else { return }
                    self.isClosingAll = false
                    self.refresh(showScanning: false)
                }
                return
            }

            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                var nextAttempted = attempted
                nextAttempted.insert(closeKey(for: offender))
                _ = closeOffender(offender)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { [weak self] in
                    self?.closeNextOffender(allowedKeys: allowedKeys, attempted: nextAttempted)
                }
            }
        }
    }
}

private enum STFUMenuConfirmation {
    case closeApp(SoundOffender)
    case closeAll([SoundOffender])
}

private enum STFUMenuPalette {
    static let yellow = Color(nsColor: stfuYellow())
    static let red = Color(nsColor: stfuRed())
    static let panel = Color(nsColor: NSColor(calibratedWhite: 0.055, alpha: 1))
    static let card = Color.white.opacity(0.075)
    static let stroke = Color.white.opacity(0.11)
    static let secondaryText = Color.white.opacity(0.68)
}

private struct STFUMenuBarLabel: View {
    private static let icon = stfuMenuBarIconImage()

    let systemImage: String
    let hasActiveSources: Bool

    var body: some View {
        ZStack(alignment: .topTrailing) {
            if let icon = Self.icon {
                Image(nsImage: icon)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFit()
                    .frame(width: 18, height: 18)
            } else {
                Image(systemName: systemImage)
                    .symbolRenderingMode(.hierarchical)
                    .foregroundStyle(hasActiveSources ? Color(nsColor: stfuRed()) : Color.primary)
                    .frame(width: 18, height: 18)
            }

            if hasActiveSources {
                Circle()
                    .fill(Color(nsColor: stfuRed()))
                    .frame(width: 6, height: 6)
                    .overlay(Circle().stroke(Color.black.opacity(0.52), lineWidth: 1))
                    .offset(x: 2, y: -1)
            }
        }
        .frame(width: 22, height: 18)
    }
}

struct STFUMenuBarView: View {
    @ObservedObject var model: STFUMenuBarModel
    @State private var confirmation: STFUMenuConfirmation?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            header
            if let scanErrorMessage = model.scanErrorMessage {
                scanErrorCard(scanErrorMessage)
            } else if model.needsAccessibility {
                accessibilityCard
            }
            if let confirmation {
                confirmationCard(confirmation)
            }
            sourcesCard
            footerActions
        }
        .padding(12)
        .frame(width: 378, alignment: .topLeading)
        .background(PanelBackground())
        .environment(\.colorScheme, .dark)
    }

    private var header: some View {
        PanelCard {
            HStack(alignment: .center, spacing: 12) {
                StatusGlyph(systemImage: model.menuBarSystemImage, tint: statusTint, size: 34)

                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 7) {
                        Text("STFU")
                            .font(.headline)
                            .fontWeight(.semibold)
                        StatusDot(tint: statusTint)
                    }

                    Text(model.primaryLine)
                        .font(.subheadline)
                        .fontWeight(.medium)
                        .foregroundStyle(.white.opacity(0.88))
                        .lineLimit(1)

                    if let lastUpdated = model.lastUpdated {
                        Text("Updated \(lastUpdated.formatted(date: .omitted, time: .shortened))")
                            .font(.caption2)
                            .foregroundStyle(STFUMenuPalette.secondaryText)
                    }
                }

                Spacer(minLength: 0)

                if model.closableOffenders.count > 1 {
                    Button {
                        confirmation = .closeAll(model.closableOffenders)
                    } label: {
                        Image(systemName: "speaker.slash.fill")
                            .font(.system(size: 15, weight: .bold))
                            .frame(width: 32, height: 32)
                            .background(Circle().fill(STFUMenuPalette.red.opacity(0.88)))
                    }
                    .buttonStyle(.plain)
                    .disabled(model.isClosingAll)
                    .help("STFU Everything")
                    .pointingHandOnHover()
                }
            }
        }
    }

    private var sourcesCard: some View {
        PanelCard {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("Sources")
                        .font(.caption)
                        .fontWeight(.semibold)
                        .foregroundStyle(STFUMenuPalette.secondaryText)
                    Spacer()
                    if model.isScanning {
                        ProgressView()
                            .controlSize(.small)
                            .scaleEffect(0.68)
                    }
                }

                if model.offenders.isEmpty {
                    emptyState
                } else {
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 8) {
                            ForEach(Array(model.offenders.enumerated()), id: \.offset) { _, offender in
                                OffenderRow(
                                    offender: offender,
                                    focus: {
                                        model.focus(offender)
                                    },
                                    close: {
                                        if requiresDestructiveConfirmation(offender) {
                                            confirmation = .closeApp(offender)
                                        } else {
                                            model.close(offender)
                                        }
                                    }
                                )
                            }
                        }
                    }
                    .frame(maxHeight: 314)
                }
            }
        }
    }

    private var emptyState: some View {
        HStack(spacing: 10) {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(.green)
            Text("No noisy apps or tabs right now.")
                .font(.subheadline)
                .foregroundStyle(.white.opacity(0.86))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 12)
    }

    private var accessibilityCard: some View {
        PanelCard {
            HStack(alignment: .center, spacing: 10) {
                Image(systemName: "hand.raised.fill")
                    .foregroundStyle(STFUMenuPalette.yellow)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Accessibility needed")
                        .font(.subheadline)
                        .fontWeight(.semibold)
                    Text("Enable STFU Menu to identify noisy browser tabs.")
                        .font(.caption)
                        .foregroundStyle(STFUMenuPalette.secondaryText)
                }
                Spacer(minLength: 0)
                Button {
                    model.openAccessibilitySettingsFromMenu()
                } label: {
                    Image(systemName: "gear")
                        .frame(width: 28, height: 28)
                }
                .buttonStyle(.plain)
                .help("Open Accessibility Settings")
                .pointingHandOnHover()
            }
        }
    }

    private func scanErrorCard(_ message: String) -> some View {
        PanelCard {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(STFUMenuPalette.red)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Scan failed")
                        .font(.subheadline)
                        .fontWeight(.semibold)
                    Text(message)
                        .font(.caption)
                        .foregroundStyle(STFUMenuPalette.secondaryText)
                        .lineLimit(2)
                }
                Spacer(minLength: 0)
            }
        }
    }

    private func confirmationCard(_ confirmation: STFUMenuConfirmation) -> some View {
        let content = confirmationContent(for: confirmation)

        return PanelCard {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: content.systemImage)
                        .foregroundStyle(STFUMenuPalette.red)
                        .font(.system(size: 17, weight: .bold))
                        .frame(width: 24, height: 24)

                    VStack(alignment: .leading, spacing: 3) {
                        Text(content.title)
                            .font(.subheadline)
                            .fontWeight(.semibold)
                        Text(content.message)
                            .font(.caption)
                            .foregroundStyle(STFUMenuPalette.secondaryText)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                HStack(spacing: 8) {
                    Button {
                        self.confirmation = nil
                        content.confirm()
                    } label: {
                        Label(content.confirmTitle, systemImage: content.confirmSystemImage)
                            .font(.caption)
                            .fontWeight(.semibold)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 8)
                            .background(
                                RoundedRectangle(cornerRadius: 7, style: .continuous)
                                    .fill(STFUMenuPalette.red.opacity(0.20))
                            )
                            .foregroundStyle(STFUMenuPalette.red)
                    }
                    .buttonStyle(.plain)
                    .pointingHandOnHover()

                    Button {
                        self.confirmation = nil
                    } label: {
                        Text("Cancel")
                            .font(.caption)
                            .fontWeight(.semibold)
                            .frame(width: 86)
                            .padding(.vertical, 8)
                            .background(
                                RoundedRectangle(cornerRadius: 7, style: .continuous)
                                    .fill(Color.white.opacity(0.085))
                            )
                    }
                    .buttonStyle(.plain)
                    .pointingHandOnHover()
                }
            }
        }
    }

    private func confirmationContent(for confirmation: STFUMenuConfirmation) -> (
        title: String,
        message: String,
        systemImage: String,
        confirmTitle: String,
        confirmSystemImage: String,
        confirm: () -> Void
    ) {
        switch confirmation {
        case let .closeApp(offender):
            return (
                "Quit \(offender.name)?",
                "STFU will ask this app to quit, and may terminate its audio process if it does not respond. Unsaved work in that app could be lost.",
                "power",
                "Quit App",
                "power",
                { model.close(offender) }
            )
        case let .closeAll(offenders):
            let visibleNames = offenders.prefix(5).map(\.name).joined(separator: ", ")
            let suffix = offenders.count > 5 ? ", and \(offenders.count - 5) more" : ""
            return (
                "STFU everything?",
                "This will close browser tabs and quit apps currently producing sound. App quits may terminate audio processes and unsaved work could be lost: \(visibleNames)\(suffix).",
                "speaker.slash.fill",
                "STFU Everything",
                "speaker.slash.fill",
                { model.closeAll(offenders) }
            )
        }
    }

    private var footerActions: some View {
        HStack(spacing: 8) {
            footerButton(systemImage: "arrow.clockwise", title: "Refresh") {
                model.refresh()
            }

            footerButton(systemImage: "macwindow", title: "Open STFU") {
                model.openDesktopApp()
            }

            Spacer(minLength: 0)

            footerButton(systemImage: "power", title: "Quit") {
                NSApp.terminate(nil)
            }
        }
    }

    private func footerButton(systemImage: String, title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: systemImage)
                .font(.caption)
                .fontWeight(.semibold)
                .padding(.horizontal, 9)
                .padding(.vertical, 7)
                .background(
                    Capsule()
                        .fill(Color.white.opacity(0.085))
                )
        }
        .buttonStyle(.plain)
        .help(title)
        .pointingHandOnHover()
    }

    private var statusTint: Color {
        if model.scanErrorMessage != nil {
            return STFUMenuPalette.red
        }
        if model.hasActiveSources {
            return STFUMenuPalette.red
        }
        if model.isScanning {
            return STFUMenuPalette.yellow
        }
        return .green
    }

}

private struct OffenderRow: View {
    let offender: SoundOffender
    let focus: () -> Void
    let close: () -> Void

    var body: some View {
        HStack(alignment: .center, spacing: 9) {
            VStack(alignment: .leading, spacing: 3) {
                Text(offender.name)
                    .font(.subheadline)
                    .fontWeight(.semibold)
                    .foregroundStyle(STFUMenuPalette.yellow)
                    .lineLimit(1)
                    .truncationMode(.tail)
                Text(offender.detail)
                    .font(.caption)
                    .foregroundStyle(STFUMenuPalette.secondaryText)
                    .lineLimit(2)
                    .truncationMode(.tail)
            }

            Spacer(minLength: 8)

            if let title = offenderFocusActionTitle(for: offender) {
                rowButton(systemImage: "arrowshape.turn.up.right.fill", title: title, tint: STFUMenuPalette.yellow, action: focus)
            }

            if let title = offenderCloseActionTitle(for: offender) {
                rowButton(
                    systemImage: offenderCloseSystemImage(for: offender),
                    title: title,
                    tint: title == "Open Settings" ? STFUMenuPalette.yellow : STFUMenuPalette.red,
                    action: close
                )
            }
        }
        .padding(9)
        .background(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(Color.white.opacity(0.055))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .stroke(Color.white.opacity(0.08), lineWidth: 1)
        )
    }

    private func rowButton(systemImage: String, title: String, tint: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 13, weight: .bold))
                .frame(width: 28, height: 28)
                .background(Circle().fill(tint.opacity(0.18)))
                .foregroundStyle(tint)
        }
        .buttonStyle(.plain)
        .help(title)
        .pointingHandOnHover()
    }
}

private struct PointingHandOnHover: ViewModifier {
    @State private var isHovering = false

    func body(content: Content) -> some View {
        content
            .onHover { hovering in
                if hovering && !isHovering {
                    NSCursor.pointingHand.push()
                } else if !hovering && isHovering {
                    NSCursor.pop()
                }
                isHovering = hovering
            }
            .onDisappear {
                if isHovering {
                    NSCursor.pop()
                    isHovering = false
                }
            }
    }
}

private extension View {
    func pointingHandOnHover() -> some View {
        modifier(PointingHandOnHover())
    }
}

private struct PanelCard<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        content
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(STFUMenuPalette.card)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .stroke(STFUMenuPalette.stroke, lineWidth: 1)
            )
    }
}

private struct StatusGlyph: View {
    let systemImage: String
    let tint: Color
    let size: CGFloat

    var body: some View {
        Image(systemName: systemImage)
            .font(.system(size: size * 0.52, weight: .bold))
            .frame(width: size, height: size)
            .foregroundStyle(tint)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(tint.opacity(0.17))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .stroke(tint.opacity(0.38), lineWidth: 1)
            )
    }
}

private struct StatusDot: View {
    let tint: Color

    var body: some View {
        Circle()
            .fill(tint)
            .frame(width: 7, height: 7)
            .shadow(color: tint.opacity(0.45), radius: 4, x: 0, y: 0)
    }
}

private struct PanelBackground: View {
    var body: some View {
        LinearGradient(
            colors: [
                Color(nsColor: stfuBlack()),
                STFUMenuPalette.panel
            ],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }
}
