#if os(macOS)
import AppKit
import ApplicationServices
import PruneCore

/// Immutable snapshot of the focused editable text element in an allowlisted macOS app.
public struct TextFieldSnapshot: @unchecked Sendable {
    public let element: AXUIElement
    public let pid: pid_t
    public let bundleID: String
    public let appName: String
    /// Windowed or full text currently read from the focused element.
    public let text: String
    /// Current caret/selection span in UTF-16 code units relative to the full element value.
    public let selectedRange: UTF16Span
    /// Caret screen rect in CoreGraphics (top-left origin) coordinates, if exposed by the app.
    public let caretRectCG: CGRect?
    /// Focused element frame in CoreGraphics (top-left origin) coordinates, used as anchor fallback.
    public let elementFrameCG: CGRect?
    /// Total UTF-16 length of the element's text buffer.
    public let totalUTF16Length: Int
    /// Starting UTF-16 offset of `text` inside the full element buffer (`0` unless windowed).
    public let windowUTF16Offset: Int

    public init(
        element: AXUIElement,
        pid: pid_t,
        bundleID: String,
        appName: String,
        text: String,
        selectedRange: UTF16Span,
        caretRectCG: CGRect?,
        elementFrameCG: CGRect?,
        totalUTF16Length: Int,
        windowUTF16Offset: Int
    ) {
        self.element = element
        self.pid = pid
        self.bundleID = bundleID
        self.appName = appName
        self.text = text
        self.selectedRange = selectedRange
        self.caretRectCG = caretRectCG
        self.elementFrameCG = elementFrameCG
        self.totalUTF16Length = totalUTF16Length
        self.windowUTF16Offset = windowUTF16Offset
    }
}

/// Safe macOS Accessibility reader for focused text elements, caret rects, and secure-field guards.
@MainActor
public enum FocusedElementReader {

    /// Primes lazy Accessibility trees on Electron and Chromium apps (`AXManualAccessibility` & `AXEnhancedUserInterface`).
    public static func primeAccessibility(pid: pid_t, bundleID: String?) {
        let quirks = AppQuirksRegistry.quirks(for: bundleID)
        let appElement = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(appElement, 0.25)

        if quirks.needsManualAccessibility {
            AXUIElementSetAttributeValue(
                appElement,
                "AXManualAccessibility" as CFString,
                true as CFBoolean
            )
        }
        if quirks.needsEnhancedUI {
            AXUIElementSetAttributeValue(
                appElement,
                "AXEnhancedUserInterface" as CFString,
                true as CFBoolean
            )
        }
    }

    /// Reads the currently focused editable text element from `app`, returning `nil` for secure fields,
    /// non-text elements, or inaccessible controls.
    public static func snapshot(
        for app: NSRunningApplication,
        maxUTF16Chars: Int = 8_000
    ) -> TextFieldSnapshot? {
        guard let bundleID = app.bundleIdentifier else { return nil }
        let pid = app.processIdentifier
        let appName = app.localizedName ?? bundleID

        guard let element = focusedElement(for: pid) else { return nil }
        AXUIElementSetMessagingTimeout(element, 0.25)

        // Strictly block password / secure text inputs before reading ANY value.
        guard !isSecureElement(element) else { return nil }
        guard isEditableTextElement(element) else { return nil }

        return snapshot(
            element: element,
            pid: pid,
            bundleID: bundleID,
            appName: appName,
            maxUTF16Chars: maxUTF16Chars
        )
    }

    /// Reads a fresh snapshot directly from a known `AXUIElement` (used for pre-write verification).
    public static func snapshot(
        element: AXUIElement,
        pid: pid_t,
        bundleID: String,
        appName: String,
        maxUTF16Chars: Int = 8_000
    ) -> TextFieldSnapshot? {
        guard !isSecureElement(element) else { return nil }

        let selected = selectedUTF16Range(of: element)
        let fullValueFallback = stringAttribute(kAXValueAttribute, of: element)
        let totalLength = numberOfCharacters(of: element) ?? fullValueFallback?.utf16.count
        guard let totalLength, totalLength > 0 else { return nil }

        let effectiveSelection = selected ?? UTF16Span(location: totalLength, length: 0)

        let text: String
        let windowOffset: Int
        if totalLength <= maxUTF16Chars {
            guard let full = fullValueFallback ?? stringAttribute(kAXValueAttribute, of: element) else {
                return nil
            }
            text = full
            windowOffset = 0
        } else {
            // Window around the caret so multi-megabyte buffers never stall typing.
            let start = max(0, effectiveSelection.location - maxUTF16Chars / 2)
            let len = min(maxUTF16Chars, totalLength - start)
            guard let slice = substring(of: element, range: CFRange(location: start, length: len)) else {
                return nil
            }
            text = slice
            windowOffset = start
        }

        let caretCG = caretRectCG(of: element, caretUTF16Location: effectiveSelection.location, totalUTF16Length: totalLength)
        let frameCG = frameRectCG(of: element)

        return TextFieldSnapshot(
            element: element,
            pid: pid,
            bundleID: bundleID,
            appName: appName,
            text: text,
            selectedRange: effectiveSelection,
            caretRectCG: caretCG,
            elementFrameCG: frameCG,
            totalUTF16Length: totalLength,
            windowUTF16Offset: windowOffset
        )
    }

