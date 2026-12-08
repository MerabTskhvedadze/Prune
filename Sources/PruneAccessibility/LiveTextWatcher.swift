#if os(macOS)
import AppKit
import ApplicationServices
import PruneCore

/// Watches the frontmost allowlisted macOS application using `NSWorkspace` and `AXObserver`
/// (with zero idle polling) and emits debounced `TextFieldSnapshot` updates as the user types.
@MainActor
public final class LiveTextWatcher {

    public struct PolicyConfig: Sendable, Equatable {
        public var allowlistedBundleIDs: Set<String>
        public var allowAllNonDeniedApps: Bool
        public var liveDebounceMS: Int

        public init(
            allowlistedBundleIDs: Set<String> = AppPolicy.defaultAllowlistedBundleIDs,
            allowAllNonDeniedApps: Bool = false,
            liveDebounceMS: Int = 110
        ) {
            self.allowlistedBundleIDs = allowlistedBundleIDs
            self.allowAllNonDeniedApps = allowAllNonDeniedApps
            self.liveDebounceMS = liveDebounceMS
        }
    }

    public var onSnapshot: ((TextFieldSnapshot) -> Void)?
    public var onContextInvalidated: (() -> Void)?
    public var onActiveAppChanged: ((_ bundleID: String?, _ appName: String?, _ decision: AppPolicyDecision) -> Void)?

    private var policyConfig: PolicyConfig
    private var isRunning = false
    private var activeApp: NSRunningApplication?
    private var activeObserver: AXObserver?
    private var activeObservedPID: pid_t?
    private var workspaceObserver: NSObjectProtocol?
    private var mouseMonitor: Any?
    private var keyUpMonitor: Any?
    private var debounceTask: Task<Void, Never>?
    private var suppressionDeadline: Date = .distantPast

    public init(policyConfig: PolicyConfig = PolicyConfig()) {
        self.policyConfig = policyConfig
    }

    deinit {
        // Explicit stop() should always be called by the owning controller on MainActor.
    }

    public func updatePolicy(_ newConfig: PolicyConfig) {
        policyConfig = newConfig
        guard isRunning else { return }
        attachToFrontmostApp()
    }

    /// Briefly ignores AX change notifications triggered by Prune's own in-place replacement.
    public func suppressObservation(forMilliseconds ms: Int) {
        suppressionDeadline = Date().addingTimeInterval(Double(ms) / 1000.0)
    }

