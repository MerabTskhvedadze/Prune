#if os(macOS)
import AppKit
import Observation
import PruneAccessibility
import PruneCore
import PruneEngine
import PruneUI
import SwiftUI

/// Main coordinator connecting Accessibility text observation, two-tier local compression,
/// the floating caret suggestion pill, dynamic Tab/Esc interception, and in-place replacement.
@MainActor
@Observable
public final class AppController: PruneAppViewModel {

    // MARK: - Observable State

    public var isEnabled: Bool {
        didSet {
            store.saveIsEnabled(isEnabled)
            syncWatcherState()
        }
    }

    public private(set) var isAccessibilityTrusted: Bool
    public private(set) var activeAppName: String?
    public private(set) var activeAppBundleID: String?
    public private(set) var activeAppPolicy: AppPolicyDecision = .notAllowlisted
    public private(set) var liveFieldDiagnostic: String?

    public var allowlistedBundleIDs: Set<String> {
        didSet {
            store.saveAllowlistedBundleIDs(allowlistedBundleIDs)
            syncWatcherPolicy()
        }
    }

    public var addedAISites: [String] {
        didSet {
            store.saveAddedAISites(addedAISites)
            syncWatcherPolicy()
        }
    }

    public var minReductionPercent: Int {
        didSet {
            store.saveMinReductionPercent(minReductionPercent)
            rebuildCoordinator()
        }
    }

    public var enabledCategories: Set<RuleCategory> {
        didSet {
            store.saveEnabledCategories(enabledCategories)
            rebuildCoordinator()
        }
    }

    public var tier2Preference: Tier2BackendPreference {
        didSet {
            store.saveTier2Preference(tier2Preference)
            refreshTier2Availability()
        }
    }

    public var tier2PauseDelayMS: Int {
        didSet { store.saveTier2PauseDelayMS(tier2PauseDelayMS) }
    }

    public var ollamaModel: String {
        didSet {
            store.saveOllamaModel(ollamaModel)
            rebuildCoordinator()
        }
    }

    public var ollamaPort: Int {
        didSet {
            store.saveOllamaPort(ollamaPort)
            rebuildCoordinator()
        }
    }

    public private(set) var appleModelsStatus: String = "Checking…"
    public private(set) var ollamaStatus: String = "Checking…"

    public private(set) var sessionRewritesAccepted: Int = 0
    public private(set) var sessionTokensSaved: Int = 0
    public private(set) var sessionOriginalTokens: Int = 0
    public private(set) var lastStatusMessage: String?

    public private(set) var coordinator: CompressionCoordinator

    // MARK: - Private Subsystems

    private let store: PreferencesStore
    private let watcher: LiveTextWatcher
    private let keyInterceptor: SuggestionKeyInterceptor
    private var trustMonitor: AXTrustMonitor?

    private var currentSnapshot: TextFieldSnapshot?
    private var currentSuggestion: CompressionSuggestion?
    private var suppressedOriginalText: String?
    private var tier2Task: Task<Void, Never>?

    private var settingsWindow: NSWindow?
    private var playgroundWindow: NSWindow?

    public init(store: PreferencesStore = PreferencesStore()) {
        self.store = store
        let enabled = store.loadIsEnabled()
        let allowlist = store.loadAllowlistedBundleIDs()
        let addedSites = store.loadAddedAISites()
        let minPct = store.loadMinReductionPercent()
        let categories = store.loadEnabledCategories()
        let tier2Pref = store.loadTier2Preference()
        let pauseDelay = store.loadTier2PauseDelayMS()
        let model = store.loadOllamaModel()
        let port = store.loadOllamaPort()

        self.isEnabled = enabled
        self.isAccessibilityTrusted = AXPermissions.isTrusted()
        self.allowlistedBundleIDs = allowlist
        self.addedAISites = addedSites
        self.minReductionPercent = minPct
        self.enabledCategories = categories
        self.tier2Preference = tier2Pref
        self.tier2PauseDelayMS = pauseDelay
        self.ollamaModel = model
        self.ollamaPort = port

        self.coordinator = Self.makeCoordinator(
            minReductionPercent: minPct,
            enabledCategories: categories,
            ollamaModel: model,
            ollamaPort: port
        )
        self.watcher = LiveTextWatcher(
            policyConfig: LiveTextWatcher.PolicyConfig(
                allowlistedBundleIDs: allowlist,
                aiSites: AppPolicy.defaultAISites + addedSites
            )
        )
        self.keyInterceptor = SuggestionKeyInterceptor()

        wireCallbacks()
    }

    // MARK: - Lifecycle

