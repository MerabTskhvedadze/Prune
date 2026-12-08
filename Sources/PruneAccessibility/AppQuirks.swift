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
    /// Whether this app frequently omits `kAXValueChangedNotification` and benefits from keyUp-assisted snapshots.
    public var useKeyUpAssist: Bool

    public init(
        needsManualAccessibility: Bool = false,
        needsEnhancedUI: Bool = false,
        preferPasteStrategy: Bool = false,
        pasteSettleMS: Int = 140,
        useKeyUpAssist: Bool = false
    ) {
        self.needsManualAccessibility = needsManualAccessibility
        self.needsEnhancedUI = needsEnhancedUI
        self.preferPasteStrategy = preferPasteStrategy
        self.pasteSettleMS = pasteSettleMS
        self.useKeyUpAssist = useKeyUpAssist
    }
}

public enum AppQuirksRegistry {
    private static let table: [String: AppQuirks] = [
        // Electron AI Apps & IDEs
        "com.anthropic.claudefordesktop": AppQuirks(
            needsManualAccessibility: true,
            needsEnhancedUI: true,
            preferPasteStrategy: true,
            pasteSettleMS: 180,
            useKeyUpAssist: true
        ),
        "com.todesktop.230313mzl4w4u92": AppQuirks( // Cursor
            needsManualAccessibility: true,
            needsEnhancedUI: true,
            preferPasteStrategy: true,
            pasteSettleMS: 180,
            useKeyUpAssist: true
        ),
        "com.microsoft.VSCode": AppQuirks(
            needsManualAccessibility: true,
            needsEnhancedUI: true,
            preferPasteStrategy: true,
            pasteSettleMS: 180,
            useKeyUpAssist: true
        ),
        "com.microsoft.VSCodeInsiders": AppQuirks(
            needsManualAccessibility: true,
            needsEnhancedUI: true,
            preferPasteStrategy: true,
            pasteSettleMS: 180,
            useKeyUpAssist: true
        ),
        "com.exafunction.windsurf": AppQuirks(
            needsManualAccessibility: true,
            needsEnhancedUI: true,
            preferPasteStrategy: true,
            pasteSettleMS: 180,
            useKeyUpAssist: true
        ),
        "com.google.antigravity": AppQuirks(
            needsManualAccessibility: true,
            needsEnhancedUI: true,
            preferPasteStrategy: true,
            pasteSettleMS: 180,
            useKeyUpAssist: true
        ),

        // Chromium Browsers
        "com.google.Chrome": AppQuirks(
            needsManualAccessibility: true,
            needsEnhancedUI: true,
            preferPasteStrategy: true,
            pasteSettleMS: 150,
            useKeyUpAssist: true
        ),
        "company.thebrowser.Browser": AppQuirks( // Arc
            needsManualAccessibility: true,
            needsEnhancedUI: true,
            preferPasteStrategy: true,
            pasteSettleMS: 150,
            useKeyUpAssist: true
        ),
        "company.thebrowser.dia": AppQuirks(
            needsManualAccessibility: true,
            needsEnhancedUI: true,
            preferPasteStrategy: true,
            pasteSettleMS: 150,
            useKeyUpAssist: true
        ),
        "com.brave.Browser": AppQuirks(
            needsManualAccessibility: true,
            needsEnhancedUI: true,
            preferPasteStrategy: true,
            pasteSettleMS: 150,
            useKeyUpAssist: true
        ),
        "com.microsoft.edgemac": AppQuirks(
            needsManualAccessibility: true,
            needsEnhancedUI: true,
            preferPasteStrategy: true,
            pasteSettleMS: 150,
            useKeyUpAssist: true
        ),

        // WebKit & Firefox
        "com.apple.Safari": AppQuirks(
            needsManualAccessibility: false,
            needsEnhancedUI: false,
            preferPasteStrategy: true,
            pasteSettleMS: 130,
            useKeyUpAssist: true
        ),
        "org.mozilla.firefox": AppQuirks(
            needsManualAccessibility: true,
            needsEnhancedUI: false,
            preferPasteStrategy: true,
            pasteSettleMS: 150,
            useKeyUpAssist: true
        ),

        // Native macOS Apps
        "com.openai.chat": AppQuirks(
            needsManualAccessibility: false,
            needsEnhancedUI: false,
            preferPasteStrategy: false,
            pasteSettleMS: 130,
            useKeyUpAssist: true
        ),
        "com.apple.TextEdit": AppQuirks(
            needsManualAccessibility: false,
            needsEnhancedUI: false,
            preferPasteStrategy: false,
            pasteSettleMS: 120,
            useKeyUpAssist: false
        ),
        "com.apple.Notes": AppQuirks(
            needsManualAccessibility: false,
            needsEnhancedUI: false,
            preferPasteStrategy: true,
            pasteSettleMS: 140,
            useKeyUpAssist: false
        ),
        "com.apple.dt.Xcode": AppQuirks(
            needsManualAccessibility: false,
            needsEnhancedUI: false,
            preferPasteStrategy: false,
            pasteSettleMS: 130,
            useKeyUpAssist: false
        ),
    ]

    public static func quirks(for bundleID: String?) -> AppQuirks {
        guard let bundleID, let known = table[bundleID] else {
            // Safe conservative defaults for unlisted Electron/custom apps.
            return AppQuirks(
                needsManualAccessibility: true,
                needsEnhancedUI: true,
                preferPasteStrategy: true,
                pasteSettleMS: 160,
                useKeyUpAssist: true
            )
        }
        return known
    }
}
#endif
