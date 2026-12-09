import Foundation

public enum AppCategory: String, Sendable, Equatable, Hashable, Codable, CaseIterable {
    /// Each text field that Prune reads is an AI session: live pill.
    case aiApp = "AI Apps"
    /// An AI session next to other fields (code editor, launcher): pill only after the manual shortcut.
    case mixedApp = "Mixed Apps (pill after ⌥⌘P)"
    /// Live pill only on a page of an AI site.
    case browser = "Browsers (AI sites only)"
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
    case deniedTerminal
    case notAllowlisted
}

/// Governs which macOS applications Prune may observe. Prune watches only AI sessions.
/// Password managers, security utilities and terminals are blocked regardless of user settings.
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

    /// A terminal is never an AI app: Prune sees the app, not the program inside it (Claude Code, nvim,
    /// the shell), and a wrong replacement pastes text into a shell. Blocked until the terminal phase.
    public static let knownTerminalBundleIDs: Set<String> = [
        "com.apple.Terminal",
        "com.googlecode.iterm2",
        "com.mitchellh.ghostty",
        "dev.warp.Warp-Stable",
        "com.github.wez.wezterm",
        "org.alacritty",
        "net.kovidgoyal.kitty",
        "com.superlogical.rex",
    ]

    public static func isKnownTerminal(bundleID: String) -> Bool {
        knownTerminalBundleIDs.contains(bundleID)
    }

    /// Websites whose pages hold an AI session. In a browser, Prune works only on these (and on sites the user adds).
    public static let defaultAISites: [String] = [
        "claude.ai",
        "chatgpt.com",
        "gemini.google.com",
        "perplexity.ai",
        "copilot.microsoft.com",
        "grok.com",
        "chat.mistral.ai",
        "chat.deepseek.com",
    ]

    /// Reduces user input such as `https://Chat.Example.com/new` to a host (`chat.example.com`).
    public static func normalizedSiteHost(_ input: String) -> String? {
        var host = input.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if let scheme = host.range(of: "://") {
            host = String(host[scheme.upperBound...])
        }
        host = String(host.prefix { !"/:?#".contains($0) })
        guard host.contains("."), !host.hasPrefix("."), !host.hasSuffix("."),
              host.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "." || $0 == "-" })
        else { return nil }
        return host
    }

    /// True when `host` is an AI site or a subdomain of one. A missing host is never an AI site.
    public static func isAISite(host: String?, sites: [String] = defaultAISites) -> Bool {
        guard let host = host?.lowercased(), !host.isEmpty else { return false }
        return sites.contains { host == $0 || host.hasSuffix("." + $0) }
    }

    /// Built-in apps that hold an AI session: AI apps, mixed apps and browsers.
    public static let defaultAllowlist: [AllowlistedApp] = [
        // AI Desktop Apps
        AllowlistedApp(bundleID: "com.anthropic.claudefordesktop", displayName: "Claude", category: .aiApp),
        AllowlistedApp(bundleID: "com.openai.chat", displayName: "ChatGPT", category: .aiApp),
        AllowlistedApp(bundleID: "ai.perplexity.mac", displayName: "Perplexity", category: .aiApp),
        AllowlistedApp(bundleID: "com.google.antigravity", displayName: "Antigravity", category: .aiApp),

        // Mixed apps: code editors with a chat box, and a launcher with an AI chat
        AllowlistedApp(bundleID: "com.todesktop.230313mzl4w4u92", displayName: "Cursor", category: .mixedApp),
        AllowlistedApp(bundleID: "com.microsoft.VSCode", displayName: "VS Code", category: .mixedApp),
        AllowlistedApp(bundleID: "com.microsoft.VSCodeInsiders", displayName: "VS Code Insiders", category: .mixedApp),
        AllowlistedApp(bundleID: "com.exafunction.windsurf", displayName: "Windsurf", category: .mixedApp),
        AllowlistedApp(bundleID: "dev.zed.Zed", displayName: "Zed", category: .mixedApp),
        AllowlistedApp(bundleID: "com.apple.dt.Xcode", displayName: "Xcode", category: .mixedApp),
        AllowlistedApp(bundleID: "com.raycast.macos", displayName: "Raycast", category: .mixedApp),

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

    ]

    public static let defaultAllowlistedBundleIDs = Set(defaultAllowlist.map(\.bundleID))

    public static func category(for bundleID: String) -> AppCategory? {
        defaultAllowlist.first { $0.bundleID == bundleID }?.category
    }

    /// In a mixed app, `⌥⌘P` is how the user says that the focused field is an AI session.
    /// An app that the user adds has no category and gets the live pill: to add it is to state that it is an AI app.
    public static func isManualTriggerOnly(bundleID: String) -> Bool {
        category(for: bundleID) == .mixedApp
    }

    public static func evaluate(
        bundleID: String?,
        allowlistedBundleIDs: Set<String> = defaultAllowlistedBundleIDs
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
        if isKnownTerminal(bundleID: raw) {
            return .deniedTerminal
        }
        if allowlistedBundleIDs.contains(raw) {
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