    public func start() {
        trustMonitor = AXTrustMonitor { [weak self] trusted in
            guard let self else { return }
            self.isAccessibilityTrusted = trusted
            self.syncWatcherState()
        }
        trustMonitor?.start()

        keyInterceptor.registerManualTrigger { [weak self] in
            self?.triggerManualCompression()
        }

        syncWatcherState()
        refreshTier2Availability()
    }

    public func shutdown() {
        tier2Task?.cancel()
        tier2Task = nil
        dismissActiveSuggestion(suppressSameText: false)
        keyInterceptor.disarmAll()
        watcher.stop()
        trustMonitor?.stop()
    }

    // MARK: - User Actions (`PruneAppViewModel`)

    public func requestAccessibilityPermission() {
        let trusted = AXPermissions.requestAccess(prompt: true)
        isAccessibilityTrusted = trusted
        if !trusted {
            AXPermissions.openSystemSettings()
        }
        syncWatcherState()
    }

    public func openAccessibilitySettings() {
        AXPermissions.openSystemSettings()
    }

    public func toggleAllowlist(for bundleID: String) {
        guard !AppPolicy.isDeniedPasswordManager(bundleID: bundleID),
              !AppPolicy.isKnownTerminal(bundleID: bundleID)
        else { return }
        if allowlistedBundleIDs.contains(bundleID) {
            allowlistedBundleIDs.remove(bundleID)
        } else {
            allowlistedBundleIDs.insert(bundleID)
        }
    }

    public func refreshTier2Availability() {
        let currentCoordinator = coordinator
        Task {
            let apple = await currentCoordinator.foundationModels.availability()
            let ollama = await currentCoordinator.ollama.availability()
            await MainActor.run {
                self.appleModelsStatus = apple.statusDescription
                self.ollamaStatus = ollama.statusDescription
            }
        }
    }

    public func resetSessionStats() {
        sessionRewritesAccepted = 0
        sessionTokensSaved = 0
        sessionOriginalTokens = 0
        lastStatusMessage = nil
    }

    public func openPlaygroundWindow() {
        if let window = playgroundWindow {
            window.makeKeyAndOrderFront(nil)
            NSApp.activate()
            return
        }
        let hosting = NSHostingController(rootView: PromptPlaygroundView(model: self))
        let window = NSWindow(contentViewController: hosting)
        window.title = "Prune — Prompt Playground"
        window.styleMask = [.titled, .closable, .miniaturizable, .resizable]
        window.setContentSize(NSSize(width: 580, height: 470))
        window.center()
        window.isReleasedWhenClosed = false
        playgroundWindow = window
        window.makeKeyAndOrderFront(nil)
        NSApp.activate()
    }

    public func openSettingsWindow() {
        if let window = settingsWindow {
            window.makeKeyAndOrderFront(nil)
            NSApp.activate()
            return
        }
        let hosting = NSHostingController(rootView: SettingsView(model: self))
        let window = NSWindow(contentViewController: hosting)
        window.title = "Prune Settings"
        window.styleMask = [.titled, .closable]
        window.setContentSize(NSSize(width: 520, height: 430))
        window.center()
        window.isReleasedWhenClosed = false
        settingsWindow = window
        window.makeKeyAndOrderFront(nil)
        NSApp.activate()
    }

    public func quitApp() {
        shutdown()
        NSApp.terminate(nil)
    }

    // MARK: - Live Pipeline

    private func wireCallbacks() {
        watcher.onActiveAppChanged = { [weak self] bundleID, appName, decision in
            guard let self else { return }
            // Keep the last non-Prune app visible in the menu bar popover so clicking the menu bar
            // icon still lets the user allowlist the app they were just working in.
            if decision != .deniedSelf {
                self.activeAppBundleID = bundleID
                self.activeAppName = appName
                self.activeAppPolicy = decision
                switch decision {
                case .allowed:
                    self.liveFieldDiagnostic = "Waiting for editable text field…"
                case .deniedPasswordManager:
                    self.liveFieldDiagnostic = "Blocked for security (password manager)"
                case .deniedTerminal:
                    self.liveFieldDiagnostic = "Terminals are not supported yet"
                case .notAllowlisted:
                    self.liveFieldDiagnostic = "Click Add AI app if this app is an AI session"
                case .deniedSelf:
                    break
                }
            }
        }

        watcher.onReadDiagnostic = { [weak self] result in
            guard let self else { return }
            switch result {
            case .snapshot(let snap):
                self.liveFieldDiagnostic = "Reading \(snap.elementRole) (\(snap.text.count) chars)"
            case .noFocusedElement:
                self.liveFieldDiagnostic = "No focused Accessibility element"
            case .secureFieldBlocked:
                self.liveFieldDiagnostic = "Secure password field (blocked)"
            case .notAISite:
                self.liveFieldDiagnostic = "Not an AI site"
            case .notEditable(let role):
                self.liveFieldDiagnostic = "Focused \(role) is not an editable text field"
            case .emptyText(let role):
                self.liveFieldDiagnostic = "Watching \(role) (empty)"
            case .unreadableText(let role):
                self.liveFieldDiagnostic = "\(role) does not expose AX text (GPU/canvas surface)"
            }
        }

        watcher.onContextInvalidated = { [weak self] in
            self?.tier2Task?.cancel()
            self?.dismissActiveSuggestion(suppressSameText: false)
        }

        watcher.onSnapshot = { [weak self] snapshot in
            self?.handleSnapshot(snapshot)
        }
    }

