#if os(macOS)
import AppKit
import ApplicationServices
import PruneCore

/// Watches the frontmost allowlisted macOS application using `NSWorkspace`, dual-level `AXObserver`
/// (app + focused element), and a 280 ms typing-activity check for Electron/Chromium apps that omit
/// `kAXValueChangedNotification`. The check reads AX only within 1.5 s of a key press.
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
    public var onReadDiagnostic: ((AXReadResult) -> Void)?
    public var onContextInvalidated: (() -> Void)?
    public var onActiveAppChanged: ((_ bundleID: String?, _ appName: String?, _ decision: AppPolicyDecision) -> Void)?

    private var policyConfig: PolicyConfig
    private var isRunning = false
    private var activeApp: NSRunningApplication?
    private var activeObserver: AXObserver?
    private var activeObservedPID: pid_t?
    private var observedFocusedElement: AXUIElement?
    private var workspaceObserver: NSObjectProtocol?
    private var mouseMonitor: Any?
    private var keyUpMonitor: Any?
    private var debounceTask: Task<Void, Never>?
    private var typingSafetyNetTask: Task<Void, Never>?
    private var suppressionDeadline: Date = .distantPast
    private var lastDeliveredText: String?
    private var lastDeliveredCaret: Int?

    public init(policyConfig: PolicyConfig = PolicyConfig()) {
        self.policyConfig = policyConfig
    }

    public func updatePolicy(_ newConfig: PolicyConfig) {
        policyConfig = newConfig
        guard isRunning else { return }
        attachToFrontmostApp()
    }

    /// Briefly ignores AX change notifications triggered by Prune's own in-place replacement.
    public func suppressObservation(forMilliseconds ms: Int) {
        suppressionDeadline = Date().addingTimeInterval(Double(ms) / 1000.0)
        lastDeliveredText = nil
        lastDeliveredCaret = nil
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

        // Dismiss floating pills cleanly if the user clicks elsewhere, without clobbering
        // diagnostics when clicking Prune's own menu bar icon.
        mouseMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            Task { @MainActor [weak self] in
                let clickPoint = NSEvent.mouseLocation
                let inMenuBar = NSScreen.screens.contains { screen in
                    screen.frame.contains(clickPoint) && clickPoint.y >= screen.frame.maxY - 36
                }
                self?.onContextInvalidated?()
                if !inMenuBar {
                    self?.scheduleSnapshotRead(delayMS: 220)
                }
            }
        }

        // Fast keyUp trigger for Electron/Chromium apps when global key events are delivered.
        keyUpMonitor = NSEvent.addGlobalMonitorForEvents(matching: .keyUp) { [weak self] event in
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
                guard let self, self.activeApp != nil else { return }
                self.scheduleSnapshotRead()
            }
        }

        attachToFrontmostApp()
    }

    public func stop() {
        isRunning = false
        debounceTask?.cancel()
        debounceTask = nil
        typingSafetyNetTask?.cancel()
        typingSafetyNetTask = nil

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
        lastDeliveredText = nil
        lastDeliveredCaret = nil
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
        typingSafetyNetTask?.cancel()
        detachAXObserver()
        lastDeliveredText = nil
        lastDeliveredCaret = nil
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
        startTypingActivitySafetyNet()

        // Chromium/Electron builds its AX tree asynchronously right after AXManualAccessibility is set,
        // so wait briefly before the first read. That read binds the element-level notifications.
        scheduleSnapshotRead(delayMS: 220)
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

    /// Also registers `AXValueChanged` and `AXSelectedTextChanged` directly on the text element that
    /// the reader resolved (in Electron the raw focused element can be the window), because many
    /// Cocoa, WebKit, and Electron controls do not bubble these to `AXApplication`.
    private func observeFocusedElement(_ focused: AXUIElement) {
        guard let observer = activeObserver else { return }
        if let observedFocusedElement, CFEqual(observedFocusedElement, focused) { return }
        detachFocusedElementNotifications()

        let refcon = Unmanaged.passUnretained(self).toOpaque()
        AXObserverAddNotification(observer, focused, kAXValueChangedNotification as CFString, refcon)
        AXObserverAddNotification(observer, focused, kAXSelectedTextChangedNotification as CFString, refcon)
        observedFocusedElement = focused
    }

    private func detachFocusedElementNotifications() {
        guard let observer = activeObserver, let focused = observedFocusedElement else { return }
        AXObserverRemoveNotification(observer, focused, kAXValueChangedNotification as CFString)
        AXObserverRemoveNotification(observer, focused, kAXSelectedTextChangedNotification as CFString)
        observedFocusedElement = nil
    }

    private func detachAXObserver() {
        detachFocusedElementNotifications()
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

    /// Safety net for Electron/Chromium/WebKit apps whose AX implementations drop
    /// `kAXValueChangedNotification`. Only reads AX when macOS reports a key press within the last 1.5s,
    /// and skips downstream work unless text or caret actually changed.
    private func startTypingActivitySafetyNet() {
        typingSafetyNetTask?.cancel()
        typingSafetyNetTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(280))
                guard !Task.isCancelled, let self, self.isRunning, self.activeApp != nil else { continue }
                guard Date() >= self.suppressionDeadline else { continue }

                let secondsSinceKeyDown = CGEventSource.secondsSinceLastEventType(
                    .combinedSessionState,
                    eventType: .keyDown
                )
                if secondsSinceKeyDown < 1.5 {
                    self.performSnapshotRead(onlyIfChanged: true)
                }
            }
        }
    }

    private func handleAXNotification(_ name: String) {
        guard isRunning, Date() >= suppressionDeadline else { return }

        if name == kAXWindowMovedNotification || name == kAXWindowResizedNotification {
            onContextInvalidated?()
            return
        }

        if name == kAXFocusedUIElementChangedNotification {
            lastDeliveredText = nil
            lastDeliveredCaret = nil
            onContextInvalidated?()
            detachFocusedElementNotifications()
        }

        scheduleSnapshotRead()
    }

    private func scheduleSnapshotRead(delayMS: Int? = nil) {
        debounceTask?.cancel()
        let delay = delayMS ?? policyConfig.liveDebounceMS
        debounceTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(delay))
            guard !Task.isCancelled else { return }
            self?.performSnapshotRead(onlyIfChanged: false)
        }
    }

    private func performSnapshotRead(onlyIfChanged: Bool) {
        guard isRunning, Date() >= suppressionDeadline, let app = activeApp else {
            return
        }
        let result = FocusedElementReader.inspect(for: app)
        onReadDiagnostic?(result)

        switch result {
        case .snapshot(let snapshot):
            if onlyIfChanged,
               snapshot.text == lastDeliveredText,
               snapshot.selectedRange.location == lastDeliveredCaret
            {
                return
            }
            observeFocusedElement(snapshot.element)
            lastDeliveredText = snapshot.text
            lastDeliveredCaret = snapshot.selectedRange.location
            onSnapshot?(snapshot)
        case .noFocusedElement, .secureFieldBlocked, .notEditable, .emptyText, .unreadableText:
            if lastDeliveredText != nil {
                lastDeliveredText = nil
                lastDeliveredCaret = nil
                onContextInvalidated?()
            }
        }
    }
}
#endif