    public func start() {
        guard !isRunning else { return }
        isRunning = true

        workspaceObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.attachToFrontmostApp()
            }
        }

        // Dismiss floating pills cleanly if the user clicks elsewhere.
        mouseMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.onContextInvalidated?()
            }
        }

        // Assist Electron/Chromium apps that occasionally omit `kAXValueChangedNotification`.
        // Only schedules a read if an allowlisted app requiring keyUp assist is currently frontmost.
        keyUpMonitor = NSEvent.addGlobalMonitorForEvents(matching: .keyUp) { [weak self] event in
            // Ignore Tab (48), Escape (53), and Return (36/76) — handled separately or commit prompt.
            let keyCode = event.keyCode
            if keyCode == 36 || keyCode == 76 {
                Task { @MainActor [weak self] in
                    self?.onContextInvalidated?()
                }
                return
            }
            if keyCode == 48 || keyCode == 53 {
                return
            }
            Task { @MainActor [weak self] in
                guard let self, let bundleID = self.activeApp?.bundleIdentifier else { return }
                let quirks = AppQuirksRegistry.quirks(for: bundleID)
                if quirks.useKeyUpAssist {
                    self.scheduleSnapshotRead()
                }
            }
        }

        attachToFrontmostApp()
    }

    public func stop() {
        isRunning = false
        debounceTask?.cancel()
        debounceTask = nil

        if let workspaceObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(workspaceObserver)
            self.workspaceObserver = nil
        }
        if let mouseMonitor {
            NSEvent.removeMonitor(mouseMonitor)
            self.mouseMonitor = nil
        }
        if let keyUpMonitor {
            NSEvent.removeMonitor(keyUpMonitor)
            self.keyUpMonitor = nil
        }
        detachAXObserver()
        activeApp = nil
    }

    /// Forces an immediate read of the currently focused element (e.g., on manual hotkey).
    public func readSnapshotNow() -> TextFieldSnapshot? {
        guard isRunning, AXPermissions.isTrusted(), let app = activeApp else {
            return nil
        }
        let decision = AppPolicy.evaluate(
            bundleID: app.bundleIdentifier,
            allowlistedBundleIDs: policyConfig.allowlistedBundleIDs,
            allowAllNonDeniedApps: policyConfig.allowAllNonDeniedApps
        )
        guard decision == .allowed else { return nil }
        return FocusedElementReader.snapshot(for: app)
    }

    // MARK: - App Switching & AXObserver Lifecycle

    private func attachToFrontmostApp() {
        debounceTask?.cancel()
        detachAXObserver()
        onContextInvalidated?()

        guard isRunning, AXPermissions.isTrusted() else {
            activeApp = nil
            return
        }

        guard let frontmost = NSWorkspace.shared.frontmostApplication else {
            activeApp = nil
            onActiveAppChanged?(nil, nil, .notAllowlisted)
            return
        }

        let bundleID = frontmost.bundleIdentifier
        let appName = frontmost.localizedName
        let decision = AppPolicy.evaluate(
            bundleID: bundleID,
            allowlistedBundleIDs: policyConfig.allowlistedBundleIDs,
            allowAllNonDeniedApps: policyConfig.allowAllNonDeniedApps
        )
        onActiveAppChanged?(bundleID, appName, decision)

        guard decision == .allowed else {
            activeApp = nil
            return
        }

        activeApp = frontmost
        let pid = frontmost.processIdentifier
        FocusedElementReader.primeAccessibility(pid: pid, bundleID: bundleID)
        installAXObserver(for: pid)
        scheduleSnapshotRead(delayMS: 180)
    }

    private func installAXObserver(for pid: pid_t) {
        var observer: AXObserver?
        let callback: AXObserverCallback = { _, _, notification, refcon in
            guard let refcon else { return }
            let name = notification as String
            MainActor.assumeIsolated {
                let watcher = Unmanaged<LiveTextWatcher>.fromOpaque(refcon).takeUnretainedValue()
                watcher.handleAXNotification(name)
            }
        }

        guard AXObserverCreate(pid, callback, &observer) == .success, let observer else {
            return
        }

        let appElement = AXUIElementCreateApplication(pid)
        let refcon = Unmanaged.passUnretained(self).toOpaque()
        let notifications: [String] = [
            kAXFocusedUIElementChangedNotification,
            kAXValueChangedNotification,
            kAXSelectedTextChangedNotification,
            kAXWindowMovedNotification,
            kAXWindowResizedNotification,
        ]
        for notif in notifications {
            AXObserverAddNotification(observer, appElement, notif as CFString, refcon)
        }

        CFRunLoopAddSource(
            CFRunLoopGetMain(),
            AXObserverGetRunLoopSource(observer),
            .defaultMode
        )

        activeObserver = observer
        activeObservedPID = pid
    }

    private func detachAXObserver() {
        guard let observer = activeObserver else { return }
        if let pid = activeObservedPID {
            let appElement = AXUIElementCreateApplication(pid)
            let notifications: [String] = [
                kAXFocusedUIElementChangedNotification,
                kAXValueChangedNotification,
                kAXSelectedTextChangedNotification,
                kAXWindowMovedNotification,
                kAXWindowResizedNotification,
            ]
            for notif in notifications {
                AXObserverRemoveNotification(observer, appElement, notif as CFString)
            }
        }
        CFRunLoopRemoveSource(
            CFRunLoopGetMain(),
            AXObserverGetRunLoopSource(observer),
            .defaultMode
        )
        activeObserver = nil
        activeObservedPID = nil
    }

    private func handleAXNotification(_ name: String) {
        guard isRunning, Date() >= suppressionDeadline else { return }

        if name == kAXWindowMovedNotification || name == kAXWindowResizedNotification {
            onContextInvalidated?()
            return
        }

        if name == kAXFocusedUIElementChangedNotification {
            onContextInvalidated?()
        }

        scheduleSnapshotRead()
    }

    private func scheduleSnapshotRead(delayMS: Int? = nil) {
        debounceTask?.cancel()
        let delay = delayMS ?? policyConfig.liveDebounceMS
        debounceTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(delay))
            guard !Task.isCancelled else { return }
            self?.performSnapshotRead()
        }
    }

    private func performSnapshotRead() {
        guard isRunning, Date() >= suppressionDeadline, let app = activeApp else {
            return
        }
        guard let snapshot = FocusedElementReader.snapshot(for: app) else {
            onContextInvalidated?()
            return
        }
        onSnapshot?(snapshot)
    }
}
#endif