    private func handleSnapshot(_ snapshot: TextFieldSnapshot) {
        guard isEnabled, isAccessibilityTrusted else {
            dismissActiveSuggestion(suppressSameText: false)
            return
        }

        // Tab has its own meaning in these apps, so a pill shows only after ⌥⌘P.
        // A pill from ⌥⌘P stays until the text changes.
        if AppPolicy.isManualTriggerOnly(bundleID: snapshot.bundleID) {
            if let shown = currentSnapshot, shown.text != snapshot.text {
                dismissActiveSuggestion(suppressSameText: false)
            }
            if currentSuggestion == nil {
                liveFieldDiagnostic = "Manual mode in this app: press ⌥⌘P to compress"
            }
            return
        }

        tier2Task?.cancel()

        // Tier 1 (< 5ms deterministic pass)
        let tier1 = coordinator.analyzeTier1(
            bufferText: snapshot.text,
            caretUTF16Offset: snapshot.selectedRange.location,
            bufferWindowUTF16Offset: snapshot.windowUTF16Offset
        )

        // If the user pressed Esc on this exact text (a paragraph or the full buffer), stay quiet until they edit it.
        if let suppressedOriginalText {
            if tier1?.originalText == suppressedOriginalText
                || snapshot.text.trimmingCharacters(in: .whitespacesAndNewlines) == suppressedOriginalText
            {
                return
            }
            self.suppressedOriginalText = nil
        }

        if let suggestion = tier1 {
            liveFieldDiagnostic = "Suggestion active (\(suggestion.savings.formattedBadge))"
            present(suggestion: suggestion, for: snapshot)
        } else {
            liveFieldDiagnostic = "Reading \(snapshot.elementRole) (\(snapshot.text.count) chars · no filler)"
            dismissActiveSuggestion(suppressSameText: false)
        }

        // Optional Tier 2 semantic pass after typing pause (~600ms) when enabled in Settings.
        if tier2Preference != .off {
            scheduleTier2Pass(for: snapshot)
        }
    }

    private func scheduleTier2Pass(for snapshot: TextFieldSnapshot) {
        let delayMS = tier2PauseDelayMS
        let preference = tier2Preference
        let currentCoordinator = coordinator
        let capturedText = snapshot.text
        let targetSpan = UTF16Span(
            location: snapshot.windowUTF16Offset,
            length: capturedText.utf16.count
        )

        tier2Task = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(delayMS))
            guard !Task.isCancelled else { return }

            let tier2Suggestion = await currentCoordinator.analyzeTier2(
                text: capturedText,
                targetUTF16Span: targetSpan,
                preference: preference
            )
            guard !Task.isCancelled, let tier2Suggestion else { return }

