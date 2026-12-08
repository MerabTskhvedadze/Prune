import Foundation
import Testing
@testable import PruneCore

@Suite("ProtectedZoneParser")
struct ProtectedZoneParserTests {

    @Test("Masks and restores fenced code blocks, inline code, paths, quotes, flags, and versions verbatim")
    func masksAllProtectedKinds() {
        let prompt = """
        Could you please update `Sources/Prune/App.swift` with --strict for v2.1.0 and keep "exact output"?
        ```swift
        // Could you please never touch code comments inside fences
        let x = 42
        ```
        """

        let masked = ProtectedZoneParser.mask(prompt)
        #expect(masked.zones.contains(where: { $0.kind == .fencedCodeBlock }))
        #expect(masked.zones.contains(where: { $0.kind == .inlineCode && $0.text == "`Sources/Prune/App.swift`" }))
        #expect(masked.zones.contains(where: { $0.kind == .cliFlag && $0.text == "--strict" }))
        #expect(masked.zones.contains(where: { $0.kind == .numberOrVersion && $0.text == "v2.1.0" }))
        #expect(masked.zones.contains(where: { $0.kind == .quotedString && $0.text == "\"exact output\"" }))

        // Original code comment inside fenced block must not appear in mutable masked text.
        #expect(!masked.maskedText.contains("let x = 42"))
        #expect(masked.maskedText.contains("⟦PZ0⟧"))

        // Round-trip unmask restores exact prompt verbatim.
        let restored = ProtectedZoneParser.unmask(masked.maskedText, placeholders: masked.placeholders)
        #expect(restored == prompt)
    }

    @Test("Protects unclosed fenced code block while user is mid-typing")
    func protectsUnclosedFence() {
        let prompt = """
        Could you please fix this:
        ```python
        def basically_hello():
            return "could you please"
        """
        let masked = ProtectedZoneParser.mask(prompt)
        #expect(masked.zones.contains(where: { $0.kind == .fencedCodeBlock }))
        #expect(!masked.maskedText.contains("basically_hello"))
    }

    @Test("Does not misclassify English contractions as single-quoted strings")
    func ignoresContractions() {
        let prompt = "I'm wondering if you don't mind explaining how it's built."
        let zones = ProtectedZoneParser.parse(prompt)
        #expect(!zones.contains(where: { $0.kind == .quotedString }))
    }

    @Test("Detects explicit single-quoted literals while ignoring contractions")
    func detectsSingleQuotedStrings() {
        let prompt = "Don't rename 'user_id' when it's serialized."
        let zones = ProtectedZoneParser.parse(prompt)
        #expect(zones.contains(where: { $0.kind == .quotedString && $0.text == "'user_id'" }))
    }

    @Test("Protects stack trace frames across Python and JS")
    func protectsStackTraces() {
        let prompt = """
        Could you please debug this crash?
        Traceback (most recent call last):
          File "/app/server.py", line 42, in handle_request
            at Router.dispatch (src/router.ts:88:12)
        """
        let zones = ProtectedZoneParser.parse(prompt)
        let stackZones = zones.filter { $0.kind == .stackTrace }
        #expect(stackZones.count >= 3)
    }

    @Test("Does not misclassify slash-prose like async/await as a file path")
    func avoidsFalseFilePathOnSlashProse() {
        let prompt = "Explain async/await and input/output handling in Swift."
        let zones = ProtectedZoneParser.parse(prompt)
        #expect(!zones.contains(where: { $0.kind == .filePath }))
    }

    @Test("Rejects unmasking when a placeholder is dropped or duplicated")
    func unmaskFailsClosedOnCorruption() {
        let prompt = "Fix `foo()` and `bar()`."
        let masked = ProtectedZoneParser.mask(prompt)
        #expect(masked.placeholders.count == 2)

        let dropped = masked.maskedText.replacingOccurrences(of: "⟦PZ1⟧", with: "")
        #expect(ProtectedZoneParser.unmask(dropped, placeholders: masked.placeholders) == nil)

        let duplicated = masked.maskedText + " ⟦PZ0⟧"
        #expect(ProtectedZoneParser.unmask(duplicated, placeholders: masked.placeholders) == nil)
    }

    @Test("Verifies hard constraint preservation invariant")
    func verifiesHardConstraints() {
        let prompt = "Could you please refactor `App.swift`? You must NEVER use regex and only return JSON."
        let masked = ProtectedZoneParser.mask(prompt)
        #expect(masked.hardConstraints.contains(.must))
        #expect(masked.hardConstraints.contains(.never))
        #expect(masked.hardConstraints.contains(.only))

        let valid = "Refactor `App.swift`. Must NEVER use regex; only return JSON."
        #expect(ProtectedZoneParser.verifyInvariants(original: masked, candidate: valid))

        let droppedNever = "Refactor `App.swift`. Must use regex; only return JSON."
        #expect(!ProtectedZoneParser.verifyInvariants(original: masked, candidate: droppedNever))

        let droppedCode = "Refactor App.swift. Must NEVER use regex; only return JSON."
        #expect(!ProtectedZoneParser.verifyInvariants(original: masked, candidate: droppedCode))
    }
}
