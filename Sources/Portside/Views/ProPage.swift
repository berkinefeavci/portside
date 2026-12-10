import SwiftUI

/// A locked feature in place of its content: one quiet row that opens the Pro page.
struct ProLockedRow: View {
    let title: LocalizedStringKey
    let note: LocalizedStringKey
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: "lock.fill")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 16)
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).font(.system(size: 11.5, weight: .semibold)).lineLimit(1)
                    Text(note).font(.system(size: 10)).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer(minLength: 4)
                Image(systemName: "chevron.right")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 10)
            .frame(height: 44)
            .background(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .fill(Color.white.opacity(isHovered ? 0.11 : 0.06))
            )
            .contentShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
    }
}

/// Settings → Portside Pro: what Pro is, how this Mac got it, buying and entering a key.
struct ProPage: View {
    let isVisible: Bool
    let back: () -> Void

    @Environment(AppState.self) private var appState
    @State private var entered = ""
    @FocusState private var fieldFocused: Bool

    private var status: ProAccess.Status { _ = appState.proRevision; return ProAccess.status() }

    private let features: [(symbol: String, title: LocalizedStringKey, note: LocalizedStringKey)] = [
        ("arrow.clockwise", "Restart", "Restart a running server with its own command"),
        ("clock.arrow.circlepath", "Recently Closed and History", "Closed servers start again in one click"),
        ("photo", "Site previews", "A picture of each page on its card"),
    ]

    var body: some View {
        VStack(spacing: 0) {
            PanelPageHeader(title: "Portside Pro", back: back)
            PanelDivider()

            statusBlock
                .padding(.horizontal, 16)
                .padding(.vertical, 14)
            PanelDivider()

            VStack(alignment: .leading, spacing: 10) {
                Text("INCLUDED IN PRO")
                    .font(.system(size: 10, weight: .semibold))
                    .tracking(0.8)
                    .foregroundStyle(.secondary)
                ForEach(features.indices, id: \.self) { index in
                    HStack(spacing: 10) {
                        Image(systemName: features[index].symbol)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(Color.accent)
                            .frame(width: 18)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(features[index].title).font(.system(size: 12, weight: .medium)).lineLimit(1)
                            Text(features[index].note).font(.system(size: 10)).foregroundStyle(.secondary).lineLimit(1)
                        }
                    }
                }
                Text("The port list and Stop are free, always.")
                    .font(.system(size: 10))
                    .foregroundStyle(.tertiary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
            PanelDivider()

            switch status {
            case .earlyAdopter:
                EmptyView()
            case .licensed:
                PanelRow("Remove License from This Mac") { ProAccess.deactivate() }
                PanelDivider()
            case .trial, .free:
                purchaseBlock
            }

            Spacer(minLength: 0)
        }
        .onChange(of: isVisible) { _, visible in
            if !visible { entered = ""; appState.activationResult = nil }
        }
    }

    @ViewBuilder private var statusBlock: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: statusSymbol)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(status.isPro ? Color.running : .secondary)
                .frame(width: 20)
            VStack(alignment: .leading, spacing: 3) {
                Text(statusTitle).font(.system(size: 13, weight: .semibold))
                Text(statusDetail)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
    }

    private var statusSymbol: String {
        switch status {
        case .earlyAdopter: "gift.fill"
        case .licensed: "checkmark.seal.fill"
        case .trial: "hourglass"
        case .free: "lock.fill"
        }
    }

    private var statusTitle: String {
        switch status {
        case .earlyAdopter: String(localized: "Pro is on: early user")
        case .licensed: String(localized: "Pro is on")
        case .trial(let days): String(localized: "Pro trial: \(days) days left")
        case .free: String(localized: "Free version")
        }
    }

    private var statusDetail: String {
        switch status {
        case .earlyAdopter: String(localized: "You used Portside before Pro existed, so every Pro feature stays free on this Mac. Thank you.")
        case .licensed: String(localized: "The license is saved on this Mac. On a new Mac, enter the same key there.")
        case .trial: String(localized: "When the trial ends, the free version carries on and your history is kept.")
        case .free: String(localized: "Pro is a one-time payment: pay what you like, from $1. No subscription.")
        }
    }

    private var purchaseBlock: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Button("Get Pro") { NSWorkspace.shared.open(ProAccess.purchaseURL) }
                    .buttonStyle(PanelButtonStyle(prominent: true))
                Spacer(minLength: 0)
                Button {
                    NSWorkspace.shared.open(ProAccess.restoreURL)
                } label: {
                    Text("Lost your license?")
                        .font(.system(size: 10.5))
                        .underline()
                        .foregroundStyle(Color.accent)
                }
                .buttonStyle(.plain)
            }

            HStack(spacing: 8) {
                keyField
                    .font(.system(size: 11, design: .monospaced))
                    .padding(.horizontal, 8)
                    .frame(height: 24)
                    .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                Button("Activate", action: activate)
                    .buttonStyle(PanelButtonStyle(prominent: false))
                    .disabled(entered.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }

            // The line is always there, so the result doesn't push anything around.
            Text(resultText)
                .font(.system(size: 10))
                .foregroundStyle(appState.activationResult == .invalid ? Color.alert : .secondary)
                .lineLimit(2)
                .frame(maxWidth: .infinity, minHeight: 26, alignment: .topLeading)
        }
        .padding(16)
    }

    // ImageRenderer can't draw text fields; the self-test snapshot lays out a flat stand-in.
    @ViewBuilder private var keyField: some View {
        if SelfTest.isSnapshot {
            Text("BEA1-…").foregroundStyle(.tertiary).frame(maxWidth: .infinity, alignment: .leading)
        } else {
            TextField("BEA1-…", text: $entered)
                .textFieldStyle(.plain)
                .focused($fieldFocused)
                .onSubmit(activate)
        }
    }

    private var resultText: String {
        appState.activationResult == .invalid
            ? String(localized: "This key isn't valid, or isn't for Portside.")
            : String(localized: "After you pay, the page opens Portside and enters the key for you. You can also paste it here.")
    }

    private func activate() {
        let ok = ProAccess.activate(entered)
        appState.activationResult = ok ? .activated : .invalid
        if ok { entered = "" }
    }
}
