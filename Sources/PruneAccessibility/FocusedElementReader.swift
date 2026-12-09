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
    public let elementRole: String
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
    /// True when `text` was joined from child `AXStaticText` nodes. Its offsets then differ from
    /// the element's own AX text offsets, so a range selection from this text is not safe.
    public let isTextAggregated: Bool

    public init(
        element: AXUIElement,
        pid: pid_t,
        bundleID: String,
        appName: String,
        elementRole: String = "AXTextArea",
        text: String,
        selectedRange: UTF16Span,
        caretRectCG: CGRect?,
        elementFrameCG: CGRect?,
        totalUTF16Length: Int,
        windowUTF16Offset: Int,
        isTextAggregated: Bool = false
    ) {
        self.element = element
        self.pid = pid
        self.bundleID = bundleID
        self.appName = appName
        self.elementRole = elementRole
        self.text = text
        self.selectedRange = selectedRange
        self.caretRectCG = caretRectCG
        self.elementFrameCG = elementFrameCG
        self.totalUTF16Length = totalUTF16Length
        self.windowUTF16Offset = windowUTF16Offset
        self.isTextAggregated = isTextAggregated
    }
}

/// Detailed diagnostic outcome when inspecting the frontmost app's focused element.
public enum AXReadResult: @unchecked Sendable {
    case snapshot(TextFieldSnapshot)
    case noFocusedElement
    case secureFieldBlocked
    /// The front app is a browser and the page is not an AI site (or its URL is unreadable).
    case notAISite
    case notEditable(role: String)
    case emptyText(role: String)
    case unreadableText(role: String)
}

/// Safe macOS Accessibility reader for focused text elements, caret rects, and secure-field guards.
/// Handles native Cocoa text views, Chromium/Electron `contenteditable` inputs (ProseMirror/TipTap/Lexical),
/// and WebKit inputs.
@MainActor
public enum FocusedElementReader {

    /// Last text control found by the tree search. While it stays focused, later reads reuse it,
    /// so the host app does not answer a full tree search on every keystroke.
    private static var resolvedDescendant: (pid: pid_t, element: AXUIElement)?
    private static var pageHostCache: (element: AXUIElement, host: String)?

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

    /// Reads the currently focused editable text element from `app` with structured diagnostics.
    /// `aiSites` limits a browser to pages of these sites. Pass `nil` only to read a field again that passed this gate.
    public static func inspect(
        for app: NSRunningApplication,
        aiSites: [String]?,
        maxUTF16Chars: Int = 8_000
    ) -> AXReadResult {
        guard let bundleID = app.bundleIdentifier else { return .noFocusedElement }
        let pid = app.processIdentifier
        let appName = app.localizedName ?? bundleID

        guard let rawFocused = focusedElement(for: pid, bundleID: bundleID) else {
            return .noFocusedElement
        }
        AXUIElementSetMessagingTimeout(rawFocused, 0.25)

        // Strictly block password / secure text inputs before reading ANY value.
        if isSecureElement(rawFocused) {
            return .secureFieldBlocked
        }

        // In a browser, read text only on a page of an AI site. An unreadable URL fails closed.
        if let aiSites, AppPolicy.category(for: bundleID) == .browser,
           !AppPolicy.isAISite(host: pageHost(of: rawFocused), sites: aiSites)
        {
            return .notAISite
        }

        // In Chromium/WebKit `contenteditable` editors, focus may report an inner `AXStaticText`
        // leaf or child `AXGroup`. Promote up to the enclosing editable container if present.
        var element = resolveEditableContainer(startingAt: rawFocused)
        AXUIElementSetMessagingTimeout(element, 0.25)

        let initialRole = stringAttribute(kAXRoleAttribute, of: element) ?? "Unknown"

        // Electron / Chromium OOPIF webviews frequently report `AXWindow`, `AXWebArea`, or `AXGroup`
        // as the app-level focused element while the actual focused `AXTextArea` sits inside the webview tree.
        if !isEditableTextElement(element),
           ["AXWindow", "AXWebArea", "AXGroup", "AXScrollArea", "AXSplitGroup", "AXApplication"].contains(initialRole)
        {
            if let cached = resolvedDescendant, cached.pid == pid,
               boolAttribute(kAXFocusedAttribute, of: cached.element) == true
            {
                element = cached.element
            } else {
                resolvedDescendant = nil
                primeAccessibility(pid: pid, bundleID: bundleID)
                if let descendant = findFocusedEditableDescendant(under: element, maxNodes: 140, maxDepth: 12) {
                    element = descendant
                    AXUIElementSetMessagingTimeout(element, 0.25)
                    resolvedDescendant = (pid, descendant)
                }
            }
        }

        if isSecureElement(element) {
            return .secureFieldBlocked
        }

        let role = stringAttribute(kAXRoleAttribute, of: element) ?? "Unknown"
        guard isEditableTextElement(element) else {
            return .notEditable(role: role)
        }

        return inspect(
            element: element,
            pid: pid,
            bundleID: bundleID,
            appName: appName,
            role: role,
            maxUTF16Chars: maxUTF16Chars
        )
    }

