#if os(macOS)
import PruneCore
import SwiftUI

/// Compact floating pill shown near the caret with a concise compressed rewrite,
/// inline diff preview, token savings badge, and `Tab` / `Esc` hints.
public struct SuggestionPillView: View {
    public let suggestion: CompressionSuggestion
    public let onAccept: () -> Void
    public let onDismiss: () -> Void

    @State private var showDiff = true

    public init(
        suggestion: CompressionSuggestion,
        onAccept: @escaping () -> Void,
        onDismiss: @escaping () -> Void
    ) {
        self.suggestion = suggestion
        self.onAccept = onAccept
        self.onDismiss = onDismiss
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            // Header row: Brand + Token savings badge + Actions
            HStack(spacing: 8) {
                HStack(spacing: 5) {
                    Image(systemName: "scissors")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Color.emeraldAccent)
                    Text("Prune")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.secondary)
                }

                Text(suggestion.savings.formattedBadge)
                    .font(.system(size: 11, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(
                        Capsule().fill(Color.emeraldAccent)
                    )

                Text(suggestion.savings.formattedCompactDelta)
                    .font(.system(size: 10, weight: .medium, design: .monospaced))
                    .foregroundStyle(.secondary)

                Spacer(minLength: 4)

                Button {
                    showDiff.toggle()
                } label: {
                    Image(systemName: showDiff ? "text.alignleft" : "doc.text.magnifyingglass")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help(showDiff ? "Show clean rewrite only" : "Show inline word diff")

                Button(action: onDismiss) {
                    Image(systemName: "xmark")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help("Dismiss (Esc)")
            }

            // Primary compressed prompt or inline diff (click anywhere on body to accept)
            Button(action: onAccept) {
                VStack(alignment: .leading, spacing: 5) {
                    Text(suggestion.compressedText)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(.primary)
                        .lineLimit(3)
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading)

                    if showDiff {
                        Text(attributedDiff)
                            .font(.system(size: 11))
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .padding(.horizontal, 9)
                .padding(.vertical, 7)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(Color.primary.opacity(0.05))
                )
            }
            .buttonStyle(.plain)
            .help("Click or press Tab to replace in place")

            // Footer row: Keycap hints + matched category tags
            HStack(spacing: 8) {
                HStack(spacing: 4) {
                    keyCap("Tab")
                    Text("Accept")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.secondary)
                }

                HStack(spacing: 4) {
                    keyCap("Esc")
                    Text("Dismiss")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.secondary)
                }

                Spacer(minLength: 4)

                if let firstCategory = suggestion.matchedCategories.first {
                    Text(firstCategory.displayName)
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1.5)
                        .background(
                            Capsule().fill(Color.primary.opacity(0.07))
                        )
                }

                Text(formattedLatency)
                    .font(.system(size: 9.5, design: .monospaced))
                    .foregroundStyle(.tertiary)
            }
        }
        .padding(11)
        .frame(minWidth: 320, maxWidth: 480, alignment: .leading)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.14), lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.22), radius: 14, x: 0, y: 6)
    }

    private var attributedDiff: AttributedString {
        var combined = AttributedString()
        for segment in suggestion.diff {
            var part = AttributedString(segment.text)
            switch segment.kind {
            case .unchanged:
                part.foregroundColor = .secondary
            case .removed:
                part.foregroundColor = Color.red.opacity(0.75)
                part.strikethroughStyle = .single
            case .added:
                part.foregroundColor = Color.emeraldAccent
                part.inlinePresentationIntent = .stronglyEmphasized
            }
            combined.append(part)
        }
        return combined
    }

    private func keyCap(_ label: String) -> some View {
        Text(label)
            .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
            .foregroundStyle(.primary.opacity(0.85))
            .padding(.horizontal, 5)
            .padding(.vertical, 1.5)
            .background(
                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .fill(Color.primary.opacity(0.1))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.16), lineWidth: 0.5)
            )
    }

    private var formattedLatency: String {
        if suggestion.tier == .tier1Deterministic {
            return String(format: "%.1fms", suggestion.latencyMs)
        }
        return suggestion.tier.displayLabel
    }
}

private extension Color {
    static let emeraldAccent = Color(red: 0.10, green: 0.68, blue: 0.45)
}
#endif
