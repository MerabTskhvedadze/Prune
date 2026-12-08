#if os(macOS)
import AppKit
import ApplicationServices
import PruneCore

/// Result of an in-place prompt replacement operation.
public enum ReplacementOutcome: Sendable, Equatable {
    case replacedViaAX
    case replacedViaClipboardFallback
    case abortedTextChanged
    case failed
}

/// Replaces the target UTF-16 span in the focused host application:
/// 1. Re-verifies the target text hasn't drifted since suggestion creation.
/// 2. Primary: writes directly via `kAXSelectedTextRangeAttribute` + `kAXSelectedTextAttribute` (preserves clipboard)
///    and verifies readback because Chromium/Electron sometimes return `.success` while silently ignoring AX writes.
/// 3. Fallback: snapshots pasteboard -> selects target span -> copies compressed text with transient markers ->
///    posts `⌘V` via `CGEvent` -> restores original pasteboard after settle delay.
@MainActor
public enum TextReplacementEngine {

    public static func replace(
        suggestion: CompressionSuggestion,
        in snapshot: TextFieldSnapshot
    ) -> ReplacementOutcome {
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

        if !quirks.preferPasteStrategy {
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
               )
            {
                return .replacedViaAX
            }
        }

        let pasted = replaceViaClipboardFallback(
            replacement: suggestion.compressedText,
            element: snapshot.element,
            utf16Span: targetSpan,
            isWholeBufferReplacement: targetSpan.location == 0 && targetSpan.length >= current.totalUTF16Length - 2,
            settleMS: quirks.pasteSettleMS
        )
        return pasted ? .replacedViaClipboardFallback : .failed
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

    private static func verifyReplacementApplied(
        element: AXUIElement,
        pid: pid_t,
        bundleID: String,
        appName: String,
        expectedCompressed: String
    ) -> Bool {
        guard let updated = FocusedElementReader.snapshot(
            element: element,
            pid: pid,
            bundleID: bundleID,
            appName: appName
        ) else {
            return false
        }
        return updated.text.contains(expectedCompressed)
    }

    // MARK: - Clipboard Snapshot + Synthetic ⌘V Fallback

    private static func replaceViaClipboardFallback(
        replacement: String,
        element: AXUIElement,
        utf16Span: UTF16Span,
        isWholeBufferReplacement: Bool,
        settleMS: Int
    ) -> Bool {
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
        var cfRange = CFRange(location: utf16Span.location, length: utf16Span.length)
        var selectedViaAX = false
        if let rangeValue = AXValueCreate(.cfRange, &cfRange),
           AXUIElementSetAttributeValue(
               element,
               kAXSelectedTextRangeAttribute as CFString,
               rangeValue
           ) == .success
        {
            if let actual = FocusedElementReader.selectedUTF16Range(of: element),
               actual.length >= max(1, utf16Span.length - 2)
            {
                selectedViaAX = true
            }
        }

        // Fall back to synthetic ⌘A when replacing the entire prompt buffer in Electron/web inputs.
        let usedSelectAll: Bool
        if selectedViaAX {
            usedSelectAll = false
        } else if isWholeBufferReplacement {
            postCommandKey(virtualKey: 0x00) // ⌘A
            usedSelectAll = true
        } else {
            return false
        }

        pasteboard.clearContents()
        pasteboard.setString(replacement, forType: .string)
        // Mark transient/concealed so clipboard history managers ignore Prune's temporary write.
        pasteboard.setString("", forType: NSPasteboard.PasteboardType("org.nspasteboard.TransientType"))
        pasteboard.setString("", forType: NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType"))
        let expectedChangeCount = pasteboard.changeCount

        Task { @MainActor in
            if usedSelectAll {
                // Give Electron/Chromium time to apply ⌘A before pasting.
                try? await Task.sleep(for: .milliseconds(35))
            }
            postCommandKey(virtualKey: 0x09) // ⌘V

            try? await Task.sleep(for: .milliseconds(settleMS))
            let pb = NSPasteboard.general
            // Only restore if the user didn't copy something else in the meantime.
            guard pb.changeCount == expectedChangeCount else { return }
            pb.clearContents()
            let restoredObjects: [NSPasteboardItem] = savedItems.map { dict in
                let item = NSPasteboardItem()
                for (rawType, data) in dict {
                    item.setData(data, forType: NSPasteboard.PasteboardType(rawType))
                }
                return item
            }
            if !restoredObjects.isEmpty {
                pb.writeObjects(restoredObjects)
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