    /// Convenience wrapper returning `TextFieldSnapshot?`.
    public static func snapshot(
        for app: NSRunningApplication,
        aiSites: [String]?,
        maxUTF16Chars: Int = 8_000
    ) -> TextFieldSnapshot? {
        if case .snapshot(let snap) = inspect(for: app, aiSites: aiSites, maxUTF16Chars: maxUTF16Chars) {
            return snap
        }
        return nil
    }

    /// Reads a fresh snapshot directly from a known `AXUIElement` (used for pre-write verification).
    public static func snapshot(
        element: AXUIElement,
        pid: pid_t,
        bundleID: String,
        appName: String,
        maxUTF16Chars: Int = 8_000
    ) -> TextFieldSnapshot? {
        let role = stringAttribute(kAXRoleAttribute, of: element) ?? "AXTextArea"
        if case .snapshot(let snap) = inspect(
            element: element,
            pid: pid,
            bundleID: bundleID,
            appName: appName,
            role: role,
            maxUTF16Chars: maxUTF16Chars
        ) {
            return snap
        }
        return nil
    }

    private static func inspect(
        element: AXUIElement,
        pid: pid_t,
        bundleID: String,
        appName: String,
        role: String,
        maxUTF16Chars: Int
    ) -> AXReadResult {
        guard !isSecureElement(element) else {
            return .secureFieldBlocked
        }

        let selected = selectedUTF16Range(of: element)
        let directValue = stringAttribute(kAXValueAttribute, of: element)
        let reportedCharCount = numberOfCharacters(of: element)

        let text: String
        let totalLength: Int
        let windowOffset: Int
        var isAggregated = false

        if let reportedCharCount, reportedCharCount > maxUTF16Chars {
            // Windowed read for very large editors so we never stall typing.
            let caret = selected?.location ?? reportedCharCount
            let start = max(0, caret - maxUTF16Chars / 2)
            let len = min(maxUTF16Chars, reportedCharCount - start)
            if let slice = substring(of: element, range: CFRange(location: start, length: len)) {
                text = slice
                totalLength = reportedCharCount
                windowOffset = start
            } else if let directValue, !directValue.isEmpty {
                text = directValue
                totalLength = directValue.utf16.count
                windowOffset = 0
            } else {
                return .unreadableText(role: role)
            }
        } else if let directValue, !directValue.isEmpty {
            text = directValue
            totalLength = reportedCharCount ?? directValue.utf16.count
            windowOffset = 0
        } else if let reportedCharCount, reportedCharCount > 0,
                  let paramText = substring(of: element, range: CFRange(location: 0, length: reportedCharCount)),
                  !paramText.isEmpty
        {
            // Common path in WebKit/Safari & Chromium contentEditable where kAXValueAttribute is nil/empty
            // but kAXStringForRangeParameterizedAttribute returns the full buffer.
            text = paramText
            totalLength = reportedCharCount
            windowOffset = 0
        } else if let aggregated = collectChildStaticText(of: element, maxDepth: 4, maxNodes: 64) {
            // ProseMirror / TipTap / Lexical / Slate contentEditable inputs often expose text
            // inside nested AXStaticText children rather than on the root AXTextArea's AXValue.
            // A partial read must never drive a replacement, so a truncated walk counts as unreadable.
            guard !aggregated.truncated else {
                return .unreadableText(role: role)
            }
            text = aggregated.text
            totalLength = aggregated.text.utf16.count
            windowOffset = 0
            isAggregated = true
        } else if directValue != nil || reportedCharCount == 0 {
            return .emptyText(role: role)
        } else {
            return .unreadableText(role: role)
        }

        guard totalLength > 0 else {
            return .emptyText(role: role)
        }

        let effectiveSelection = selected ?? UTF16Span(location: totalLength, length: 0)
        let caretCG = caretRectCG(
            of: element,
            caretUTF16Location: effectiveSelection.location,
            totalUTF16Length: totalLength
        )
        let frameCG = frameRectCG(of: element)

        return .snapshot(
            TextFieldSnapshot(
                element: element,
                pid: pid,
                bundleID: bundleID,
                appName: appName,
                elementRole: role,
                text: text,
                selectedRange: effectiveSelection,
                caretRectCG: caretCG,
                elementFrameCG: frameCG,
                totalUTF16Length: totalLength,
                windowUTF16Offset: windowOffset,
                isTextAggregated: isAggregated
            )
        )
    }

