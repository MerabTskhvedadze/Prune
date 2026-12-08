import Foundation
import PruneCore

/// Availability state of a local Tier 2 compression provider.
public enum ProviderAvailability: Sendable, Equatable {
    case available
    case unavailable(reason: String)

    public var isAvailable: Bool {
        if case .available = self { return true }
        return false
    }

    public var statusDescription: String {
        switch self {
        case .available:
            return "Ready"
        case .unavailable(let reason):
            return reason
        }
    }
}

/// User preference for the optional Tier 2 semantic compression backend.
public enum Tier2BackendPreference: String, Sendable, Equatable, Codable, CaseIterable, Identifiable {
    case off = "off"
    case auto = "auto"
    case appleFoundationModels = "apple_foundation_models"
    case ollama = "ollama"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .off: return "Off (Tier 1 Deterministic Only)"
        case .auto: return "Auto (Apple Intelligence → Ollama)"
        case .appleFoundationModels: return "Apple Foundation Models (macOS 26+)"
        case .ollama: return "Local Ollama (127.0.0.1)"
        }
    }
}

/// System instructions shared across local Tier 2 compression models.
public enum Tier2PromptTemplates {
    public static let systemInstructions = """
    You are a strict subtractive prompt compressor for LLM inputs.
    Rewrite the user's prompt into denser, telegraphic standard English that preserves 100% of intent, facts, and technical constraints.

    Rules:
    - Subtractive only: NEVER expand, elaborate, add advice, or wrap in a longer template.
    - Keep standard English spelling and programming punctuation (`:`, `|`, `->`). NEVER drop vowels or invent abbreviations.
    - Preserve EVERY placeholder token like `⟦PZ0⟧`, `⟦PZ1⟧` verbatim and in place.
    - Preserve EVERY hard constraint word (`must`, `never`, `only`, `do not`, `cannot`, `always`, `exactly`, `without`, `except`).
    - Return ONLY the compressed prompt text with no quotes, preamble, or explanation.
    """

    public static func userPrompt(forMaskedText maskedText: String) -> String {
        """
        Compress this prompt by 30-60% tokens while keeping 100% of intent, all constraints, and every ⟦PZ#⟧ placeholder verbatim:

        \(maskedText)
        """
    }
}

/// Protocol implemented by local Tier 2 semantic rewriters (Apple Foundation Models, Ollama, MLX).
public protocol Tier2CompressionProvider: Sendable {
    var tier: CompressionTier { get }
    var displayName: String { get }
    func availability() async -> ProviderAvailability
    /// Rewrites `maskedText` (where protected zones are replaced by `⟦PZ0⟧` tokens) into denser standard English.
    func compressMasked(_ maskedText: String) async throws -> String
}

public enum CompressionProviderError: Error, Sendable, LocalizedError {
    case unavailable(String)
    case nonLocalEndpointRejected
    case invalidResponse
    case emptyOutput
    case truncatedOutput
    case timeout

    public var errorDescription: String? {
        switch self {
        case .unavailable(let reason): return "Local provider unavailable: \(reason)"
        case .nonLocalEndpointRejected: return "Rejected non-localhost endpoint (Prune enforces 100% local execution)."
        case .invalidResponse: return "Invalid response from local compression provider."
        case .emptyOutput: return "Local provider returned an empty rewrite."
        case .truncatedOutput: return "Local provider stopped at its token limit; the rewrite is incomplete."
        case .timeout: return "Local compression request timed out."
        }
    }
}
