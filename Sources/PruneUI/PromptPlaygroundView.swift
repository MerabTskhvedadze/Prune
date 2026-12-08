#if os(macOS)
import PruneCore
import PruneEngine
import SwiftUI

/// Built-in local sandbox window to test Prune's Tier 1 deterministic linter, Protected-Zone parser,
/// inline diff preview, and optional Tier 2 local semantic rewrite immediately.
public struct PromptPlaygroundView<Model: PruneAppViewModel>: View {
    @Bindable private var model: Model
    @State private var inputText = "I was wondering if you could please help me build an application that tracks expenses, thanks in advance!"
    @State private var tier2Suggestion: CompressionSuggestion?
    @State private var isRunningTier2 = false

    private static var presets: [(label: String, prompt: String)] {
        PlaygroundPresets.all
    }

    public init(model: Model) {
        self.model = model
    }

    public var body: some View {
        let liveSuggestion = model.coordinator.analyzeTier1(bufferText: inputText)
        let activeSuggestion = tier2Suggestion ?? liveSuggestion
        let masked = ProtectedZoneParser.mask(inputText)

        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Prune Prompt Playground")
                        .font(.headline)
                    Text("Test live Tier 1 compression (<5ms) and protected-zone preservation locally.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                HStack(spacing: 6) {
                    ForEach(Self.presets, id: \.label) { preset in
                        Button(preset.label) {
                            tier2Suggestion = nil
                            inputText = preset.prompt
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                }
            }

            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text("INPUT PROMPT")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.tertiary)
                    Spacer()
                    Text("\(TokenEstimator.estimateTokens(inputText)) est. tokens")
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(.secondary)
                }

                TextEditor(text: $inputText)
                    .font(.system(size: 13))
                    .frame(minHeight: 96, maxHeight: 140)
                    .padding(6)
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(Color(nsColor: .textBackgroundColor))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(Color.primary.opacity(0.12), lineWidth: 1)
                    )
                    .onChange(of: inputText) { _, _ in
                        tier2Suggestion = nil
                    }
            }

            // Live Suggestion Preview using the exact same floating pill component
            if let suggestion = activeSuggestion {
                VStack(alignment: .leading, spacing: 6) {
                    Text("LIVE FLOATING PILL PREVIEW")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.tertiary)

                    SuggestionPillView(
                        suggestion: suggestion,
                        onAccept: {
                            inputText = suggestion.compressedText
                            tier2Suggestion = nil
                        },
                        onDismiss: {
                            tier2Suggestion = nil
                        }
                    )
                }
            } else {
                HStack(spacing: 8) {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                    Text("Prompt is already concise (or below your \(model.minReductionPercent)% savings threshold).")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(Color.primary.opacity(0.04))
                )
            }

            // Protected Zones & Hard Constraints Inspector
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("PROTECTED ZONES (\(masked.zones.count))")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.tertiary)
                    if masked.zones.isEmpty {
                        Text("None detected")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(Array(masked.zones.enumerated()), id: \.offset) { _, zone in
                            Text("[\(zone.kind.rawValue)] \(zone.text)")
                                .font(.system(size: 11, design: .monospaced))
                                .lineLimit(1)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                VStack(alignment: .leading, spacing: 4) {
                    Text("HARD CONSTRAINTS (\(masked.hardConstraints.count))")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.tertiary)
                    if masked.hardConstraints.isEmpty {
                        Text("None detected")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        Text(masked.hardConstraints.map(\.rawValue).sorted().joined(separator: ", "))
                            .font(.system(size: 11, design: .monospaced))
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(10)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Color.primary.opacity(0.04))
            )

            // Optional Tier 2 semantic test trigger
            if model.tier2Preference != .off {
                HStack {
                    Button {
                        runTier2Test()
                    } label: {
                        if isRunningTier2 {
                            ProgressView().controlSize(.small)
                        } else {
                            Label("Run Tier 2 Semantic Pass", systemImage: "sparkles")
                        }
                    }
                    .disabled(isRunningTier2)

                    Spacer()
                }
            }
        }
        .padding(16)
        .frame(minWidth: 540, minHeight: 440)
    }

    private func runTier2Test() {
        isRunningTier2 = true
        let text = inputText
        let preference = model.tier2Preference
        let coordinator = model.coordinator
        Task {
            let span = UTF16Span(location: 0, length: text.utf16.count)
            let result = await coordinator.analyzeTier2(
                text: text,
                targetUTF16Span: span,
                preference: preference
            )
            await MainActor.run {
                self.tier2Suggestion = result
                self.isRunningTier2 = false
            }
        }
    }
}

private enum PlaygroundPresets {
    static let all: [(label: String, prompt: String)] = [
        (
            "Polite App Request",
            "I was wondering if you could please help me build an application that tracks expenses, thanks in advance!"
        ),
        (
            "Verbose Framing",
            "Hi Claude, I want to build an application that has user auth and dark mode. Could you basically give me a list of steps in order to ship it as fast as possible?"
        ),
        (
            "Code + Constraints",
            "Hey there, could you please fix the race condition in `Sources/Prune/AppController.swift`? Please note that it must NEVER modify \"exact_key\" or exceed 5ms latency, thanks so much!"
        ),
    ]
}
#endif
