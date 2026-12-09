#if os(macOS)
import Foundation
import PruneCore
import PruneEngine

/// Persists Prune's local preferences in `UserDefaults`.
@MainActor
public struct PreferencesStore {
    private enum Keys {
        static let isEnabled = "prune.isEnabled"
        // New key: a list stored by an older build can hold apps that are not AI sessions (Slack, terminals).
        static let allowlistedBundleIDs = "prune.aiAppBundleIDs"
        static let addedAISites = "prune.addedAISites"
        static let minReductionPercent = "prune.minReductionPercent"
        static let enabledCategories = "prune.enabledCategories"
        static let tier2Preference = "prune.tier2Preference"
        static let tier2PauseDelayMS = "prune.tier2PauseDelayMS"
        static let ollamaModel = "prune.ollamaModel"
        static let ollamaPort = "prune.ollamaPort"
    }

    private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    public func loadIsEnabled() -> Bool {
        defaults.object(forKey: Keys.isEnabled) as? Bool ?? true
    }

    public func saveIsEnabled(_ value: Bool) {
        defaults.set(value, forKey: Keys.isEnabled)
    }

    public func loadAllowlistedBundleIDs() -> Set<String> {
        if let saved = defaults.array(forKey: Keys.allowlistedBundleIDs) as? [String] {
            return Set(saved).filter(Self.canBeAllowlisted)
        }
        return AppPolicy.defaultAllowlistedBundleIDs
    }

    public func saveAllowlistedBundleIDs(_ ids: Set<String>) {
        let safe = ids.filter(Self.canBeAllowlisted)
        defaults.set(Array(safe).sorted(), forKey: Keys.allowlistedBundleIDs)
    }

    private static func canBeAllowlisted(_ bundleID: String) -> Bool {
        !AppPolicy.isDeniedPasswordManager(bundleID: bundleID) && !AppPolicy.isKnownTerminal(bundleID: bundleID)
    }

    public func loadAddedAISites() -> [String] {
        (defaults.array(forKey: Keys.addedAISites) as? [String] ?? []).compactMap(AppPolicy.normalizedSiteHost)
    }

    public func saveAddedAISites(_ sites: [String]) {
        defaults.set(sites, forKey: Keys.addedAISites)
    }

    public func loadMinReductionPercent() -> Int {
        let value = defaults.integer(forKey: Keys.minReductionPercent)
        return value > 0 ? value : 12
    }

    public func saveMinReductionPercent(_ value: Int) {
        defaults.set(value, forKey: Keys.minReductionPercent)
    }

    public func loadEnabledCategories() -> Set<RuleCategory> {
        if let raw = defaults.array(forKey: Keys.enabledCategories) as? [String] {
            let parsed = Set(raw.compactMap(RuleCategory.init(rawValue:)))
            if !parsed.isEmpty { return parsed }
        }
        return Set(RuleCategory.allCases)
    }

    public func saveEnabledCategories(_ categories: Set<RuleCategory>) {
        defaults.set(categories.map(\.rawValue), forKey: Keys.enabledCategories)
    }

    public func loadTier2Preference() -> Tier2BackendPreference {
        if let raw = defaults.string(forKey: Keys.tier2Preference),
           let pref = Tier2BackendPreference(rawValue: raw)
        {
            return pref
        }
        // Phase 1 defaults to Tier 1 deterministic (<5ms); users can enable Apple Intelligence / Ollama in Settings.
        return .off
    }

    public func saveTier2Preference(_ value: Tier2BackendPreference) {
        defaults.set(value.rawValue, forKey: Keys.tier2Preference)
    }

    public func loadTier2PauseDelayMS() -> Int {
        let value = defaults.integer(forKey: Keys.tier2PauseDelayMS)
        return value >= 300 ? value : 600
    }

    public func saveTier2PauseDelayMS(_ value: Int) {
        defaults.set(value, forKey: Keys.tier2PauseDelayMS)
    }

    public func loadOllamaModel() -> String {
        defaults.string(forKey: Keys.ollamaModel) ?? "qwen2.5:3b"
    }

    public func saveOllamaModel(_ value: String) {
        defaults.set(value, forKey: Keys.ollamaModel)
    }

    public func loadOllamaPort() -> Int {
        let value = defaults.integer(forKey: Keys.ollamaPort)
        return value > 0 ? value : 11434
    }

    public func saveOllamaPort(_ value: Int) {
        defaults.set(value, forKey: Keys.ollamaPort)
    }
}
#endif
