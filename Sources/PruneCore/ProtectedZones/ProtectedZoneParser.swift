import Foundation

/// Deterministically locates, masks, restores, and verifies protected prompt zones
/// (code blocks, inline code, stack traces, file paths, URLs, quoted strings, numbers/versions,
/// CLI flags, and hard constraint words).
public enum ProtectedZoneParser {

    private struct CompiledDetector: @unchecked Sendable {
        let kind: ProtectionKind
        let regex: NSRegularExpression
    }

    /// Detectors ordered by precedence (higher-precedence outer structures claim spans first).
    private static let detectors: [CompiledDetector] = {
        let specs: [(ProtectionKind, String, NSRegularExpression.Options)] = [
            // 1. Fenced code blocks (closed or unclosed while user is still typing)
            (.fencedCodeBlock, #"(?m)^[ \t]*```[^\n]*\n[\s\S]*?(?:^[ \t]*```[ \t]*$|\z)"#, []),
            (.fencedCodeBlock, #"(?m)^[ \t]*~~~[^\n]*\n[\s\S]*?(?:^[ \t]*~~~[ \t]*$|\z)"#, []),

            // 2. Inline code spans
            (.inlineCode, #"`[^`\n]+`"#, []),

            // 2b. Call identifiers in unfenced code (`utilize(cache)`), so prose rules never rename them
            (.inlineCode, #"\b[A-Za-z_][A-Za-z0-9_.]*(?=\()"#, []),

            // 3. Stack traces across Python, JS/TS, Java, Swift, Rust, Go
            (.stackTrace, #"(?m)^[ \t]*Traceback \(most recent call last\):[^\n]*$"#, []),
            (.stackTrace, #"(?m)^[ \t]*File "[^"]+", line \d+[^\n]*$"#, []),
            (.stackTrace, #"(?m)^[ \t]*at[ \t]+\S+[ \t]+\([^)\n]+:\d+(?::\d+)?\)[^\n]*$"#, []),
            (.stackTrace, #"(?m)^[ \t]*at[ \t]+\S+\.(?:java|kt|swift|ts|tsx|js|jsx|py|go|rs|rb|cs):\d+[^\n]*$"#, []),
            (.stackTrace, #"(?m)^[ \t]*\d+[ \t]+\S+[ \t]+0x[0-9a-fA-F]+[ \t]+[^\n]*$"#, []),
            (.stackTrace, #"(?m)^[ \t]*Caused by:[^\n]*$"#, []),
            (.stackTrace, #"(?m)^[ \t]*thread '[^']+' panicked at [^\n]*$"#, []),

            // 4. URLs
            (.url, #"https?://[^\s<>()\[\]\"']+|file://[^\s<>()\[\]\"']+"#, []),

            // 5. File paths (POSIX absolute/home/relative, multi-segment with extension, Windows, or common code filenames)
            (.filePath, #"(?<![A-Za-z0-9_])(?:~\/?|\.\.?\/?|\/)(?:[A-Za-z0-9._-]+\/)*[A-Za-z0-9._-]+(?::\d+(?::\d+)?)?"#, []),
            (.filePath, #"(?<![A-Za-z0-9_])(?:[A-Za-z0-9._-]+\/)+[A-Za-z0-9._-]+\.[A-Za-z0-9]{1,8}(?::\d+(?::\d+)?)?"#, []),
            (.filePath, #"(?<![A-Za-z0-9_])[A-Za-z]:\\(?:[^\s\\/:*?"<>|]+\\)*[^\s\\/:*?"<>|]+"#, []),
            (.filePath, #"(?<![A-Za-z0-9_./-])[A-Za-z0-9_-]+\.(?:swift|ts|tsx|js|jsx|py|rs|go|java|kt|c|cc|cpp|h|hpp|m|mm|rb|php|sh|zsh|bash|json|yaml|yml|toml|plist|xml|html|css|scss|sql|md|env|xcodeproj|pbxproj|lock)\b(?::\d+(?::\d+)?)?"#, []),

            // 6. Exact quoted strings (single quotes exclude contractions like don't / I'm)
            (.quotedString, #""[^"\n]{1,240}""#, []),
            (.quotedString, #"(?<![A-Za-z0-9_])'[^'\n]{1,240}'(?![A-Za-z0-9_])"#, []),

            // 7. CLI flags (--strict, --max-tokens=512)
            (.cliFlag, #"(?<![A-Za-z0-9_-])--[A-Za-z0-9][A-Za-z0-9_-]*(?:=[^\s]+)?"#, []),

            // 8. Semantic versions, dates, percentages, measurements, and numbers
            (.numberOrVersion, #"\bv?\d+\.\d+(?:\.\d+)*(?:-[A-Za-z0-9._-]+)?\b"#, []),
            (.numberOrVersion, #"(?<![A-Za-z_])\d+(?:[.,_]\d+)*(?:%|ms|s|ns|us|µs|KB|MB|GB|TB|px|pt|x)?\b"#, []),
        ]

        // A dropped detector removes a protection without a sign, so an invalid pattern must stop the app.
        return specs.map { kind, pattern, opts in
            guard let regex = try? NSRegularExpression(pattern: pattern, options: opts) else {
                preconditionFailure("Invalid built-in protected-zone regex: \(pattern)")
            }
            return CompiledDetector(kind: kind, regex: regex)
        }
    }()

    private struct ConstraintPattern: @unchecked Sendable {
        let constraint: HardConstraint
        let regex: NSRegularExpression
    }

    private static let constraintPatterns: [ConstraintPattern] = {
        let raw: [(HardConstraint, String)] = [
            (.mustNot, #"\bmust\s+not\b|\bmustn't\b"#),
            (.must, #"\bmust\b"#),
            (.never, #"\bnever\b"#),
            (.only, #"\bonly\b"#),
            (.doNot, #"\bdo\s+not\b|\bdon't\b"#),
            (.cannot, #"\bcannot\b|\bcan't\b|\bcan\s+not\b"#),
            (.strictly, #"\bstrictly\b"#),
            (.always, #"\balways\b"#),
            (.required, #"\brequired\b"#),
            (.exactly, #"\bexactly\b"#),
            (.without, #"\bwithout\b"#),
            (.except, #"\bexcept\b"#),
            (.forbidden, #"\bforbid(?:den|s)?\b"#),
            (.prohibited, #"\bprohibit(?:ed|s)?\b"#),
        ]
        return raw.map { constraint, pattern in
            guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else {
                preconditionFailure("Invalid built-in hard-constraint regex: \(pattern)")
            }
            return ConstraintPattern(constraint: constraint, regex: regex)
        }
    }()

    /// Extracts all non-overlapping protected zones in ascending order.
    public static func parse(_ text: String) -> [ProtectedZone] {
        guard !text.isEmpty else { return [] }
        let fullRange = NSRange(location: 0, length: text.utf16.count)
        var claimedRanges: [NSRange] = []
        var zones: [ProtectedZone] = []

        for detector in detectors {
            let matches = detector.regex.matches(in: text, options: [], range: fullRange)
            for match in matches {
                let nsRange = match.range
                guard nsRange.length > 0 else { continue }
                if overlaps(nsRange, existing: claimedRanges) {
                    continue
                }
                guard let swiftRange = Range(nsRange, in: text) else { continue }
                claimedRanges.append(nsRange)
                zones.append(
                    ProtectedZone(
                        kind: detector.kind,
                        range: swiftRange,
                        utf16Span: UTF16Span(nsRange: nsRange),
                        text: String(text[swiftRange])
                    )
                )
            }
        }

        return zones.sorted { $0.utf16Span.location < $1.utf16Span.location }
    }

    /// Replaces every protected zone with a unique placeholder token (`⟦PZ0⟧`, `⟦PZ1⟧`, ...)
    /// and records all hard-constraint keywords present in the remaining mutable prose.
    public static func mask(_ text: String) -> MaskedPrompt {
        let zones = parse(text)
        guard !zones.isEmpty else {
            return MaskedPrompt(
                originalText: text,
                maskedText: text,
                placeholders: [],
                zones: [],
                hardConstraints: extractHardConstraints(from: text)
            )
        }

        var masked = ""
        masked.reserveCapacity(text.count)
        var placeholders: [(token: String, original: String)] = []
        placeholders.reserveCapacity(zones.count)

        var cursor = text.startIndex
        for (index, zone) in zones.enumerated() {
            if cursor < zone.range.lowerBound {
                masked.append(contentsOf: text[cursor..<zone.range.lowerBound])
            }
            let token = "⟦PZ\(index)⟧"
            masked.append(token)
            placeholders.append((token: token, original: zone.text))
            cursor = zone.range.upperBound
        }
        if cursor < text.endIndex {
            masked.append(contentsOf: text[cursor..<text.endIndex])
        }

        let constraints = extractHardConstraints(from: masked)
        return MaskedPrompt(
            originalText: text,
            maskedText: masked,
            placeholders: placeholders,
            zones: zones,
            hardConstraints: constraints
        )
    }

    /// Restores every placeholder verbatim. Returns `nil` if any placeholder was dropped or duplicated.
    public static func unmask(_ maskedCandidate: String, placeholders: [(token: String, original: String)]) -> String? {
        var result = maskedCandidate
        for entry in placeholders {
            let occurrences = countOccurrences(of: entry.token, in: result)
            guard occurrences == 1 else {
                return nil
            }
            result = result.replacingOccurrences(of: entry.token, with: entry.original)
        }
        // Reject if any stray synthetic placeholder leaked into the output.
        if result.contains("⟦PZ") {
            return nil
        }
        return result
    }

    /// Verifies that every protected zone and every hard-constraint keyword from `original`
    /// survived untouched in `candidate`.
    public static func verifyInvariants(original: MaskedPrompt, candidate: String) -> Bool {
        // 1. Every protected zone's exact text must appear at least as many times as in original.
        var expectedZoneCounts: [String: Int] = [:]
        for zone in original.zones {
            expectedZoneCounts[zone.text, default: 0] += 1
        }
        for (zoneText, requiredCount) in expectedZoneCounts {
            if countOccurrences(of: zoneText, in: candidate) < requiredCount {
                return false
            }
        }

        // 2. Every hard constraint present in mutable prose must still be present in candidate prose.
        if !original.hardConstraints.isEmpty {
            let candidateMasked = mask(candidate)
            let candidateConstraints = candidateMasked.hardConstraints
            for constraint in original.hardConstraints {
                if !candidateConstraints.contains(constraint) {
                    return false
                }
            }
        }

        return true
    }

    /// Extracts canonical hard-constraint directives from text.
    public static func extractHardConstraints(from text: String) -> Set<HardConstraint> {
        // "if you don't mind" is politeness, not a directive. Without this, removing it fails the invariant check.
        let text = text.replacingOccurrences(
            of: #"if\s+you\s+don't\s+mind"#,
            with: "",
            options: [.regularExpression, .caseInsensitive]
        )
        guard !text.isEmpty else { return [] }
        let fullRange = NSRange(location: 0, length: text.utf16.count)
        var found: Set<HardConstraint> = []
        for item in constraintPatterns {
            if item.regex.firstMatch(in: text, options: [], range: fullRange) != nil {
                found.insert(item.constraint)
            }
        }
        return found
    }

    // MARK: - Helpers

    private static func overlaps(_ candidate: NSRange, existing: [NSRange]) -> Bool {
        let candidateEnd = candidate.location + candidate.length
        for range in existing {
            let rangeEnd = range.location + range.length
            if candidate.location < rangeEnd && range.location < candidateEnd {
                return true
            }
        }
        return false
    }

    private static func countOccurrences(of needle: String, in haystack: String) -> Int {
        guard !needle.isEmpty else { return 0 }
        var count = 0
        var searchStart = haystack.startIndex
        while searchStart < haystack.endIndex,
              let range = haystack.range(of: needle, range: searchStart..<haystack.endIndex)
        {
            count += 1
            searchStart = range.upperBound
        }
        return count
    }
}
