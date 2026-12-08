import Foundation
import PruneCore

/// Coordinates Prune's two-tier local compression pipeline:
/// - Tier 1 (synchronous, <5 ms): Deterministic `Tier1Linter`.
/// - Tier 2 (async, on pause ~600 ms or hotkey): On-device `FoundationModelsProvider` with `OllamaProvider` fallback.
///
/// Both tiers share identical safety guarantees:
/// - Sensitive content is skipped.
/// - Protected zones (`⟦PZ#⟧`) and hard constraints (`must`, `never`, `only`, `do not`, etc.) are verified verbatim.
/// - Subtractive only: any candidate that fails to reduce tokens is discarded.
public struct CompressionCoordinator: Sendable {
    public let tier1: Tier1Linter
    public let foundationModels: any Tier2CompressionProvider
    public let ollama: any Tier2CompressionProvider

    public init(
        tier1: Tier1Linter = Tier1Linter(),
        foundationModels: any Tier2CompressionProvider = FoundationModelsProvider(),
        ollama: any Tier2CompressionProvider = OllamaProvider()
    ) {
        self.tier1 = tier1
        self.foundationModels = foundationModels
        self.ollama = ollama
    }

    /// Synchronous Tier 1 pass (< 5 ms) safe to call on every debounced keystroke.
    public func analyzeTier1(
        bufferText: String,
        caretUTF16Offset: Int? = nil,
        bufferWindowUTF16Offset: Int = 0
    ) -> CompressionSuggestion? {
        tier1.analyze(
            bufferText: bufferText,
            caretUTF16Offset: caretUTF16Offset,
            bufferWindowUTF16Offset: bufferWindowUTF16Offset
        )
    }

    /// Resolves which Tier 2 local engine is currently ready under `preference`.
    public func activeTier2Provider(for preference: Tier2BackendPreference) async -> (any Tier2CompressionProvider)? {
        switch preference {
        case .off:
            return nil
        case .appleFoundationModels:
            return await foundationModels.availability().isAvailable ? foundationModels : nil
        case .ollama:
            return await ollama.availability().isAvailable ? ollama : nil
        case .auto:
            if await foundationModels.availability().isAvailable {
                return foundationModels
            }
            if await ollama.availability().isAvailable {
                return ollama
            }
            return nil
        }
    }

    /// Async Tier 2 semantic compression pass. Always masks protected zones before invoking the local
    /// model, restores them verbatim, verifies hard constraints, and enforces strictly subtractive token reduction.
    public func analyzeTier2(
        text: String,
        targetUTF16Span: UTF16Span,
        preference: Tier2BackendPreference
    ) async -> CompressionSuggestion? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.utf16.count >= 24,
              trimmed.utf16.count <= tier1.configuration.maxAnalyzedUTF16Length,
              !SensitiveTextGuard.containsSensitiveData(trimmed)
        else {
            return nil
        }

        guard let provider = await activeTier2Provider(for: preference) else {
            return nil
        }

        let start = DispatchTime.now().uptimeNanoseconds
        let originalMasked = ProtectedZoneParser.mask(trimmed)

        // Pre-pass with Tier 1 so Tier 2 can focus on deeper semantic compression.
        let seedMasked: MaskedPrompt
        if let tier1Result = tier1.analyze(bufferText: trimmed) {
            seedMasked = ProtectedZoneParser.mask(tier1Result.compressedText)
        } else {
            seedMasked = originalMasked
        }

        do {
            let rawCandidate = try await provider.compressMasked(seedMasked.maskedText)
            guard let restored = ProtectedZoneParser.unmask(rawCandidate, placeholders: seedMasked.placeholders) else {
                return nil
            }
            let candidate = restored.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !candidate.isEmpty, candidate != trimmed else {
                return nil
            }
            // Enforce all protected-zone & hard-constraint invariants against the ORIGINAL prompt.
            guard ProtectedZoneParser.verifyInvariants(original: originalMasked, candidate: candidate) else {
                return nil
            }
            let savings = TokenEstimator.savings(original: trimmed, compressed: candidate)
            guard savings.isSubtractive,
                  savings.savedTokens >= tier1.configuration.minTokensSaved,
                  savings.reductionPercent >= tier1.configuration.minReductionPercent
            else {
                return nil
            }

            let elapsedMs = Double(DispatchTime.now().uptimeNanoseconds - start) / 1_000_000.0
            return CompressionSuggestion(
                originalText: trimmed,
                compressedText: candidate,
                targetUTF16Span: targetUTF16Span,
                savings: savings,
                diff: WordDiffBuilder.diff(original: trimmed, compressed: candidate),
                matchedCategories: [.semanticRewrite],
                appliedRuleIDs: ["tier2.\(provider.tier.rawValue)"],
                tier: provider.tier,
                latencyMs: elapsedMs
            )
        } catch {
            return nil
        }
    }
}