    /// Returns the currently focused `AXUIElement` for `pid`, preferring a specific control
    /// from either the system-wide focus query or the application element over a bare `AXWindow`.
    public static func focusedElement(for pid: pid_t, bundleID: String? = nil) -> AXUIElement? {
        let appElement = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(appElement, 0.25)

        var appFocused: AXUIElement?
        var value: CFTypeRef?
        if AXUIElementCopyAttributeValue(appElement, kAXFocusedUIElementAttribute as CFString, &value) == .success,
           let value,
           CFGetTypeID(value) == AXUIElementGetTypeID()
        {
            appFocused = (value as! AXUIElement)
        }

        let appRole = appFocused.flatMap { stringAttribute(kAXRoleAttribute, of: $0) }
        if let appFocused, appRole != "AXWindow", appRole != "AXApplication" {
            return appFocused
        }

        // System-wide focused element often pierces Electron/webview focus when AXApplication reports AXWindow.
        let systemWide = AXUIElementCreateSystemWide()
        AXUIElementSetMessagingTimeout(systemWide, 0.25)
        var sysValue: CFTypeRef?
        if AXUIElementCopyAttributeValue(systemWide, kAXFocusedUIElementAttribute as CFString, &sysValue) == .success,
           let sysValue,
           CFGetTypeID(sysValue) == AXUIElementGetTypeID()
        {
            let sysElem = (sysValue as! AXUIElement)
            var sysPID: pid_t = 0
            if AXUIElementGetPid(sysElem, &sysPID) == .success, sysPID == pid {
                let sysRole = stringAttribute(kAXRoleAttribute, of: sysElem)
                if sysRole != "AXWindow", sysRole != "AXApplication" {
                    return sysElem
                }
            }
        }

        // If we got AXWindow (or nil), try AXFocusedWindow so the caller can search into its AXWebArea.
        if let appFocused {
            return appFocused
        }
        var winVal: CFTypeRef?
        if AXUIElementCopyAttributeValue(appElement, kAXFocusedWindowAttribute as CFString, &winVal) == .success,
           let winVal,
           CFGetTypeID(winVal) == AXUIElementGetTypeID()
        {
            return (winVal as! AXUIElement)
        }
        return nil
    }

    /// Bounded breadth-first search inside an `AXWindow` / `AXWebArea` container to locate
    /// the focused editable text control in Electron / Chromium webview apps.
    private static func findFocusedEditableDescendant(
        under root: AXUIElement,
        maxNodes: Int,
        maxDepth: Int
    ) -> AXUIElement? {
        var queue: [(element: AXUIElement, depth: Int)] = [(root, 0)]
        var head = 0
        var visited = 0

        while head < queue.count && visited < maxNodes {
            let (node, depth) = queue[head]
            head += 1
            visited += 1

            if depth > 0 {
                let role = stringAttribute(kAXRoleAttribute, of: node) ?? ""
                if isEditableTextElement(node),
                   role != "AXWebArea",
                   boolAttribute(kAXFocusedAttribute, of: node) == true
                {
                    return node
                }
            }

            guard depth < maxDepth else { continue }
            guard let children = childrenElements(of: node), !children.isEmpty else { continue }
            for child in children {
                if queue.count >= maxNodes { break }
                let childRole = stringAttribute(kAXRoleAttribute, of: child) ?? ""
                // Skip non-container chrome (menus, toolbars, buttons, images, static text) to keep BFS fast.
                if ["AXButton", "AXMenuBar", "AXToolbar", "AXImage", "AXCheckBox", "AXRadioButton", "AXStaticText"].contains(childRole) {
                    continue
                }
                queue.append((child, depth + 1))
            }
        }

        return nil
    }

