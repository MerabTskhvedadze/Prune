import Foundation

public enum AppCategory: String, Sendable, Equatable, Hashable, Codable, CaseIterable {
    case aiApp = "AI Apps"
    case ide = "IDEs & Editors"
    case browser = "Browsers"
    case terminal = "Terminals"
    case notes = "Writing & Notes"
}

public struct AllowlistedApp: Sendable, Equatable, Hashable, Identifiable, Codable {
    public var id: String { bundleID }
    public let bundleID: String
    public let displayName: String
    public let category: AppCategory

    public init(bundleID: String, displayName: String, category: AppCategory) {
        self.bundleID = bundleID
        self.displayName = displayName
        self.category = category
    }
}

public enum AppPolicyDecision: Sendable, Equatable {
    case allowed
    case deniedSelf
    case deniedPasswordManager
    case notAllowlisted
}

/// Governs which macOS applications Prune may observe.
/// Password managers and security utilities are permanently blocked regardless of user settings.
public enum AppPolicy {
    public static let selfBundleID = "com.prune.app"

    /// Strictly blocked password managers, credential vaults, and macOS security dialogs.
    public static let deniedPasswordManagerBundleIDs: Set<String> = [
        // 1Password
        "com.1password.1password",
        "com.agilebits.onepassword7",
        "com.agilebits.onepassword-osx",
        "com.1password.browser-support",
        // Bitwarden
        "com.bitwarden.desktop",
        // Apple Passwords & Keychain
        "com.apple.Passwords",
        "com.apple.keychainaccess",
        "com.apple.SecurityAgent",
        "com.apple.systempreferences",
        "com.apple.SystemSettings",
        // KeePass / KeePassXC
        "org.keepassxc.keepassxc",
        "com.keepassx.keepassx",
        // Dashlane, LastPass, Proton Pass, NordPass, Enpass, Secrets, Strongbox
        "com.dashlane.Dashlane",
        "com.dashlane.DashlaneAgent",
        "com.lastpass.LastPass",
        "me.proton.pass.electron",
        "com.nordpass.macos.NordPass",
        "in.sinew.Enpass-Desktop",
        "com.outercorner.secrets",
        "com.strongboxsafe.strongbox",
        "com.roboform.mac",
    ]

