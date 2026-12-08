import Foundation

/// Categories of prompt content that Prune must NEVER modify or delete.
public enum ProtectionKind: String, Sendable, Equatable, Hashable, Codable, CaseIterable {
    case fencedCodeBlock
    case inlineCode
    case stackTrace
    case url
    case filePath
    case quotedString
    case cliFlag
    case numberOrVersion
}

/// An immutable slice of a prompt identified by `ProtectedZoneParser`.
public struct ProtectedZone: Sendable, Equatable {
    public let kind: ProtectionKind
    public let range: Range<String.Index>
    public let utf16Span: UTF16Span
    public let text: String

    public init(kind: ProtectionKind, range: Range<String.Index>, utf16Span: UTF16Span, text: String) {
        self.kind = kind
        self.range = range
        self.utf16Span = utf16Span
        self.text = text
    }
}

/// Canonical hard constraint token that must survive any compression pass.
public enum HardConstraint: String, Sendable, Equatable, Hashable, CaseIterable {
    case mustNot = "must not"
    case must = "must"
    case never = "never"
    case only = "only"
    case doNot = "do not"
    case cannot = "cannot"
    case strictly = "strictly"
    case always = "always"
    case required = "required"
    case exactly = "exactly"
    case without = "without"
    case except = "except"
    case forbidden = "forbidden"
    case prohibited = "prohibited"
}

/// Output of masking protected zones prior to running Tier 1 or Tier 2 compression.
public struct MaskedPrompt: Sendable, Equatable {
    public let originalText: String
    /// Text where each protected zone has been replaced with a unique placeholder (`⟦PZ0⟧`, `⟦PZ1⟧`, ...).
    public let maskedText: String
    /// Ordered mapping from placeholder token to its exact verbatim original text.
    public let placeholders: [(token: String, original: String)]
    public let zones: [ProtectedZone]
    /// Hard-constraint directives detected in the mutable prose outside protected zones.
    public let hardConstraints: Set<HardConstraint>

    public init(
        originalText: String,
        maskedText: String,
        placeholders: [(token: String, original: String)],
        zones: [ProtectedZone],
        hardConstraints: Set<HardConstraint>
    ) {
        self.originalText = originalText
        self.maskedText = maskedText
        self.placeholders = placeholders
        self.zones = zones
        self.hardConstraints = hardConstraints
    }

    public static func == (lhs: MaskedPrompt, rhs: MaskedPrompt) -> Bool {
        lhs.originalText == rhs.originalText
            && lhs.maskedText == rhs.maskedText
            && lhs.zones == rhs.zones
            && lhs.hardConstraints == rhs.hardConstraints
            && lhs.placeholders.count == rhs.placeholders.count
            && zip(lhs.placeholders, rhs.placeholders).allSatisfy { $0.token == $1.token && $0.original == $1.original }
    }
}
