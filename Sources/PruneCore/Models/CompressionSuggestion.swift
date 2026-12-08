import Foundation

/// A UTF-16 offset span matching macOS Accessibility (`CFRange` / `NSRange`) indexing.
public struct UTF16Span: Sendable, Equatable, Hashable, Codable {
    public let location: Int
    public let length: Int

    public init(location: Int, length: Int) {
        self.location = max(0, location)
        self.length = max(0, length)
    }

    public var endLocation: Int { location + length }

    public var nsRange: NSRange {
        NSRange(location: location, length: length)
    }

    public init(nsRange: NSRange) {
        self.init(location: nsRange.location, length: nsRange.length)
    }

    /// Converts this UTF-16 span to a `Range<String.Index>` in `text`, if valid.
    public func stringRange(in text: String) -> Range<String.Index>? {
        let utf16 = text.utf16
        guard location >= 0, length >= 0, location + length <= utf16.count else {
            return nil
        }
        guard
            let startUTF16 = utf16.index(utf16.startIndex, offsetBy: location, limitedBy: utf16.endIndex),
            let endUTF16 = utf16.index(startUTF16, offsetBy: length, limitedBy: utf16.endIndex),
            let start = String.Index(startUTF16, within: text),
            let end = String.Index(endUTF16, within: text)
        else {
            return nil
        }
        return start..<end
    }

    /// Creates a UTF-16 span from a `Range<String.Index>` inside `text`.
    public static func from(_ range: Range<String.Index>, in text: String) -> UTF16Span {
        let utf16 = text.utf16
        let start = utf16.distance(from: utf16.startIndex, to: range.lowerBound)
        let length = utf16.distance(from: range.lowerBound, to: range.upperBound)
        return UTF16Span(location: start, length: length)
    }
}

/// Which local compression tier produced a suggestion.
public enum CompressionTier: String, Sendable, Equatable, Hashable, Codable {
    case tier1Deterministic = "tier1"
    case tier2AppleFoundationModels = "tier2_apple"
    case tier2Ollama = "tier2_ollama"

    public var displayLabel: String {
        switch self {
        case .tier1Deterministic: return "Instant"
        case .tier2AppleFoundationModels: return "Apple Intelligence"
        case .tier2Ollama: return "Ollama Local"
        }
    }
}

/// High-level category of filler or verbosity trimmed from a prompt.
public enum RuleCategory: String, Sendable, Equatable, Hashable, Codable, CaseIterable {
    case politeness
    case hedging
    case filler
    case verboseFraming
    case redundancy
    case semanticRewrite

    public var displayName: String {
        switch self {
        case .politeness: return "Politeness"
        case .hedging: return "Hedging"
        case .filler: return "Filler"
        case .verboseFraming: return "Verbose Framing"
        case .redundancy: return "Redundancy"
        case .semanticRewrite: return "Semantic Rewrite"
        }
    }
}

/// Estimated BPE token reduction metrics for a rewrite.
public struct TokenSavings: Sendable, Equatable, Hashable, Codable {
    public let originalTokens: Int
    public let compressedTokens: Int
    public let originalCharacters: Int
    public let compressedCharacters: Int

    public init(
        originalTokens: Int,
        compressedTokens: Int,
        originalCharacters: Int,
        compressedCharacters: Int
    ) {
        self.originalTokens = max(0, originalTokens)
        self.compressedTokens = max(0, compressedTokens)
        self.originalCharacters = max(0, originalCharacters)
        self.compressedCharacters = max(0, compressedCharacters)
    }

    public var savedTokens: Int {
        max(0, originalTokens - compressedTokens)
    }

    public var reductionPercent: Int {
        guard originalTokens > 0, savedTokens > 0 else { return 0 }
        return Int((Double(savedTokens) / Double(originalTokens) * 100.0).rounded())
    }

    public var isSubtractive: Bool {
        compressedTokens < originalTokens && compressedCharacters < originalCharacters
    }

    public var formattedBadge: String {
        "-\(reductionPercent)% tokens"
    }

    public var formattedCompactDelta: String {
        "-\(savedTokens) tok (\(originalTokens)→\(compressedTokens))"
    }
}

/// A verified, subtractive prompt-compression suggestion ready for UI display and in-place replacement.
public struct CompressionSuggestion: Sendable, Equatable, Identifiable {
    public let id: UUID
    public let originalText: String
    public let compressedText: String
    /// UTF-16 span in the observed host text buffer that `originalText` occupies.
    public let targetUTF16Span: UTF16Span
    public let savings: TokenSavings
    public let diff: [DiffSegment]
    public let matchedCategories: [RuleCategory]
    public let appliedRuleIDs: [String]
    public let tier: CompressionTier
    public let latencyMs: Double

    public init(
        id: UUID = UUID(),
        originalText: String,
        compressedText: String,
        targetUTF16Span: UTF16Span,
        savings: TokenSavings,
        diff: [DiffSegment],
        matchedCategories: [RuleCategory],
        appliedRuleIDs: [String],
        tier: CompressionTier,
        latencyMs: Double
    ) {
        self.id = id
        self.originalText = originalText
        self.compressedText = compressedText
        self.targetUTF16Span = targetUTF16Span
        self.savings = savings
        self.diff = diff
        self.matchedCategories = matchedCategories
        self.appliedRuleIDs = appliedRuleIDs
        self.tier = tier
        self.latencyMs = latencyMs
    }
}
