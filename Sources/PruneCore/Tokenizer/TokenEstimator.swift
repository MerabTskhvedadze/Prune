import Foundation

/// Fast, deterministic BPE-aware token estimator modeled after cl100k_base / o200k_base tokenization.
///
/// Designed for sub-millisecond live scoring and to preserve tokenizer-aware compression properties:
/// - Standard English words map to ~1 token for common short words and ~1 token per 4–5 chars for long words.
/// - CamelCase / snake_case identifiers split on semantic boundaries.
/// - Digits chunk in groups of up to 3 digits per token (matching GPT/Claude BPE behavior).
/// - Unnatural consonant-only / vowel-dropped shorthand incurs a subword penalty (discouraging BPE-hostile abbreviations).
public enum TokenEstimator {

    /// Estimates the BPE token count for `text`.
    public static func estimateTokens(_ text: String) -> Int {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return 0 }

        var tokens = 0
        var index = trimmed.startIndex

        while index < trimmed.endIndex {
            let ch = trimmed[index]

            // Whitespace runs: single spaces normally fold into the following word token in BPE,
            // while newlines and multi-space indentation consume dedicated tokens.
            if ch.isWhitespace {
                var newlineCount = 0
                var spaceCount = 0
                while index < trimmed.endIndex && trimmed[index].isWhitespace {
                    if trimmed[index] == "\n" {
                        newlineCount += 1
                    } else {
                        spaceCount += 1
                    }
                    index = trimmed.index(after: index)
                }
                tokens += newlineCount
                if spaceCount > 1 {
                    tokens += max(1, spaceCount / 4)
                }
                continue
            }

            // Letter runs (words or identifiers)
            if ch.isLetter {
                let start = index
                while index < trimmed.endIndex && (trimmed[index].isLetter || trimmed[index] == "'") {
                    index = trimmed.index(after: index)
                }
                let word = trimmed[start..<index]
                tokens += estimateWordTokens(word)
                continue
            }

            // Digit runs (cl100k_base / o200k_base merge 1–3 consecutive digits into a single token)
            if ch.isNumber {
                var count = 0
                while index < trimmed.endIndex && trimmed[index].isNumber {
                    count += 1
                    index = trimmed.index(after: index)
                }
                tokens += (count + 2) / 3
                continue
            }

            // Punctuation / symbols: common pairs like `->`, `::`, `==`, `!=`, `<=`, `>=`, `&&`, `||`, `...`
            // are single BPE tokens; standalone punctuation is 1 token.
            let next = trimmed.index(after: index)
            if next < trimmed.endIndex {
                let pair = trimmed[index...next]
                if twoCharTokens.contains(String(pair)) {
                    tokens += 1
                    index = trimmed.index(after: next)
                    continue
                }
            }
            tokens += 1
            index = next
        }

        return max(1, tokens)
    }

    public static func savings(original: String, compressed: String) -> TokenSavings {
        TokenSavings(
            originalTokens: estimateTokens(original),
            compressedTokens: estimateTokens(compressed),
            originalCharacters: original.count,
            compressedCharacters: compressed.count
        )
    }

    // MARK: - Word Heuristics

    private static let twoCharTokens: Set<String> = [
        "->", "=>", "::", "==", "!=", "<=", ">=", "&&", "||", "//", "/*", "*/", "--", "++", ":=", ".."
    ]

    private static let vowelSet: Set<Character> = ["a", "e", "i", "o", "u", "y", "A", "E", "I", "O", "U", "Y"]

    private static func estimateWordTokens(_ word: Substring) -> Int {
        let length = word.count
        guard length > 0 else { return 0 }

        // Split camelCase transitions (e.g., `SystemLanguageModel` -> 3 chunks)
        let camelSegments = countCamelTransitions(word)
        if camelSegments > 1 {
            return max(camelSegments, (length + 4) / 5)
        }

        // Penalize vowel-dropped pseudo-shorthand (e.g., "bldg", "expns", "trckr") of 4+ lowercase letters:
        // BPE splits unfamiliar consonant clusters into 2+ subword tokens instead of 1 common word token.
        if length >= 4, word.allSatisfy({ $0.isLowercase }), !word.contains(where: { vowelSet.contains($0) }) {
            return max(2, (length + 1) / 2)
        }

        // Contractions like `don't` / `I'm` typically tokenize as 2 tokens (`don` + `'t`) in cl100k_base.
        if word.contains("'") && length >= 3 {
            return 2 + max(0, (length - 6) / 5)
        }

        if length <= 7 {
            return 1
        }
        return 1 + (length - 4) / 4
    }

    private static func countCamelTransitions(_ word: Substring) -> Int {
        var segments = 1
        var prevWasLower = false
        for ch in word {
            if ch.isUppercase && prevWasLower {
                segments += 1
            }
            prevWasLower = ch.isLowercase
        }
        return segments
    }
}
