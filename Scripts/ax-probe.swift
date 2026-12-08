#!/usr/bin/env swift
import AppKit
import ApplicationServices
import Foundation

// Quick macOS Accessibility diagnostic probe.
// Run: `swift Scripts/ax-probe.swift`
// Then click into any text input (Antigravity, Claude, Cursor, Safari, TextEdit) within 4 seconds.

print("AXIsProcessTrusted = \(AXIsProcessTrusted())")
print("Focus any text input box in the next 4 seconds...")
Thread.sleep(forTimeInterval: 4.0)

guard let app = NSWorkspace.shared.frontmostApplication else {
    print("No frontmost application")
    exit(1)
}

let pid = app.processIdentifier
let bundle = app.bundleIdentifier ?? "(nil)"
print("\n=== Frontmost App ===")
print("Name: \(app.localizedName ?? "(nil)") | Bundle: \(bundle) | PID: \(pid)")

let appElem = AXUIElementCreateApplication(pid)
AXUIElementSetMessagingTimeout(appElem, 0.5)
let m1 = AXUIElementSetAttributeValue(appElem, "AXManualAccessibility" as CFString, true as CFBoolean)
let m2 = AXUIElementSetAttributeValue(appElem, "AXEnhancedUserInterface" as CFString, true as CFBoolean)
print("Set AXManualAccessibility=\(m1.rawValue), AXEnhancedUserInterface=\(m2.rawValue)")
Thread.sleep(forTimeInterval: 0.35)

func attr(_ e: AXUIElement, _ name: String) -> CFTypeRef? {
    var v: CFTypeRef?
    guard AXUIElementCopyAttributeValue(e, name as CFString, &v) == .success else { return nil }
    return v
}

func dump(_ label: String, _ elem: AXUIElement?) {
    guard let elem else { print("\(label): nil"); return }
    let role = attr(elem, kAXRoleAttribute) as? String ?? "(nil)"
    let subrole = attr(elem, kAXSubroleAttribute) as? String ?? "(nil)"
    let title = attr(elem, kAXTitleAttribute) as? String ?? "(nil)"
    let val = attr(elem, kAXValueAttribute) as? String
    let numChars = attr(elem, kAXNumberOfCharactersAttribute) as? Int
    let focused = attr(elem, kAXFocusedAttribute) as? Bool
    let editable = attr(elem, "AXEditable") as? Bool
    let childCount = (attr(elem, kAXChildrenAttribute) as? [AXUIElement])?.count ?? 0
    print("\(label): role=\(role) subrole=\(subrole) title=\(title) focused=\(String(describing: focused)) editable=\(String(describing: editable)) numChars=\(String(describing: numChars)) children=\(childCount) value=\(val.map { "\"\($0.prefix(80))\"" } ?? "nil")")
}

let sysWide = AXUIElementCreateSystemWide()
let appFocused = attr(appElem, kAXFocusedUIElementAttribute).flatMap { CFGetTypeID($0) == AXUIElementGetTypeID() ? ($0 as! AXUIElement) : nil }
let sysFocused = attr(sysWide, kAXFocusedUIElementAttribute).flatMap { CFGetTypeID($0) == AXUIElementGetTypeID() ? ($0 as! AXUIElement) : nil }

dump("app.AXFocusedUIElement", appFocused)
dump("sys.AXFocusedUIElement", sysFocused)

if let root = appFocused ?? (attr(appElem, kAXFocusedWindowAttribute).flatMap { CFGetTypeID($0) == AXUIElementGetTypeID() ? ($0 as! AXUIElement) : nil }) {
    print("\n=== Descendant Editable/WebArea Scan (first 80 nodes) ===")
    var queue: [(AXUIElement, Int)] = [(root, 0)]
    var idx = 0
    while idx < queue.count && idx < 80 {
        let (node, depth) = queue[idx]
        idx += 1
        let role = attr(node, kAXRoleAttribute) as? String ?? "?"
        if ["AXWebArea", "AXTextArea", "AXTextField", "AXComboBox"].contains(role) || (attr(node, "AXEditable") as? Bool) == true {
            dump("  [d=\(depth)]", node)
        }
        if depth < 10, let children = attr(node, kAXChildrenAttribute) as? [AXUIElement] {
            for c in children where queue.count < 80 {
                queue.append((c, depth + 1))
            }
        }
    }
}
