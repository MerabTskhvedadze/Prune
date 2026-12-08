import Foundation

/// Normalizes whitespace, punctuation, and sentence capitalization after deterministic rule passes
/// without disturbing line breaks, protected-zone placeholders (`⟦PZ0⟧`), or standard English spelling.
public enum TextNormalizer {

    private static let multiHorizontalSpace = try! NSRegularExpression(pattern: #"[ \t]{2,}"#)
    private static let spaceBeforePunct = try! NSRegularExpression(pattern: #"[ \t]+([,.;:!?])"#)
    private static let leadingOrphanPunct = try! NSRegularExpression(pattern: #"(?m)^[ \t]*[,;:\-–—]+[ \t]*"#)
    private static let duplicatePunct = try! NSRegularExpression(pattern: #"([,;:]){2,}"#)
    private static let emptyMiddleComma = try! NSRegularExpression(pattern: #",[ \t]*([.!?:])"#)
    private static let excessBlankLines = try! NSRegularExpression(pattern: #"\n{3,}"#)
    private static let sentenceBoundarySpace = try! NSRegularExpression(pattern: #"([.!?])[ \t]+([a-z])"#)

    private static let interrogativeStarts: Set<String> = [
        "who", "what", "when", "where", "why", "how", "which",
        "is", "are", "was", "were", "do", "does", "did", "can", "could", "should", "will", "would", "has", "have"
    ]

    public static func normalize(
        _ text: String,
        preserveInitialCapitalization: Bool,
        strippedQuestionWrapper: Bool
    ) -> String {
        var result = text

        result = replace(result, with: multiHorizontalSpace, template: " ")
        result = replace(result, with: spaceBeforePunct, template: "$1")
        result = replace(result, with: leadingOrphanPunct, template: "")
        result = replace(result, with: emptyMiddleComma, template: "$1")
        result = replace(result, with: duplicatePunct, template: "$1")
        result = replace(result, with: excessBlankLines, template: "\n\n")

        // Trim horizontal whitespace on each line while preserving intentional newlines.
        let lines = result.split(separator: "\n", omittingEmptySubsequences: false)
        result = lines
            .map { $0.trimmingCharacters(in: CharacterSet(charactersIn: " \t")) }
            .joined(separator: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)

        // If a polite question wrapper ("Could you please ...?") was removed and the remaining
        // text is an imperative command rather than an actual question, drop the trailing '?'.
        if strippedQuestionWrapper && result.hasSuffix("?") {
            let firstWord = firstLowercasedWord(in: result)
            if !interrogativeStarts.contains(firstWord) {
                result.removeLast()
                result = result.trimmingCharacters(in: .whitespaces)
            }
        }

        // Capitalize sentence starts after `. `, `! `, `? ` when a rule exposed a lowercase word.
        result = capitalizeAfterSentenceEnd(result)

        // Restore sentence-initial capitalization when original text began capitalized.
        if preserveInitialCapitalization, let first = result.first, first.isLowercase {
            result.replaceSubrange(result.startIndex...result.startIndex, with: String(first).uppercased())
        }

        return result
    }

    private static func replace(_ text: String, with regex: NSRegularExpression, template: String) -> String {
        let range = NSRange(location: 0, length: text.utf16.count)
        return regex.stringByReplacingMatches(in: text, options: [], range: range, withTemplate: template)
    }

    private static func firstLowercasedWord(in text: String) -> String {
        var word = ""
        for ch in text {
            if ch.isLetter {
                word.append(ch.lowercased())
            } else if !word.isEmpty {
                break
            }
        }
        return word
    }

    private static func capitalizeAfterSentenceEnd(_ text: String) -> String {
        let range = NSRange(location: 0, length: text.utf16.count)
        let matches = sentenceBoundarySpace.matches(in: text, options: [], range: range)
        guard !matches.isEmpty else { return text }

        var mutable = text
        for match in matches.reversed() {
            let letterNSRange = match.range(at: 2)
            guard let swiftRange = Range(letterNSRange, in: mutable) else { continue }
            let upper = mutable[swiftRange].uppercased()
            mutable.replaceSubrange(swiftRange, with: upper)
        }
        return mutable
    }
}
