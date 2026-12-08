#if os(macOS)
import Foundation

/// Per-application macOS Accessibility quirks for Electron, Chromium, WebKit, terminals, and native apps.
public struct AppQuirks: Sendable, Equatable {
    /// Sets `AXManualAccessibility = true` on the app element (required for Electron / Chromium).
    public var needsManualAccessibility: Bool
    /// Sets `AXEnhancedUserInterface = true` on the app element (exposes web text areas in Chromium).
    public var needsEnhancedUI: Bool
    /// Skip direct `kAXSelectedTextAttribute` writes and go straight to clipboard-safe paste replacement
    /// when an app silently ignores AX writes or breaks its undo stack.
    public var preferPasteStrategy: Bool
    /// Delay before restoring the previous pasteboard snapshot after synthetic `⌘V`.
    public var pasteSettleMS: Int

    public init(
        needsManualAccessibility: Bool = false,
        needsEnhancedUI: Bool = false,
        preferPasteStrategy: Bool = false,
        pasteSettleMS: Int = 140
    ) {
        self.needsManualAccessibility = needsManualAccessibility
        self.needsEnhancedUI = needsEnhancedUI
        self.preferPasteStrategy = preferPasteStrategy
        self.pasteSettleMS = pasteSettleMS
    }
}

public enum AppQuirksRegistry {
    private static let table: [String: AppQuirks] = [
        // Electron AI Apps & IDEs
        "com.anthropic.claudefordesktop": AppQuirks(
            needsManualAccessibility: true,
            needsEnhancedUI: true,
            preferPasteStrategy: true,
            pasteSettleMS: 180
        ),
        "com.todesktop.230313mzl4w4u92": AppQuirks( // Cursor
            needsManualAccessibility: true,
            needsEnhancedUI: true,
            preferPasteStrategy: true,
            pasteSettleMS: 180
        ),
        "com.microsoft.VSCode": AppQuirks(
            needsManualAccessibility: true,
            needsEnhancedUI: true,
            preferPasteStrategy: true,
            pasteSettleMS: 180
        ),
        "com.microsoft.VSCodeInsiders": AppQuirks(
            needsManualAccessibility: true,
            needsEnhancedUI: true,
            preferPasteStrategy: true,
            pasteSettleMS: 180
        ),
        "com.exafunction.windsurf": AppQuirks(
            needsManualAccessibility: true,
            needsEnhancedUI: true,
            preferPasteStrategy: true,
            pasteSettleMS: 180
        ),
        "com.google.antigravity": AppQuirks(
            needsManualAccessibility: true,
            needsEnhancedUI: true,
            preferPasteStrategy: true,
            pasteSettleMS: 180
        ),

        // Chromium Browsers
        "com.google.Chrome": AppQuirks(
            needsManualAccessibility: true,
            needsEnhancedUI: true,
            preferPasteStrategy: true,
            pasteSettleMS: 150
        ),
        "company.thebrowser.Browser": AppQuirks( // Arc
            needsManualAccessibility: true,
            needsEnhancedUI: true,
            preferPasteStrategy: true,
            pasteSettleMS: 150
        ),
        "company.thebrowser.dia": AppQuirks(
            needsManualAccessibility: true,
            needsEnhancedUI: true,
            preferPasteStrategy: true,
            pasteSettleMS: 150
        ),
        "com.brave.Browser": AppQuirks(
            needsManualAccessibility: true,
            needsEnhancedUI: true,
            preferPasteStrategy: true,
            pasteSettleMS: 150
        ),
        "com.microsoft.edgemac": AppQuirks(
            needsManualAccessibility: true,
            needsEnhancedUI: true,
            preferPasteStrategy: true,
            pasteSettleMS: 150
        ),

        // WebKit & Firefox
        "com.apple.Safari": AppQuirks(
            needsManualAccessibility: false,
            needsEnhancedUI: false,
            preferPasteStrategy: true,
            pasteSettleMS: 130
        ),
        "org.mozilla.firefox": AppQuirks(
            needsManualAccessibility: true,
            needsEnhancedUI: false,
            preferPasteStrategy: true,
            pasteSettleMS: 150
        ),

        // Native macOS Apps
        "com.openai.chat": AppQuirks(
            needsManualAccessibility: false,
            needsEnhancedUI: false,
            preferPasteStrategy: false,
            pasteSettleMS: 130
        ),
        "com.apple.TextEdit": AppQuirks(
            needsManualAccessibility: false,
            needsEnhancedUI: false,
            preferPasteStrategy: false,
            pasteSettleMS: 120
        ),
        "com.apple.Notes": AppQuirks(
            needsManualAccessibility: false,
            needsEnhancedUI: false,
            preferPasteStrategy: true,
            pasteSettleMS: 140
        ),
        "com.apple.dt.Xcode": AppQuirks(
            needsManualAccessibility: false,
            needsEnhancedUI: false,
            preferPasteStrategy: false,
            pasteSettleMS: 130
        ),
    ]

    public static func quirks(for bundleID: String?) -> AppQuirks {
        guard let bundleID, let known = table[bundleID] else {
            // Safe conservative defaults for unlisted Electron/custom apps.
            return AppQuirks(
                needsManualAccessibility: true,
                needsEnhancedUI: true,
                preferPasteStrategy: true,
                pasteSettleMS: 160
            )
        }
        return known
    }
}
#endif
