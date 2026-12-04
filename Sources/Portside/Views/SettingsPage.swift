import SwiftUI

struct SettingsPage: View {
    let isVisible: Bool
    let back: () -> Void
    let about: () -> Void
    let pro: () -> Void

    @Environment(AppState.self) private var appState
    @State private var launchAtLogin = LoginItem.isEnabled
    @State private var shortcuts = HotKeys.isEnabled
    @State private var shortcutsUnavailable = HotKeys.isUnavailable
    @State private var loginNeedsApproval = LoginItem.needsApproval
    @State private var previews = PreviewStore.shared.isEnabled
    @State private var failure: String?
    @State private var accessibilityTrusted = AXAccess.isTrusted

    var body: some View {
        @Bindable var appState = appState

        VStack(spacing: 0) {
            PanelPageHeader(title: "Settings", back: back)
            PanelDivider()

            PanelRow("Portside Pro", detail: proDetail, action: pro)
            PanelDivider()

            PanelToggleRow("Open at login", isOn: $launchAtLogin)
            if let failure {
                Text(verbatim: failure)
                    .font(.system(size: 10))
                    .foregroundStyle(Color.alert)
                    .lineLimit(2)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 16)
                    .padding(.bottom, 6)
            }
            if loginNeedsApproval {
                PanelDivider()
                PanelRow("Open Login Items Settings", detail: String(localized: "Needs approval")) {
                    LoginItem.openSettings()
                }
            }
            PanelDivider()

            PanelToggleRow("Open in browser after reopening", isOn: $appState.openBrowserAfterReopen)
            PanelDivider()

            PanelToggleRow("Site previews",
                           note: appState.isPro ? "Pictures of each page, kept on this Mac" : "Part of Portside Pro",
                           isOn: $previews)
                .disabled(!appState.isPro)
                .opacity(appState.isPro ? 1 : 0.5)
            PanelDivider()

            PanelToggleRow("Keyboard shortcuts",
                           note: shortcutsUnavailable
                               ? "Unavailable: used by another app"
                               : "⌃⌥⌘P panel · ⌃⌥⌘T reopen last closed",
                           noteColor: shortcutsUnavailable ? Color.alert : .secondary,
                           isOn: $shortcuts)
            PanelDivider()

            if accessibilityTrusted {
                PanelStatusRow(title: "Simulator focus", detail: "Allowed")
            } else {
                PanelRow("Simulator focus", detail: String(localized: "Not allowed")) {
                    AXAccess.openSystemSettings()
                }
            }
            PanelDivider()

            if !appState.ignoredPaths.isEmpty {
                PanelRow("Show Hidden Projects", detail: "\(appState.ignoredPaths.count)") {
                    appState.showIgnoredProjects()
                }
                PanelDivider()
            }

            PanelRow("Show History File") {
                NSWorkspace.shared.activateFileViewerSelecting([HistoryStore.file])
            }
            if let problem = appState.historyWriteError ?? appState.historyNotice {
                Text(verbatim: problem)
                    .font(.system(size: 10))
                    .foregroundStyle(Color.alert)
                    .lineLimit(3)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 16)
                    .padding(.bottom, 6)
            }
            PanelDivider()
            PanelRow("Show Output Logs") {
                try? FileManager.default.createDirectory(at: HistoryStore.logDirectory, withIntermediateDirectories: true)
                NSWorkspace.shared.open(HistoryStore.logDirectory)
            }
            PanelDivider()
            PanelRow("About Portside", detail: AppInfo.version, action: about)
            PanelDivider()

            Spacer()

            PanelDivider()
            PanelRow("Quit Portside") { NSApplication.shared.terminate(nil) }
        }
        .onChange(of: launchAtLogin) { _, enabled in apply(enabled) }
        .onChange(of: shortcuts) { _, enabled in
            HotKeys.isEnabled = enabled
            shortcutsUnavailable = HotKeys.isUnavailable
        }
        .onChange(of: previews) { _, enabled in
            PreviewStore.shared.isEnabled = enabled
            if enabled {
                appState.refreshPreviews(maxAge: 0)
            } else {
                PreviewStore.shared.removeAll()
            }
        }
        .onChange(of: isVisible) { _, visible in
            guard visible else { return }
            accessibilityTrusted = AXAccess.isTrusted
            launchAtLogin = LoginItem.isEnabled
            loginNeedsApproval = LoginItem.needsApproval
            shortcuts = HotKeys.isEnabled
            shortcutsUnavailable = HotKeys.isUnavailable
        }
    }

    private var proDetail: String {
        switch ProAccess.status() {
        case .earlyAdopter, .licensed: String(localized: "On")
        case .trial(let days): String(localized: "Trial · \(days) d left")
        case .free: String(localized: "Free")
        }
    }

    private func apply(_ enabled: Bool) {
        guard enabled != LoginItem.isEnabled else { return }
        do {
            try LoginItem.setEnabled(enabled)
            failure = nil
        } catch {
            failure = error.localizedDescription
        }
        // Registering can succeed and still wait for the user's approval in System Settings.
        loginNeedsApproval = LoginItem.needsApproval
        launchAtLogin = LoginItem.isEnabled
    }
}

struct AboutPage: View {
    let back: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            PanelPageHeader(title: "About", back: back)
            PanelDivider()

            VStack(spacing: 6) {
                Image(nsImage: NSApp.applicationIconImage)
                    .resizable()
                    .frame(width: 64, height: 64)
                Text(verbatim: "Portside")
                    .font(.system(size: 15, weight: .semibold))
                Text(verbatim: AppInfo.version)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                Text("Your local dev servers, with a memory. The source is open under the MIT license; Pro features are paid.")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(width: 260)
                    .padding(.top, 4)
            }
            .padding(.vertical, 18)

            PanelDivider()
            PanelRow("Source Code on GitHub") { NSWorkspace.shared.open(AppInfo.repositoryURL) }
            PanelDivider()
            PanelRow("Check for Updates") { NSWorkspace.shared.open(AppInfo.releasesURL) }
            PanelDivider()
            PanelRow("Report an Issue") { NSWorkspace.shared.open(AppInfo.issuesURL) }
            PanelDivider()

            Spacer()

            Text("Inspired by Blink by mo.software (MIT).")
                .font(.system(size: 10))
                .foregroundStyle(.tertiary)
                .padding(.bottom, 12)
        }
    }
}
