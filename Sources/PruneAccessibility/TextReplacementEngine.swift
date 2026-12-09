#if os(macOS)
import AppKit
import ApplicationServices
import PruneCore

/// Result of an in-place prompt replacement operation.
public enum ReplacementOutcome: Sendable, Equatable {
    case replacedViaAX
    case replacedViaClipboardFallback
    /// `⌘V` was posted, but the field could not be read back to confirm the result.
    case pastedUnverified
    case abortedTextChanged
    case failed
}

/// Replaces the target UTF-16 span in the focused host application:
/// 1. Re-verifies the target text hasn't drifted since suggestion creation.
/// 2. Primary: writes directly via `kAXSelectedTextRangeAttribute` + `kAXSelectedTextAttribute` (preserves clipboard)
///    and verifies readback because Chromium/Electron sometimes return `.success` while silently ignoring AX writes.
/// 3. Fallback: snapshots pasteboard -> selects target span -> copies compressed text with transient markers ->
///    posts `⌘V` via `CGEvent` -> restores original pasteboard after settle delay -> reads the field back.
@MainActor
public enum TextReplacementEngine {

    public static func replace(
        suggestion: CompressionSuggestion,
        in snapshot: TextFieldSnapshot
    ) async -> ReplacementOutcome {
        // Guard against stale writes if the user kept typing before pressing Tab.
        guard let current = FocusedElementReader.snapshot(
            element: snapshot.element,
            pid: snapshot.pid,
            bundleID: snapshot.bundleID,
            appName: snapshot.appName
        ) else {
            return .failed
        }
        guard current.text.contains(suggestion.originalText) else {
            return .abortedTextChanged
        }

        let targetSpan = resolvedTargetSpan(suggestion: suggestion, in: current)
        let quirks = AppQuirksRegistry.quirks(for: snapshot.bundleID)

        // Aggregated text has its own offsets, so a range write or range selection could hit the wrong text.
        if !quirks.preferPasteStrategy, !current.isTextAggregated {
            if writeDirectlyViaAX(
                replacement: suggestion.compressedText,
                element: snapshot.element,
                utf16Span: targetSpan
            ),
               verifyReplacementApplied(
                   element: snapshot.element,
                   pid: snapshot.pid,
                   bundleID: snapshot.bundleID,
                   appName: snapshot.appName,
                   expectedCompressed: suggestion.compressedText
               ) == true
            {
                return .replacedViaAX
            }
        }

        // `⌘A` in a terminal selects the scrollback and `⌘V` then pastes into the shell, so never use it there.
        let coversWholeBuffer = targetSpan.location == 0 && targetSpan.length >= current.totalUTF16Length - 2
        let pasted = await replaceViaClipboardFallback(
            replacement: suggestion.compressedText,
            element: snapshot.element,
            utf16Span: current.isTextAggregated ? nil : targetSpan,
            allowSelectAll: coversWholeBuffer && !AppPolicy.isKnownTerminal(bundleID: snapshot.bundleID),
            settleMS: quirks.pasteSettleMS
        )
        guard pasted else { return .failed }

        switch verifyReplacementApplied(
            element: snapshot.element,
            pid: snapshot.pid,
            bundleID: snapshot.bundleID,
            appName: snapshot.appName,
            expectedCompressed: suggestion.compressedText
        ) {
        case true?: return .replacedViaClipboardFallback
        case false?: return .failed
        case nil: return .pastedUnverified
        }
    }

    // MARK: - Primary AX Direct Write

    private static func writeDirectlyViaAX(
        replacement: String,
        element: AXUIElement,
        utf16Span: UTF16Span
    ) -> Bool {
        var cfRange = CFRange(location: utf16Span.location, length: utf16Span.length)
        guard let rangeValue = AXValueCreate(.cfRange, &cfRange) else {
            return false
        }
        guard AXUIElementSetAttributeValue(
            element,
            kAXSelectedTextRangeAttribute as CFString,
            rangeValue
        ) == .success else {
            return false
        }
        return AXUIElementSetAttributeValue(
            element,
            kAXSelectedTextAttribute as CFString,
            replacement as CFString
        ) == .success
    }

    /// Reads the field back. Returns `nil` when the field cannot be read (web editors can replace
    /// the element after a paste). Compares with collapsed whitespace because editors re-wrap lines.
    private static func verifyReplacementApplied(
        element: AXUIElement,
        pid: pid_t,
        bundleID: String,
        appName: String,
        expectedCompressed: String
    ) -> Bool? {
        let updated = FocusedElementReader.snapshot(
            element: element,
            pid: pid,
            bundleID: bundleID,
            appName: appName
        ) ?? NSRunningApplication(processIdentifier: pid).flatMap { FocusedElementReader.snapshot(for: $0, aiSites: nil) }
        guard let updated else { return nil }

        func collapsed(_ text: String) -> String {
            text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        }
        return collapsed(updated.text).contains(collapsed(expectedCompressed))
    }

