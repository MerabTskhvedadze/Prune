import Foundation

/// Configuration knobs for the deterministic Tier 1 linter.
public struct Tier1Configuration: Sendable, Equatable, Codable {
    /// Minimum token reduction percentage required before surfacing a suggestion pill.
    public var minReductionPercent: Int
    /// Minimum absolute tokens saved required before surfacing a suggestion pill.
    public var minTokensSaved: Int
    /// Maximum prompt slice length processed live.
    public var maxAnalyzedUTF16Length: Int
    /// Threshold above which Prune scopes analysis to the active paragraph around the caret.
    public var paragraphScopingThresholdUTF16: Int
    public var enabledCategories: Set<RuleCategory>

    public init(
        minReductionPercent: Int = 12,
        minTokensSaved: Int = 2,
        maxAnalyzedUTF16Length: Int = 4_000,
        paragraphScopingThresholdUTF16: Int = 1_500,
        enabledCategories: Set<RuleCategory> = Set(RuleCategory.allCases)
    ) {
        self.minReductionPercent = minReductionPercent
        self.minTokensSaved = minTokensSaved
        self.maxAnalyzedUTF16Length = maxAnalyzedUTF16Length
        self.paragraphScopingThresholdUTF16 = paragraphScopingThresholdUTF16
        self.enabledCategories = enabledCategories
    }
}

/// Sub-5ms deterministic prompt-compression linter.
///
/// Guarantees:
/// - Protected zones (code blocks, inline code, stack traces, paths, URLs, quotes, numbers, flags)
///   and hard-constraint words (`must`, `never`, `only`, `do not`, etc.) are never modified.
/// - Subtractive only: never emits a rewrite that increases tokens or characters.
/// - Zero network or LLM calls.
public struct Tier1Linter: Sendable {
    public let rules: [LintRule]
    public let configuration: Tier1Configuration

    public init(
        rules: [LintRule] = DefaultRules.all,
        configuration: Tier1Configuration = Tier1Configuration()
    ) {
        self.rules = rules
        self.configuration = configuration
    }

    /// Analyzes a buffer snapshot (optionally scoped to the active paragraph around `caretUTF16Offset`)
    /// and returns a verified suggestion when meaningful token savings exist.
    public func analyze(
        bufferText: String,
        caretUTF16Offset: Int? = nil,
        bufferWindowUTF16Offset: Int = 0
    ) -> CompressionSuggestion? {
        let startTime = DispatchTime.now().uptimeNanoseconds

        guard let slice = extractTargetSlice(
            from: bufferText,
            caretUTF16Offset: caretUTF16Offset,
            bufferWindowUTF16Offset: bufferWindowUTF16Offset
        ) else {
            return nil
        }

        let original = slice.text
        guard original.utf16.count >= 12, original.utf16.count <= configuration.maxAnalyzedUTF16Length else {
            return nil
        }

        // Skip sensitive prompts (API keys, JWTs, passwords, payment numbers).
        guard !SensitiveTextGuard.containsSensitiveData(original) else {
            return nil
        }

        // 1. Mask all protected zones before applying any prose rules.
        let masked = ProtectedZoneParser.mask(original)

        // 2. Apply deterministic rules sequentially over masked prose.
        var working = masked.maskedText
        var appliedRuleIDs: [String] = []
        var matchedCategories: [RuleCategory] = []
        var seenCategories: Set<RuleCategory> = []
        var strippedQuestionWrapper = false

        for rule in rules where configuration.enabledCategories.contains(rule.category) {
            let result = rule.apply(to: working)
            if result.matched {
                working = result.output
                appliedRuleIDs.append(rule.id)
                if seenCategories.insert(rule.category).inserted {
                    matchedCategories.append(rule.category)
                }
                if rule.stripsQuestionWrapper {
                    strippedQuestionWrapper = true
                }
            }
        }

        guard !appliedRuleIDs.isEmpty else {
            return nil
        }

        // 3. Normalize whitespace, punctuation, and sentence capitalization.
        let startedCapitalized = original.first(where: { $0.isLetter })?.isUppercase ?? false
        let normalizedMasked = TextNormalizer.normalize(
            working,
            preserveInitialCapitalization: startedCapitalized,
            strippedQuestionWrapper: strippedQuestionWrapper
        )

        guard !normalizedMasked.isEmpty else {
            return nil
        }

        // 4. Restore protected zones verbatim; fail closed if any placeholder was lost.
        guard let restored = ProtectedZoneParser.unmask(normalizedMasked, placeholders: masked.placeholders) else {
            return nil
        }

        let compressed = restored.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !compressed.isEmpty, compressed != original else {
            return nil
        }

        // 5. Enforce protected-zone and hard-constraint invariants.
        guard ProtectedZoneParser.verifyInvariants(original: masked, candidate: compressed) else {
            return nil
        }

        // 6. Enforce strictly subtractive compression meeting threshold.
        let savings = TokenEstimator.savings(original: original, compressed: compressed)
        guard savings.isSubtractive,
              savings.savedTokens >= configuration.minTokensSaved,
              savings.reductionPercent >= configuration.minReductionPercent
        else {
            return nil
        }

        let diff = WordDiffBuilder.diff(original: original, compressed: compressed)
        let elapsedMs = Double(DispatchTime.now().uptimeNanoseconds - startTime) / 1_000_000.0

        return CompressionSuggestion(
            originalText: original,
            compressedText: compressed,
            targetUTF16Span: slice.absoluteUTF16Span,
            savings: savings,
            diff: diff,
            matchedCategories: matchedCategories,
            appliedRuleIDs: appliedRuleIDs,
            tier: .tier1Deterministic,
            latencyMs: elapsedMs
        )
    }