            await MainActor.run { [weak self] in
                guard let self, self.isEnabled, !Task.isCancelled,
                      tier2Suggestion.originalText != self.suppressedOriginalText
                else { return }
                // Only upgrade the pill if Tier 2 beat any active Tier 1 suggestion.
                if let existing = self.currentSuggestion,
                   existing.originalText == tier2Suggestion.originalText,
                   tier2Suggestion.savings.savedTokens <= existing.savings.savedTokens
                {
                    return
                }
                self.present(suggestion: tier2Suggestion, for: snapshot)
            }
        }
    }

    private func triggerManualCompression() {
        guard isEnabled, isAccessibilityTrusted else { return }
        guard let snapshot = watcher.readSnapshotNow() else { return }
        suppressedOriginalText = nil

        if let tier1 = coordinator.analyzeTier1(
            bufferText: snapshot.text,
            caretUTF16Offset: snapshot.selectedRange.location,
            bufferWindowUTF16Offset: snapshot.windowUTF16Offset
        ) {
            present(suggestion: tier1, for: snapshot)
        }

        if tier2Preference != .off {
            tier2Task?.cancel()
            let preference = tier2Preference
            let currentCoordinator = coordinator
            let span = UTF16Span(
                location: snapshot.windowUTF16Offset,
                length: snapshot.text.utf16.count
            )
            tier2Task = Task { [weak self] in
                if let tier2 = await currentCoordinator.analyzeTier2(
                    text: snapshot.text,
                    targetUTF16Span: span,
                    preference: preference
                ) {
                    await MainActor.run {
                        guard !Task.isCancelled, let self, self.isEnabled else { return }
                        self.present(suggestion: tier2, for: snapshot)
                    }
                }
            }
        }
    }

    private func present(suggestion: CompressionSuggestion, for snapshot: TextFieldSnapshot) {
        currentSnapshot = snapshot
        currentSuggestion = suggestion

        FloatingSuggestionPanel.shared.present(
            suggestion: suggestion,
            caretRectCG: snapshot.caretRectCG,
            fallbackElementFrameCG: snapshot.elementFrameCG,
            onAccept: { [weak self] in
                self?.acceptActiveSuggestion()
            },
            onDismiss: { [weak self] in
                self?.dismissActiveSuggestion(suppressSameText: true)
            }
        )

        keyInterceptor.armSuggestionKeys(
            onAccept: { [weak self] in
                self?.acceptActiveSuggestion()
            },
            onDismiss: { [weak self] in
                self?.dismissActiveSuggestion(suppressSameText: true)
            }
        )
    }

    private func acceptActiveSuggestion() {
        guard let suggestion = currentSuggestion, let snapshot = currentSnapshot else {
            dismissActiveSuggestion(suppressSameText: false)
            return
        }

        // Release Tab/Esc and close the pill BEFORE mutating the target field.
        dismissActiveSuggestion(suppressSameText: false)
        watcher.suppressObservation(forMilliseconds: 360)

        Task {
            let outcome = await TextReplacementEngine.replace(suggestion: suggestion, in: snapshot)
            switch outcome {
            case .replacedViaAX, .replacedViaClipboardFallback:
                sessionRewritesAccepted += 1
                sessionTokensSaved += suggestion.savings.savedTokens
                sessionOriginalTokens += suggestion.savings.originalTokens
                let mode = outcome == .replacedViaAX ? "AX" : "paste"
                lastStatusMessage = "Trimmed \(suggestion.savings.formattedBadge) in \(snapshot.appName) (\(mode))."
            case .pastedUnverified:
                lastStatusMessage = "Pasted into \(snapshot.appName), but could not confirm the result."
            case .abortedTextChanged:
                lastStatusMessage = "Skipped rewrite: text changed before Tab."
            case .failed:
                lastStatusMessage = "Could not write to \(snapshot.appName) text field."
            }
        }
    }

    private func dismissActiveSuggestion(suppressSameText: Bool) {
        if suppressSameText, let original = currentSuggestion?.originalText {
            suppressedOriginalText = original
        }
        // A Tier 2 result for a dismissed or accepted suggestion must not bring a pill back.
        tier2Task?.cancel()
        keyInterceptor.disarmSuggestionKeys()
        FloatingSuggestionPanel.shared.dismiss()
        currentSuggestion = nil
        currentSnapshot = nil
    }

    // MARK: - Helpers

    private func syncWatcherState() {
        if isEnabled && isAccessibilityTrusted {
            watcher.start()
        } else {
            tier2Task?.cancel()
            dismissActiveSuggestion(suppressSameText: false)
            watcher.stop()
        }
    }

    private func syncWatcherPolicy() {
        watcher.updatePolicy(
            LiveTextWatcher.PolicyConfig(
                allowlistedBundleIDs: allowlistedBundleIDs,
                aiSites: AppPolicy.defaultAISites + addedAISites
            )
        )
    }

    private func rebuildCoordinator() {
        coordinator = Self.makeCoordinator(
            minReductionPercent: minReductionPercent,
            enabledCategories: enabledCategories,
            ollamaModel: ollamaModel,
            ollamaPort: ollamaPort
        )
    }

    private static func makeCoordinator(
        minReductionPercent: Int,
        enabledCategories: Set<RuleCategory>,
        ollamaModel: String,
        ollamaPort: Int
    ) -> CompressionCoordinator {
        let tier1 = Tier1Linter(
            configuration: Tier1Configuration(
                minReductionPercent: minReductionPercent,
                enabledCategories: enabledCategories
            )
        )
        let ollama = OllamaProvider(
            configuration: OllamaConfiguration(
                host: "127.0.0.1",
                port: ollamaPort,
                model: ollamaModel
            )
        )
        return CompressionCoordinator(
            tier1: tier1,
            foundationModels: FoundationModelsProvider(),
            ollama: ollama
        )
    }
}
#endif