    // MARK: - Clipboard Snapshot + Synthetic ⌘V Fallback

    private static func replaceViaClipboardFallback(
        replacement: String,
        element: AXUIElement,
        utf16Span: UTF16Span?,
        allowSelectAll: Bool,
        settleMS: Int
    ) async -> Bool {
        let pasteboard = NSPasteboard.general
        let savedItems: [[String: Data]] = (pasteboard.pasteboardItems ?? []).map { item in
            var dict: [String: Data] = [:]
            for type in item.types {
                if let data = item.data(forType: type) {
                    dict[type.rawValue] = data
                }
            }
            return dict
        }

        // Select the target span before pasting, and verify the selection actually took effect
        // (Chromium/Electron contentEditable fields sometimes return .success while leaving length 0).
        var selectedViaAX = false
        if let utf16Span {
            var cfRange = CFRange(location: utf16Span.location, length: utf16Span.length)
            if let rangeValue = AXValueCreate(.cfRange, &cfRange),
               AXUIElementSetAttributeValue(
                   element,
                   kAXSelectedTextRangeAttribute as CFString,
                   rangeValue
               ) == .success,
               let actual = FocusedElementReader.selectedUTF16Range(of: element),
               actual.location == utf16Span.location,
               actual.length >= max(1, utf16Span.length - 2)
            {
                selectedViaAX = true
            }
        }

        // Fall back to synthetic ⌘A when replacing the entire prompt buffer in Electron/web inputs.
        let usedSelectAll = !selectedViaAX
        if usedSelectAll {
            guard allowSelectAll else { return false }
            postCommandKey(virtualKey: 0x00) // ⌘A
        }

        pasteboard.clearContents()
        pasteboard.setString(replacement, forType: .string)
        // Mark transient/concealed so clipboard history managers ignore Prune's temporary write.
        pasteboard.setString("", forType: NSPasteboard.PasteboardType("org.nspasteboard.TransientType"))
        pasteboard.setString("", forType: NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType"))
        let expectedChangeCount = pasteboard.changeCount

        if usedSelectAll {
            // Give Electron/Chromium time to apply ⌘A before pasting.
            try? await Task.sleep(for: .milliseconds(35))
        }
        postCommandKey(virtualKey: 0x09) // ⌘V

        try? await Task.sleep(for: .milliseconds(settleMS))
        // Only restore if the user didn't copy something else in the meantime.
        if pasteboard.changeCount == expectedChangeCount {
            pasteboard.clearContents()
            let restoredObjects: [NSPasteboardItem] = savedItems.map { dict in
                let item = NSPasteboardItem()
                for (rawType, data) in dict {
                    item.setData(data, forType: NSPasteboard.PasteboardType(rawType))
                }
                return item
            }
            if !restoredObjects.isEmpty {
                pasteboard.writeObjects(restoredObjects)
            }
        }

        return true
    }

    private static func postCommandKey(virtualKey: CGKeyCode) {
        guard let source = CGEventSource(stateID: .combinedSessionState) else { return }
        source.setLocalEventsFilterDuringSuppressionState(
            [.permitLocalKeyboardEvents, .permitLocalMouseEvents],
            state: .eventSuppressionStateSuppressionInterval
        )
        let keyDown = CGEvent(keyboardEventSource: source, virtualKey: virtualKey, keyDown: true)
        let keyUp = CGEvent(keyboardEventSource: source, virtualKey: virtualKey, keyDown: false)
        keyDown?.flags = .maskCommand
        keyUp?.flags = .maskCommand
        keyDown?.post(tap: .cgAnnotatedSessionEventTap)
        keyUp?.post(tap: .cgAnnotatedSessionEventTap)
    }

    /// Re-locates `suggestion.originalText` inside `current` if its UTF-16 offset shifted slightly.
    private static func resolvedTargetSpan(
        suggestion: CompressionSuggestion,
        in current: TextFieldSnapshot
    ) -> UTF16Span {
        if let localRange = UTF16Span(
            location: suggestion.targetUTF16Span.location - current.windowUTF16Offset,
            length: suggestion.targetUTF16Span.length
        ).stringRange(in: current.text),
           String(current.text[localRange]) == suggestion.originalText
        {
            return suggestion.targetUTF16Span
        }

        if let foundRange = current.text.range(of: suggestion.originalText) {
            let local = UTF16Span.from(foundRange, in: current.text)
            return UTF16Span(
                location: current.windowUTF16Offset + local.location,
                length: local.length
            )
        }

        return suggestion.targetUTF16Span
    }
}
#endif