    /// Returns the currently focused `AXUIElement` for `pid` (falling back to system-wide query).
    public static func focusedElement(for pid: pid_t) -> AXUIElement? {
        let appElement = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(appElement, 0.25)

        var value: CFTypeRef?
        if AXUIElementCopyAttributeValue(appElement, kAXFocusedUIElementAttribute as CFString, &value) == .success,
           let value,
           CFGetTypeID(value) == AXUIElementGetTypeID()
        {
            return (value as! AXUIElement)
        }

        let systemWide = AXUIElementCreateSystemWide()
        AXUIElementSetMessagingTimeout(systemWide, 0.25)
        var sysValue: CFTypeRef?
        if AXUIElementCopyAttributeValue(systemWide, kAXFocusedUIElementAttribute as CFString, &sysValue) == .success,
           let sysValue,
           CFGetTypeID(sysValue) == AXUIElementGetTypeID()
        {
            return (sysValue as! AXUIElement)
        }

        return nil
    }

    // MARK: - Secure Field & Editability Guards

    /// Strictly detects `AXSecureTextField` and password-like inputs (checking the element and up to 2 ancestors).
    public static func isSecureElement(_ element: AXUIElement) -> Bool {
        var current: AXUIElement? = element
        for _ in 0..<3 {
            guard let node = current else { break }
            let role = stringAttribute(kAXRoleAttribute, of: node) ?? ""
            let subrole = stringAttribute(kAXSubroleAttribute, of: node) ?? ""

            if role == "AXSecureTextField" || subrole == "AXSecureTextField" {
                return true
            }
            if subrole.lowercased().contains("secure") || subrole.lowercased().contains("password") {
                return true
            }

            let metadataFields = [
                stringAttribute(kAXIdentifierAttribute, of: node),
                stringAttribute(kAXDescriptionAttribute, of: node),
                stringAttribute(kAXTitleAttribute, of: node),
                stringAttribute("AXPlaceholderValue", of: node),
                stringAttribute("AXDOMClassList", of: node),
            ]
            for field in metadataFields.compactMap({ $0?.lowercased() }) {
                if sensitiveFieldKeywords.contains(where: { field.contains($0) }) {
                    return true
                }
            }

            current = parentElement(of: node)
        }
        return false
    }

    private static let sensitiveFieldKeywords: [String] = [
        "password", "passwd", "passcode", "pin code", "one-time code", "otp",
        "api key", "secret key", "credit card", "cvv", "cvc", "ssn", "social security"
    ]

    public static func isEditableTextElement(_ element: AXUIElement) -> Bool {
        let role = stringAttribute(kAXRoleAttribute, of: element) ?? ""
        let editableRoles: Set<String> = [
            "AXTextArea", "AXTextField", "AXComboBox", "AXSearchField"
        ]
        if editableRoles.contains(role) {
            return true
        }

        // Chromium / Electron / WebKit contentEditable inputs often report AXWebArea or AXGroup
        // with an editable attribute or settable value/selected-text-range.
        if boolAttribute("AXEditable", of: element) == true {
            return true
        }
        var settable = DarwinBoolean(false)
        if AXUIElementIsAttributeSettable(element, kAXValueAttribute as CFString, &settable) == .success,
           settable.boolValue
        {
            return true
        }
        if AXUIElementIsAttributeSettable(element, kAXSelectedTextAttribute as CFString, &settable) == .success,
           settable.boolValue
        {
            return true
        }
        return false
    }

    // MARK: - Caret & Coordinate Conversion

