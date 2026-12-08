#if os(macOS)
import Foundation
import PruneCore
import PruneEngine

/// Snapshot of runtime state rendered by `MenuBarView` and `SettingsView`.
@MainActor
public protocol PruneAppViewModel: AnyObject, Observable {
    var isEnabled: Bool { get set }
    var isAccessibilityTrusted: Bool { get }
    var activeAppName: String? { get }
    var activeAppBundleID: String? { get }
    var activeAppPolicy: AppPolicyDecision { get }
    var liveFieldDiagnostic: String? { get }

    var allowlistedBundleIDs: Set<String> { get set }
    var allowAllNonDeniedApps: Bool { get set }
    var minReductionPercent: Int { get set }
    var enabledCategories: Set<RuleCategory> { get set }

    var tier2Preference: Tier2BackendPreference { get set }
    var tier2PauseDelayMS: Int { get set }
    var ollamaModel: String { get set }
    var ollamaPort: Int { get set }
    var appleModelsStatus: String { get }
    var ollamaStatus: String { get }

    var sessionRewritesAccepted: Int { get }
    var sessionTokensSaved: Int { get }
    var sessionOriginalTokens: Int { get }
    var lastStatusMessage: String? { get }

    var coordinator: CompressionCoordinator { get }

    func requestAccessibilityPermission()
    func openAccessibilitySettings()
    func toggleAllowlist(for bundleID: String)
    func refreshTier2Availability()
    func resetSessionStats()
    func openPlaygroundWindow()
    func openSettingsWindow()
    func quitApp()
}
#endif
