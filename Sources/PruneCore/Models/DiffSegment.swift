import Foundation

public enum DiffKind: String, Sendable, Equatable, Hashable, Codable {
    case unchanged
    case removed
    case added
}

/// A contiguous run of text in a word-level diff between original and compressed prompts.
public struct DiffSegment: Sendable, Equatable, Hashable, Identifiable, Codable {
    public let id: Int
    public let kind: DiffKind
    public let text: String

    public init(id: Int, kind: DiffKind, text: String) {
        self.id = id
        self.kind = kind
        self.text = text
    }
}
