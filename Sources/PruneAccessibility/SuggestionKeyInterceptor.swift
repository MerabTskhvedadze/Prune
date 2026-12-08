#if os(macOS)
import AppKit
import Carbon.HIToolbox

/// Dynamically intercepts bare `Tab` (accept) and `Esc` (dismiss) ONLY while a floating
/// suggestion pill is visible, plus an optional global manual-compress shortcut (`⌥⌘P`).
///
/// Uses Carbon `RegisterEventHotKey` so Prune can consume `Tab`/`Esc` cleanly without
/// requiring Input Monitoring permissions or interfering with normal typing when no pill is shown.
@MainActor
public final class SuggestionKeyInterceptor {

    public struct Shortcut: Sendable, Equatable {
        public let keyCode: UInt32
        public let modifiers: UInt32

        public init(keyCode: UInt32, modifiers: UInt32) {
            self.keyCode = keyCode
            self.modifiers = modifiers
        }

        public static let acceptTab = Shortcut(keyCode: UInt32(kVK_Tab), modifiers: 0)
        public static let dismissEsc = Shortcut(keyCode: UInt32(kVK_Escape), modifiers: 0)
        /// `⌥⌘P` — manually trigger compression (including Tier 2 semantic pass when enabled).
        public static let manualCompress = Shortcut(
            keyCode: UInt32(kVK_ANSI_P),
            modifiers: UInt32(optionKey | cmdKey)
        )
    }

    private var handlers: [UInt32: () -> Void] = [:]
    private var hotKeyRefs: [UInt32: EventHotKeyRef] = [:]
    private var nextID: UInt32 = 1
    private var eventHandlerRef: EventHandlerRef?

    private var activeTabToken: UInt32?
    private var activeEscToken: UInt32?
    private var manualTriggerToken: UInt32?

    public init() {
        installEventHandler()
    }

    deinit {
        // Call disarmAll() explicitly before releasing.
    }

    /// Registers global `⌥⌘P` shortcut for on-demand compression.
    public func registerManualTrigger(action: @escaping () -> Void) {
        if let existing = manualTriggerToken {
            unregister(existing)
            manualTriggerToken = nil
        }
        manualTriggerToken = register(.manualCompress, action: action)
    }

    /// Arms `Tab` and `Esc` interception while the floating suggestion pill is on screen.
    public func armSuggestionKeys(onAccept: @escaping () -> Void, onDismiss: @escaping () -> Void) {
        disarmSuggestionKeys()
        activeTabToken = register(.acceptTab, action: onAccept)
        activeEscToken = register(.dismissEsc, action: onDismiss)
    }

    /// Immediately releases `Tab` and `Esc` back to the system.
    public func disarmSuggestionKeys() {
        if let tab = activeTabToken {
            unregister(tab)
            activeTabToken = nil
        }
        if let esc = activeEscToken {
            unregister(esc)
            activeEscToken = nil
        }
    }

    /// Releases every registered hotkey (call on app termination or pause).
    public func disarmAll() {
        disarmSuggestionKeys()
        if let manual = manualTriggerToken {
            unregister(manual)
            manualTriggerToken = nil
        }
        if let handler = eventHandlerRef {
            RemoveEventHandler(handler)
            eventHandlerRef = nil
        }
    }

    // MARK: - Carbon Event Plumbing

    private func installEventHandler() {
        var eventSpec = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )
        let callback: EventHandlerUPP = { _, event, userData in
            guard let event, let userData else { return OSStatus(noErr) }
            var hotKeyID = EventHotKeyID()
            let status = GetEventParameter(
                event,
                EventParamName(kEventParamDirectObject),
                EventParamType(typeEventHotKeyID),
                nil,
                MemoryLayout<EventHotKeyID>.size,
                nil,
                &hotKeyID
            )
            guard status == noErr else { return OSStatus(noErr) }
            let firedID = hotKeyID.id
            MainActor.assumeIsolated {
                let interceptor = Unmanaged<SuggestionKeyInterceptor>.fromOpaque(userData).takeUnretainedValue()
                interceptor.fire(id: firedID)
            }
            return OSStatus(noErr)
        }

        InstallEventHandler(
            GetApplicationEventTarget(),
            callback,
            1,
            &eventSpec,
            Unmanaged.passUnretained(self).toOpaque(),
            &eventHandlerRef
        )
    }

    private func fire(id: UInt32) {
        handlers[id]?()
    }

    @discardableResult
    private func register(_ shortcut: Shortcut, action: @escaping () -> Void) -> UInt32? {
        let id = nextID
        nextID += 1

        var ref: EventHotKeyRef?
        // Four-char signature 'PRUN'
        let hotKeyID = EventHotKeyID(signature: OSType(0x50_52_55_4E), id: id)
        let status = RegisterEventHotKey(
            shortcut.keyCode,
            shortcut.modifiers,
            hotKeyID,
            GetApplicationEventTarget(),
            0,
            &ref
        )
        guard status == noErr, let ref else { return nil }
        hotKeyRefs[id] = ref
        handlers[id] = action
        return id
    }

    private func unregister(_ token: UInt32) {
        if let ref = hotKeyRefs.removeValue(forKey: token) {
            UnregisterEventHotKey(ref)
        }
        handlers.removeValue(forKey: token)
    }
}
#endif