    // MARK: - Container Promotion & Child Text Aggregation

    /// If focus lands on an inner `AXStaticText` or non-root node inside a `contenteditable` editor,
    /// walks up a few levels to find the enclosing `AXTextArea` / `AXTextField` / `AXEditable` element.
    private static func resolveEditableContainer(startingAt element: AXUIElement) -> AXUIElement {
        let initialRole = stringAttribute(kAXRoleAttribute, of: element) ?? ""
        if ["AXTextArea", "AXTextField", "AXComboBox", "AXSearchField"].contains(initialRole) {
            return element
        }

        var current: AXUIElement? = element
        for _ in 0..<4 {
            guard let node = current else { break }
            let role = stringAttribute(kAXRoleAttribute, of: node) ?? ""
            if ["AXTextArea", "AXTextField", "AXComboBox", "AXSearchField"].contains(role) {
                return node
            }
            if boolAttribute("AXEditable", of: node) == true, role != "AXStaticText" {
                return node
            }
            current = parentElement(of: node)
        }
        return element
    }

    private static func collectChildStaticText(
        of root: AXUIElement,
        maxDepth: Int,
        maxNodes: Int
    ) -> (text: String, truncated: Bool)? {
        var chunks: [String] = []
        var visited = 0
        var truncated = false

        func walk(_ node: AXUIElement, depth: Int) {
            guard depth <= maxDepth, visited < maxNodes else {
                truncated = true
                return
            }
            visited += 1

            let role = stringAttribute(kAXRoleAttribute, of: node) ?? ""
            if role == "AXStaticText" {
                if let val = stringAttribute(kAXValueAttribute, of: node), !val.isEmpty {
                    chunks.append(val)
                }
                return
            }

            guard let children = childrenElements(of: node), !children.isEmpty else { return }
            for child in children {
                walk(child, depth: depth + 1)
            }
            // Add newline boundary between paragraph blocks inside rich web editors.
            if role == "AXGroup" || role == "AXParagraph", !chunks.isEmpty, !(chunks.last?.hasSuffix("\n") ?? true) {
                chunks.append("\n")
            }
        }

        walk(root, depth: 0)
        let joined = chunks.joined().trimmingCharacters(in: CharacterSet(charactersIn: "\n"))
        return joined.isEmpty ? nil : (joined, truncated)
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
        if AXUIElementIsAttributeSettable(element, kAXSelectedTextRangeAttribute as CFString, &settable) == .success,
           settable.boolValue
        {
            return true
        }
        return false
    }

    // MARK: - Caret & Coordinate Conversion

    /// Queries `kAXBoundsForRangeParameterizedAttribute` for the current caret position.
    /// Tries current char, preceding char (when caret sits at end-of-buffer), and zero-length caret.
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

    /// Host of the web page that holds `focused`: the `AXURL` of the nearest `AXWebArea` ancestor.
    /// A field outside the page (the address bar) has no such ancestor, so it never counts as an AI site.
    private static func pageHost(of focused: AXUIElement) -> String? {
        if let cached = pageHostCache, CFEqual(cached.element, focused) {
            return cached.host
        }
        var current: AXUIElement? = focused
        // A failed parent read (also a timeout of a frozen app) ends the walk.
        for _ in 0..<60 {
            guard let node = current else { break }
            if stringAttribute(kAXRoleAttribute, of: node) == "AXWebArea" {
                guard let host = urlHost("AXURL", of: node) else { return nil }
                pageHostCache = (focused, host)
                return host
            }
            current = parentElement(of: node)
        }
        return nil
    }

    private static func urlHost(_ attribute: String, of element: AXUIElement) -> String? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success else {
            return nil
        }
        if let url = value as? URL { return url.host }
        if let text = value as? String { return URL(string: text)?.host }
        return nil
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

    private static func childrenElements(of element: AXUIElement) -> [AXUIElement]? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXChildrenAttribute as CFString, &value) == .success,
              let array = value as? [AXUIElement]
        else {
            return nil
        }
        return array
    }
}
#endif
