#if os(macOS)
import AppKit
import ApplicationServices

/// Manages macOS Accessibility permission checks, prompts, and live trust observation.
@MainActor
public enum AXPermissions {

    /// Returns `true` when macOS has granted Accessibility access to this process.
    public static func isTrusted() -> Bool {
        AXIsProcessTrusted()
    }

    /// Checks Accessibility trust and optionally triggers the system prompt dialog.
    @discardableResult
    public static func requestAccess(prompt: Bool = true) -> Bool {
        // Use the literal key string to stay Swift 6 concurrency-safe across SDK versions.
        let options = ["AXTrustedCheckOptionPrompt": prompt] as CFDictionary
        return AXIsProcessTrustedWithOptions(options)
    }

    /// Opens System Settings directly to Privacy & Security -> Accessibility.
    public static func openSystemSettings() {
        guard let url = URL(
            string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"
        ) else {
            return
        }
        NSWorkspace.shared.open(url)
    }
}

/// Polls Accessibility trust state cleanly so Prune activates immediately once granted
/// without requiring the user to restart the app.
@MainActor
public final class AXTrustMonitor {
    private var timer: Timer?
    private var lastTrusted: Bool
    private let onChange: (Bool) -> Void

    public init(onChange: @escaping (Bool) -> Void) {
        self.lastTrusted = AXPermissions.isTrusted()
        self.onChange = onChange
    }

    public func start() {
        stop()
        scheduleTimer(interval: lastTrusted ? 8.0 : 1.0)
    }

    public func stop() {
        timer?.invalidate()
        timer = nil
    }

    public func refreshNow() {
        let current = AXPermissions.isTrusted()
        if current != lastTrusted {
            lastTrusted = current
            onChange(current)
            scheduleTimer(interval: current ? 8.0 : 1.0)
        }
    }

    private func scheduleTimer(interval: TimeInterval) {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.refreshNow()
            }
        }
    }
}
#endif