    /// Queries `kAXBoundsForRangeParameterizedAttribute` for the current caret position.
    /// Tries zero-length caret, current char, and preceding char (when caret sits at end-of-buffer).
    public static func caretRectCG(
        of element: AXUIElement,
        caretUTF16Location: Int,
        totalUTF16Length: Int
    ) -> CGRect? {
        let clamped = max(0, min(caretUTF16Location, totalUTF16Length))
        var candidates: [CFRange] = []

        if clamped < totalUTF16Length {
            candidates.append(CFRange(location: clamped, length: 1))
        }
        if clamped > 0 {
            candidates.append(CFRange(location: clamped - 1, length: 1))
        }
        candidates.append(CFRange(location: clamped, length: 0))

        for candidate in candidates {
            if let rect = boundsForRange(candidate, of: element), rect.width >= 0, rect.height > 0, rect != .zero {
                return rect
            }
        }
        return nil
    }

    /// Converts a CoreGraphics (top-left primary-screen origin) rectangle to AppKit (bottom-left) coordinates.
    public static func toAppKitRect(_ cgRect: CGRect) -> CGRect {
        let primaryMaxY = NSScreen.screens.first?.frame.maxY ?? 0
        return CGRect(
            x: cgRect.origin.x,
            y: primaryMaxY - cgRect.origin.y - cgRect.height,
            width: cgRect.width,
            height: cgRect.height
        )
    }

    // MARK: - Low-Level AX Helpers

    public static func selectedUTF16Range(of element: AXUIElement) -> UTF16Span? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXSelectedTextRangeAttribute as CFString, &value) == .success,
              let value,
              CFGetTypeID(value) == AXValueGetTypeID()
        else {
            return nil
        }
        var range = CFRange()
        guard AXValueGetValue(value as! AXValue, .cfRange, &range), range.location >= 0, range.length >= 0 else {
            return nil
        }
        return UTF16Span(location: range.location, length: range.length)
    }

    private static func numberOfCharacters(of element: AXUIElement) -> Int? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXNumberOfCharactersAttribute as CFString, &value) == .success else {
            return nil
        }
        return value as? Int
    }

    private static func substring(of element: AXUIElement, range: CFRange) -> String? {
        var mutableRange = range
        guard let param = AXValueCreate(.cfRange, &mutableRange) else { return nil }
        var out: CFTypeRef?
        guard AXUIElementCopyParameterizedAttributeValue(
            element,
            kAXStringForRangeParameterizedAttribute as CFString,
            param,
            &out
        ) == .success else {
            return nil
        }
        return out as? String
    }

    private static func boundsForRange(_ range: CFRange, of element: AXUIElement) -> CGRect? {
        var mutableRange = range
        guard let param = AXValueCreate(.cfRange, &mutableRange) else { return nil }
        var out: CFTypeRef?
        guard AXUIElementCopyParameterizedAttributeValue(
            element,
            kAXBoundsForRangeParameterizedAttribute as CFString,
            param,
            &out
        ) == .success,
            let out,
            CFGetTypeID(out) == AXValueGetTypeID()
        else {
            return nil
        }
        var rect = CGRect.zero
        guard AXValueGetValue(out as! AXValue, .cgRect, &rect) else { return nil }
        return rect
    }

    private static func frameRectCG(of element: AXUIElement) -> CGRect? {
        var posVal: CFTypeRef?
        var sizeVal: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXPositionAttribute as CFString, &posVal) == .success,
              AXUIElementCopyAttributeValue(element, kAXSizeAttribute as CFString, &sizeVal) == .success,
              let posVal, let sizeVal,
              CFGetTypeID(posVal) == AXValueGetTypeID(),
              CFGetTypeID(sizeVal) == AXValueGetTypeID()
        else {
            return nil
        }
        var origin = CGPoint.zero
        var size = CGSize.zero
        guard AXValueGetValue(posVal as! AXValue, .cgPoint, &origin),
              AXValueGetValue(sizeVal as! AXValue, .cgSize, &size)
        else {
            return nil
        }
        return CGRect(origin: origin, size: size)
    }

    private static func stringAttribute(_ attribute: String, of element: AXUIElement) -> String? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success else {
            return nil
        }
        return value as? String
    }

    private static func boolAttribute(_ attribute: String, of element: AXUIElement) -> Bool? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success else {
            return nil
        }
        return value as? Bool
    }

    private static func parentElement(of element: AXUIElement) -> AXUIElement? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXParentAttribute as CFString, &value) == .success,
              let value,
              CFGetTypeID(value) == AXUIElementGetTypeID()
        else {
            return nil
        }
        return (value as! AXUIElement)
    }
}
#endif
