import Foundation

/// Builds concise word-level diffs between original and compressed prompts for the floating pill UI.
public enum WordDiffBuilder {

    public static func diff(original: String, compressed: String) -> [DiffSegment] {
        if original == compressed {
            return original.isEmpty ? [] : [DiffSegment(id: 0, kind: .unchanged, text: original)]
        }

        let lhs = tokenize(original)
        let rhs = tokenize(compressed)

        // Guard against pathological O(n*m) tables on very large inputs; fall back to clean replace.
        if lhs.count * rhs.count > 40_000 {
            return [
                DiffSegment(id: 0, kind: .removed, text: original),
                DiffSegment(id: 1, kind: .added, text: compressed),
            ]
        }

        let m = lhs.count
        let n = rhs.count
        var dp = Array(repeating: Array(repeating: 0, count: n + 1), count: m + 1)

        if m > 0 && n > 0 {
            for i in stride(from: m - 1, through: 0, by: -1) {
                for j in stride(from: n - 1, through: 0, by: -1) {
                    if lhs[i].lowercased() == rhs[j].lowercased() {
                        dp[i][j] = dp[i + 1][j + 1] + 1
                    } else {
                        dp[i][j] = max(dp[i + 1][j], dp[i][j + 1])
                    }
                }
            }
        }

        var raw: [(DiffKind, String)] = []
        var i = 0
        var j = 0
        while i < m && j < n {
            if lhs[i].lowercased() == rhs[j].lowercased() {
                // Keep the compressed casing when words match case-insensitively (e.g. "build" -> "Build").
                raw.append((.unchanged, rhs[j]))
                i += 1
                j += 1
            } else if dp[i + 1][j] >= dp[i][j + 1] {
                raw.append((.removed, lhs[i]))
                i += 1
            } else {
                raw.append((.added, rhs[j]))
                j += 1
            }
        }
        while i < m {
            raw.append((.removed, lhs[i]))
            i += 1
        }
        while j < n {
            raw.append((.added, rhs[j]))
            j += 1
        }

        // Merge consecutive segments of identical DiffKind.
        var merged: [DiffSegment] = []
        for (kind, piece) in raw {
            if let last = merged.last, last.kind == kind {
                merged[merged.count - 1] = DiffSegment(id: last.id, kind: kind, text: last.text + piece)
            } else {
                merged.append(DiffSegment(id: merged.count, kind: kind, text: piece))
            }
        }
        return merged
    }

    /// Splits into whitespace runs, word runs, and single punctuation characters so spacing stays faithful.
    private static func tokenize(_ text: String) -> [String] {
        var tokens: [String] = []
        var index = text.startIndex
        while index < text.endIndex {
            let start = index
            let ch = text[index]
            if ch.isWhitespace {
                while index < text.endIndex && text[index].isWhitespace {
                    index = text.index(after: index)
                }
            } else if ch.isLetter || ch.isNumber || ch == "_" || ch == "'" {
                while index < text.endIndex {
                    let c = text[index]
                    if c.isLetter || c.isNumber || c == "_" || c == "'" {
                        index = text.index(after: index)
                    } else {
                        break
                    }
                }
            } else {
                index = text.index(after: index)
            }
            tokens.append(String(text[start..<index]))
        }
        return tokens
    }
}
