import Foundation

/// Detects credentials, API keys, private keys, and payment numbers so Prune
/// never suggests rewrites or passes sensitive text to any local Tier 2 model.
public enum SensitiveTextGuard {

    private static let compiledPatterns: [NSRegularExpression] = {
        let patterns: [String] = [
            #"sk-ant-[A-Za-z0-9_\-]{16,}"#,                    // Anthropic API key
            #"sk-proj-[A-Za-z0-9_\-]{20,}"#,                   // OpenAI project key
            #"sk-[A-Za-z0-9]{32,}"#,                           // OpenAI legacy / generic secret key
            #"gh[pousr]_[A-Za-z0-9]{20,}"#,                    // GitHub token
            #"AKIA[0-9A-Z]{16}"#,                              // AWS access key ID
            #"AIza[0-9A-Za-z_\-]{35}"#,                        // Google API key
            #"xox[baprs]-[0-9A-Za-z\-]{10,}"#,                 // Slack token
            #"-----BEGIN [A-Z ]*PRIVATE KEY-----"#,            // PEM private key
            #"eyJ[A-Za-z0-9_\-]{10,}\.[A-Za-z0-9_\-]{10,}\."#, // JWT
            #"(?i)\b(?:password|passwd|secret|api[_\- ]?key|access[_\- ]?token|bearer)\b\s*[:=]\s*\S{6,}"#,
            #"\b(?:\d[ \-]?){13,19}\b"#,                       // Payment card digit sequence
        ]
        return patterns.map { pattern in
            guard let regex = try? NSRegularExpression(pattern: pattern) else {
                preconditionFailure("Invalid built-in sensitive-text regex: \(pattern)")
            }
            return regex
        }
    }()

    public static func containsSensitiveData(_ text: String) -> Bool {
        guard !text.isEmpty else { return false }
        let fullRange = NSRange(location: 0, length: text.utf16.count)
        for regex in compiledPatterns {
            if regex.firstMatch(in: text, options: [], range: fullRange) != nil {
                return true
            }
        }
        return containsHighEntropyToken(text)
    }

    /// Catches long unbroken mixed-case alphanumeric secrets (e.g., 32+ char tokens) without spaces.
    private static func containsHighEntropyToken(_ text: String) -> Bool {
        for rawToken in text.split(whereSeparator: { $0.isWhitespace }) {
            let token = rawToken.trimmingCharacters(in: CharacterSet.punctuationCharacters)
            guard token.count >= 32 else { continue }
            // Ignore URLs and POSIX paths which can legitimately be long.
            if token.contains("://") || token.contains("/") { continue }
            let hasUpper = token.contains { $0.isUppercase }
            let hasLower = token.contains { $0.isLowercase }
            let hasDigit = token.contains { $0.isNumber }
            if hasUpper && hasLower && hasDigit {
                return true
            }
        }
        return false
    }
}
