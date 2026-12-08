import Foundation
import Testing
@testable import PruneCore

@Suite("TokenEstimator & WordDiffBuilder")
struct TokenEstimatorAndDiffTests {

    @Test("Penalizes vowel-dropped shorthand relative to standard English words")
    func penalizesVowelDroppedShorthand() {
        let normal = TokenEstimator.estimateTokens("build expense tracker")
        let vowelDropped = TokenEstimator.estimateTokens("bldg expns trckr")
        #expect(vowelDropped > normal)
    }

    @Test("Computes subtractive savings accurately")
    func computesTokenSavings() {
        let original = "I was wondering if you could build an app that tracks expenses"
        let compressed = "Build expense tracker app"
        let savings = TokenEstimator.savings(original: original, compressed: compressed)

        #expect(savings.isSubtractive)
        #expect(savings.savedTokens > 0)
        #expect(savings.reductionPercent >= 50)
        #expect(savings.formattedBadge.hasPrefix("-"))
        #expect(savings.formattedBadge.hasSuffix("% tokens"))
    }

    @Test("WordDiffBuilder reconstructs original and compressed prompts cleanly")
    func wordDiffReconstructsStrings() {
        let original = "I was wondering if you could build an app that tracks expenses"
        let compressed = "Build app that tracks expenses"
        let segments = WordDiffBuilder.diff(original: original, compressed: compressed)

        let removed = segments.filter { $0.kind == .removed }.map(\.text).joined()
        let keptOrAdded = segments.filter { $0.kind != .removed }.map(\.text).joined()

        #expect(!removed.isEmpty)
        #expect(keptOrAdded == compressed)
    }
}