    // MARK: - Target Slice Scoping

    private struct TargetSlice {
        let text: String
        let absoluteUTF16Span: UTF16Span
    }

    /// Selects either the full trimmed prompt (for standard AI chat boxes) or the active paragraph
    /// around the caret (when the focused field holds a long multi-paragraph document).
    private func extractTargetSlice(
        from bufferText: String,
        caretUTF16Offset: Int?,
        bufferWindowUTF16Offset: Int
    ) -> TargetSlice? {
        guard !bufferText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return nil
        }

        let candidateRange: Range<String.Index>
        if bufferText.utf16.count > configuration.paragraphScopingThresholdUTF16,
           let caretUTF16Offset
        {
            let localOffset = max(0, min(bufferText.utf16.count, caretUTF16Offset - bufferWindowUTF16Offset))
            candidateRange = activeParagraphRange(in: bufferText, utf16Offset: localOffset)
        } else {
            candidateRange = bufferText.startIndex..<bufferText.endIndex
        }

        // Trim outer leading/trailing whitespace so replacement preserves surrounding blank lines.
        guard let trimmedRange = trimOuterWhitespace(candidateRange, in: bufferText) else {
            return nil
        }

        let localSpan = UTF16Span.from(trimmedRange, in: bufferText)
        let absoluteSpan = UTF16Span(
            location: bufferWindowUTF16Offset + localSpan.location,
            length: localSpan.length
        )
        return TargetSlice(text: String(bufferText[trimmedRange]), absoluteUTF16Span: absoluteSpan)
    }

    private func activeParagraphRange(in text: String, utf16Offset: Int) -> Range<String.Index> {
        let utf16 = text.utf16
        let clamped = max(0, min(utf16.count, utf16Offset))
        let utf16Idx = utf16.index(utf16.startIndex, offsetBy: clamped)
        let caretIndex = String.Index(utf16Idx, within: text) ?? text.endIndex

        // Scan backward and forward to double-newline paragraph boundaries.
        var start = text.startIndex
        if let prevBreak = text[..<caretIndex].range(of: "\n\n", options: .backwards) {
            start = prevBreak.upperBound
        }

        var end = text.endIndex
        if let nextBreak = text[caretIndex...].range(of: "\n\n") {
            end = nextBreak.lowerBound
        }

        return start..<end
    }

    private func trimOuterWhitespace(_ range: Range<String.Index>, in text: String) -> Range<String.Index>? {
        var lower = range.lowerBound
        var upper = range.upperBound

        while lower < upper && text[lower].isWhitespace {
            lower = text.index(after: lower)
        }
        while upper > lower {
            let prev = text.index(before: upper)
            if text[prev].isWhitespace {
                upper = prev
            } else {
                break
            }
        }
        guard lower < upper else { return nil }
        return lower..<upper
    }
}
