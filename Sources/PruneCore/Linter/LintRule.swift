import Foundation

/// A single deterministic Tier 1 prompt-compression rewrite rule.
public struct LintRule: Sendable {
    public let id: String
    public let category: RuleCategory
    public let pattern: String
    public let replacement: String
    /// True when this rule removes a polite question wrapper ("Could you please ...?")
    /// so a trailing question mark on a non-question imperative may be normalized away.
    public let stripsQuestionWrapper: Bool

    // NSRegularExpression is thread-safe for matching once compiled.
    private let compiled: CompiledRegex

    private struct CompiledRegex: @unchecked Sendable {
        let regex: NSRegularExpression
    }

    public init?(
        id: String,
        category: RuleCategory,
        pattern: String,
        replacement: String,
        options: NSRegularExpression.Options = [.caseInsensitive],
        stripsQuestionWrapper: Bool = false
    ) {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: options) else {
            return nil
        }
        self.id = id
        self.category = category
        self.pattern = pattern
        self.replacement = replacement
        self.stripsQuestionWrapper = stripsQuestionWrapper
        self.compiled = CompiledRegex(regex: regex)
    }

    /// Applies this rule across `text`, returning the rewritten string and whether any match fired.
    public func apply(to text: String) -> (output: String, matched: Bool) {
        let range = NSRange(location: 0, length: text.utf16.count)
        guard compiled.regex.firstMatch(in: text, options: [], range: range) != nil else {
            return (text, false)
        }
        let replaced = compiled.regex.stringByReplacingMatches(
            in: text,
            options: [],
            range: range,
            withTemplate: replacement
        )
        return (replaced, replaced != text)
    }
}
