#if os(macOS)
import PruneCore
import PruneEngine
import SwiftUI

/// Menu bar popover giving one-click control over Prune, Accessibility onboarding,
/// active app allowlisting, session token savings, and the local prompt playground.
public struct MenuBarView<Model: PruneAppViewModel>: View {
    @Bindable private var model: Model

    public init(model: Model) {
        self.model = model
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            headerSection

            if !model.isAccessibilityTrusted {
                accessibilityBanner
            }

            activeAppCard
            sessionStatsCard

            if let message = model.lastStatusMessage, !message.isEmpty {
                Text(message)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }

            Divider()

            VStack(spacing: 4) {
                menuActionButton("Prompt Playground", icon: "wand.and.stars", shortcut: nil) {
                    model.openPlaygroundWindow()
                }
                menuActionButton("Settings & Allowlist…", icon: "slider.horizontal.3", shortcut: "⌘,") {
                    model.openSettingsWindow()
                }
                Divider()
                    .padding(.vertical, 2)
                menuActionButton("Quit Prune", icon: "power", shortcut: "⌘Q") {
                    model.quitApp()
                }
            }
        }
        .padding(14)
        .frame(width: 310)
    }

    // MARK: - Sections

    private var headerSection: some View {
        HStack(spacing: 10) {
            ZStack {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(statusColor.opacity(0.22))
                    .frame(width: 30, height: 30)
                Image(systemName: "scissors")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.primary)
            }

            VStack(alignment: .leading, spacing: 2) {
                Text("Prune")
                    .font(.system(size: 14, weight: .semibold))
                HStack(spacing: 5) {
                    Circle()
                        .fill(statusColor)
                        .frame(width: 7, height: 7)
                    Text(statusText)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                }
            }

            Spacer()

            Toggle("", isOn: $model.isEnabled)
                .toggleStyle(.switch)
                .labelsHidden()
                .controlSize(.small)
        }
    }

    private var accessibilityBanner: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "hand.raised.fill")
                    .foregroundStyle(.orange)
                Text("Accessibility Access Needed")
                    .font(.system(size: 12, weight: .semibold))
            }
            Text("Enable Prune in Privacy & Security → Accessibility to watch allowlisted prompt fields and replace text on Tab.")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: 8) {
                Button("Grant Access") {
                    model.requestAccessibilityPermission()
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)

                Button("Open Settings") {
                    model.openAccessibilitySettings()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(Color.orange.opacity(0.14))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .strokeBorder(Color.orange.opacity(0.35), lineWidth: 1)
        )
    }

    private var activeAppCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("ACTIVE APP")
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(.tertiary)
                    Text(model.activeAppName ?? "Switch to an app & type")
                        .font(.system(size: 12.5, weight: .semibold))
                        .lineLimit(1)
                    if let bundleID = model.activeAppBundleID {
                        Text(bundleID)
                            .font(.system(size: 9.5, design: .monospaced))
                            .foregroundStyle(.tertiary)
                            .lineLimit(1)
                    }
                }

                Spacer()

                if let bundleID = model.activeAppBundleID,
                   model.activeAppPolicy != .deniedPasswordManager,
                   model.activeAppPolicy != .deniedTerminal,
                   model.activeAppPolicy != .deniedSelf
                {
                    let isIncluded = model.allowlistedBundleIDs.contains(bundleID)
                    Button(isIncluded ? "Remove" : "Add AI app") {
                        model.toggleAllowlist(for: bundleID)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                }
            }

            HStack(spacing: 5) {
                Circle()
                    .fill(policyBadgeColor)
                    .frame(width: 6, height: 6)
                Text(model.liveFieldDiagnostic ?? policyBadgeText)
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(.primary.opacity(0.85))
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(Color.primary.opacity(0.06))
        )
    }

    private var sessionStatsCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("SESSION SAVINGS")
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(.tertiary)
                Spacer()
                if model.sessionRewritesAccepted > 0 {
                    Button("Reset") {
                        model.resetSessionStats()
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                }
            }

            HStack(spacing: 12) {
                statBlock(value: "\(model.sessionTokensSaved)", label: "Tokens Saved")
                statBlock(value: "\(model.sessionRewritesAccepted)", label: "Rewrites")
                statBlock(value: averageReductionLabel, label: "Avg Cut")
            }
        }
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(Color.primary.opacity(0.04))
        )
    }

    private func statBlock(value: String, label: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(value)
                .font(.system(size: 15, weight: .bold, design: .rounded))
                .foregroundStyle(.primary)
            Text(label)
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func menuActionButton(
        _ title: String,
        icon: String,
        shortcut: String?,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: icon)
                    .font(.system(size: 12))
                    .frame(width: 16)
                    .foregroundStyle(.secondary)
                Text(title)
                    .font(.system(size: 12.5))
                Spacer()
                if let shortcut {
                    Text(shortcut)
                        .font(.system(size: 11))
                        .foregroundStyle(.tertiary)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: - Derived Labels

    private var statusColor: Color {
        if !model.isAccessibilityTrusted { return .orange }
        return model.isEnabled ? Color(red: 0.10, green: 0.68, blue: 0.45) : .secondary
    }

    private var statusText: String {
        if !model.isAccessibilityTrusted { return "Needs Accessibility" }
        return model.isEnabled ? "Live (Tier 1 <5ms)" : "Paused"
    }

    private var policyBadgeText: String {
        switch model.activeAppPolicy {
        case .allowed: return "Watching prompt fields"
        case .deniedPasswordManager: return "Blocked (password manager)"
        case .deniedTerminal: return "Terminals not supported yet"
        case .deniedSelf: return "Prune window"
        case .notAllowlisted: return "Not an AI app"
        }
    }

    private var policyBadgeColor: Color {
        switch model.activeAppPolicy {
        case .allowed: return Color(red: 0.10, green: 0.68, blue: 0.45)
        case .deniedPasswordManager: return .red
        case .deniedSelf, .deniedTerminal, .notAllowlisted: return .secondary
        }
    }

    private var averageReductionLabel: String {
        guard model.sessionOriginalTokens > 0, model.sessionTokensSaved > 0 else {
            return "—"
        }
        let pct = Int((Double(model.sessionTokensSaved) / Double(model.sessionOriginalTokens) * 100.0).rounded())
        return "-\(pct)%"
    }
}
#endif