    /// Default allowlist of AI desktop apps, IDEs, browsers, terminals, and local editors.
    public static let defaultAllowlist: [AllowlistedApp] = [
        // AI Desktop Apps
        AllowlistedApp(bundleID: "com.anthropic.claudefordesktop", displayName: "Claude", category: .aiApp),
        AllowlistedApp(bundleID: "com.openai.chat", displayName: "ChatGPT", category: .aiApp),
        AllowlistedApp(bundleID: "ai.perplexity.mac", displayName: "Perplexity", category: .aiApp),
        AllowlistedApp(bundleID: "com.raycast.macos", displayName: "Raycast", category: .aiApp),
        AllowlistedApp(bundleID: "com.google.antigravity", displayName: "Antigravity", category: .aiApp),

        // IDEs & Code Editors
        AllowlistedApp(bundleID: "com.todesktop.230313mzl4w4u92", displayName: "Cursor", category: .ide),
        AllowlistedApp(bundleID: "com.microsoft.VSCode", displayName: "VS Code", category: .ide),
        AllowlistedApp(bundleID: "com.microsoft.VSCodeInsiders", displayName: "VS Code Insiders", category: .ide),
        AllowlistedApp(bundleID: "com.exafunction.windsurf", displayName: "Windsurf", category: .ide),
        AllowlistedApp(bundleID: "dev.zed.Zed", displayName: "Zed", category: .ide),
        AllowlistedApp(bundleID: "com.apple.dt.Xcode", displayName: "Xcode", category: .ide),

        // Browsers (for web AI chats: claude.ai, chatgpt.com, gemini.google.com, etc.)
        AllowlistedApp(bundleID: "com.apple.Safari", displayName: "Safari", category: .browser),
        AllowlistedApp(bundleID: "com.google.Chrome", displayName: "Google Chrome", category: .browser),
        AllowlistedApp(bundleID: "company.thebrowser.Browser", displayName: "Arc", category: .browser),
        AllowlistedApp(bundleID: "company.thebrowser.dia", displayName: "Dia", category: .browser),
        AllowlistedApp(bundleID: "com.brave.Browser", displayName: "Brave", category: .browser),
        AllowlistedApp(bundleID: "org.mozilla.firefox", displayName: "Firefox", category: .browser),
        AllowlistedApp(bundleID: "app.zen-browser.zen", displayName: "Zen Browser", category: .browser),
        AllowlistedApp(bundleID: "com.kagi.kagimacOS", displayName: "Orion", category: .browser),
        AllowlistedApp(bundleID: "com.vivaldi.Vivaldi", displayName: "Vivaldi", category: .browser),
        AllowlistedApp(bundleID: "com.microsoft.edgemac", displayName: "Microsoft Edge", category: .browser),

        // Terminals (for Claude Code, Codex CLI, Aider, etc.)
        AllowlistedApp(bundleID: "com.apple.Terminal", displayName: "Terminal", category: .terminal),
        AllowlistedApp(bundleID: "com.googlecode.iterm2", displayName: "iTerm2", category: .terminal),
        AllowlistedApp(bundleID: "com.mitchellh.ghostty", displayName: "Ghostty", category: .terminal),
        AllowlistedApp(bundleID: "dev.warp.Warp-Stable", displayName: "Warp", category: .terminal),
        AllowlistedApp(bundleID: "com.github.wez.wezterm", displayName: "WezTerm", category: .terminal),
        AllowlistedApp(bundleID: "org.alacritty", displayName: "Alacritty", category: .terminal),
        AllowlistedApp(bundleID: "net.kovidgoyal.kitty", displayName: "Kitty", category: .terminal),

        // Native & Team Editors
        AllowlistedApp(bundleID: "com.apple.TextEdit", displayName: "TextEdit", category: .notes),
        AllowlistedApp(bundleID: "com.apple.Notes", displayName: "Notes", category: .notes),
        AllowlistedApp(bundleID: "notion.id", displayName: "Notion", category: .notes),
        AllowlistedApp(bundleID: "com.tinyspeck.slackmacgap", displayName: "Slack", category: .notes),
        AllowlistedApp(bundleID: "com.linear", displayName: "Linear", category: .notes),
    ]

    /// Terminals stay in `defaultAllowlist` (so Settings can list them) but are off by default:
    /// their AX text holds the shell prompt and scrollback, not only the user's prompt.
    public static var defaultAllowlistedBundleIDs: Set<String> {
        Set(defaultAllowlist.filter { $0.category != .terminal }.map(\.bundleID))
    }

    public static func category(for bundleID: String) -> AppCategory? {
        defaultAllowlist.first { $0.bundleID == bundleID }?.category
    }

    /// In IDEs, terminals and notes apps `Tab` has its own meaning (indent, completion, lists),
    /// so Prune shows a pill there only after the manual shortcut. Unlisted apps keep the live pill.
    public static func isManualTriggerOnly(bundleID: String) -> Bool {
        switch category(for: bundleID) {
        case .ide, .terminal, .notes: return true
        case .aiApp, .browser, nil: return false
        }
    }

    public static func evaluate(
        bundleID: String?,
        allowlistedBundleIDs: Set<String> = defaultAllowlistedBundleIDs,
        allowAllNonDeniedApps: Bool = false
    ) -> AppPolicyDecision {
        guard let raw = bundleID?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else {
            return .notAllowlisted
        }
        if raw == selfBundleID {
            return .deniedSelf
        }
        if isDeniedPasswordManager(bundleID: raw) {
            return .deniedPasswordManager
        }
        if allowAllNonDeniedApps || allowlistedBundleIDs.contains(raw) {
            return .allowed
        }
        return .notAllowlisted
    }

    public static func isDeniedPasswordManager(bundleID: String) -> Bool {
        if deniedPasswordManagerBundleIDs.contains(bundleID) {
            return true
        }
        let lower = bundleID.lowercased()
        let blockedSubstrings = [
            "1password", "onepassword", "bitwarden", "keepass", "dashlane",
            "lastpass", "nordpass", "enpass", "proton.pass", "keychain", "roboform"
        ]
        return blockedSubstrings.contains { lower.contains($0) }
    }
}
