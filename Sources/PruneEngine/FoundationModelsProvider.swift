import Foundation
import PruneCore

#if canImport(FoundationModels)
import FoundationModels
#endif

/// Tier 2 local semantic compressor backed by Apple's on-device Foundation Models (`SystemLanguageModel`)
/// introduced in macOS 26 (Tahoe) on Apple Silicon.
///
/// Compiles cleanly on both Xcode 16 and Xcode 26+ via `#if canImport(FoundationModels)` + `@available(macOS 26.0, *)`.
public struct FoundationModelsProvider: Tier2CompressionProvider {
    public let tier: CompressionTier = .tier2AppleFoundationModels
    public let displayName: String = "Apple Foundation Models"

    public init() {}

    public func availability() async -> ProviderAvailability {
        #if canImport(FoundationModels)
        if #available(macOS 26.0, *) {
            switch SystemLanguageModel.default.availability {
            case .available:
                return .available
            case .unavailable(.deviceNotEligible):
                return .unavailable(reason: "Apple Silicon Mac required for Apple Intelligence")
            case .unavailable(.appleIntelligenceNotEnabled):
                return .unavailable(reason: "Enable Apple Intelligence in System Settings")
            case .unavailable(.modelNotReady):
                return .unavailable(reason: "Apple on-device model is still downloading")
            case .unavailable:
                return .unavailable(reason: "Apple Foundation Model currently unavailable")
            @unknown default:
                return .unavailable(reason: "Unknown Apple Foundation Model state")
            }
        } else {
            return .unavailable(reason: "Requires macOS 26 (Tahoe) or newer")
        }
        #else
        return .unavailable(reason: "Built without macOS 26 FoundationModels SDK (build with Xcode 26+)")
        #endif
    }

    public func compressMasked(_ maskedText: String) async throws -> String {
        #if canImport(FoundationModels)
        if #available(macOS 26.0, *) {
            let status = await availability()
            guard status.isAvailable else {
                throw CompressionProviderError.unavailable(status.statusDescription)
            }
            return try await runOnDeviceGuidedGeneration(maskedText: maskedText)
        } else {
            throw CompressionProviderError.unavailable("Requires macOS 26 (Tahoe) or newer")
        }
        #else
        throw CompressionProviderError.unavailable("FoundationModels SDK not present in this build")
        #endif
    }
}

#if canImport(FoundationModels)
@available(macOS 26.0, *)
@Generable
private struct GuidedPromptCompression {
    @Guide(description: "Compressed prompt in dense telegraphic standard English. Strictly shorter than input. Keeps every ⟦PZ#⟧ placeholder and every constraint word verbatim.")
    var compressedPrompt: String
}

@available(macOS 26.0, *)
private func runOnDeviceGuidedGeneration(maskedText: String) async throws -> String {
    let model = SystemLanguageModel(guardrails: .permissiveContentTransformations)
    let session = LanguageModelSession(
        model: model,
        instructions: Tier2PromptTemplates.systemInstructions
    )
    let options = GenerationOptions(temperature: 0.1)
    let response = try await session.respond(
        to: Tier2PromptTemplates.userPrompt(forMaskedText: maskedText),
        generating: GuidedPromptCompression.self,
        options: options
    )
    let trimmed = response.content.compressedPrompt.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else {
        throw CompressionProviderError.emptyOutput
    }
    return trimmed
}
#endif
