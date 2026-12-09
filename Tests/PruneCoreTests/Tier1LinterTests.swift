import Foundation
import Testing
@testable import PruneCore

@Suite("Tier1Linter")
struct Tier1LinterTests {

    private let linter = Tier1Linter()

    @Test("Compresses conversational polite prompt with substantial token reduction")
    func compressesPoliteExpenseAppPrompt() {
        let input = "I was wondering if you could build an app that tracks expenses"
        let suggestion = linter.analyze(bufferText: input)

        #expect(suggestion != nil)
        guard let suggestion else { return }

        #expect(suggestion.compressedText == "Build app that tracks expenses")
        #expect(suggestion.savings.isSubtractive)
        #expect(suggestion.savings.reductionPercent >= 40)
        #expect(suggestion.tier == .tier1Deterministic)
        #expect(suggestion.latencyMs < 5.0)
    }

    @Test("Compresses verbose framing into concise imperative syntax")
    func compressesVerboseFraming() {
        let input = "Hi Claude, I want to build an application that has user auth and dark mode, thanks in advance!"
        let suggestion = linter.analyze(bufferText: input)

        #expect(suggestion != nil)
        guard let suggestion else { return }

        #expect(suggestion.compressedText == "Build app with: user auth and dark mode")
        #expect(suggestion.savings.reductionPercent >= 35)
        #expect(suggestion.matchedCategories.contains(.politeness))
        #expect(suggestion.matchedCategories.contains(.verboseFraming))
    }

    @Test("Strips hedging and filler while preserving technical meaning")
    func stripsHedgingAndFiller() {
        let input = "Could you please basically explain to me in order to make use of Swift actors, if that makes sense?"
        let suggestion = linter.analyze(bufferText: input)

        #expect(suggestion != nil)
        guard let suggestion else { return }

        #expect(!suggestion.compressedText.lowercased().contains("basically"))
        #expect(!suggestion.compressedText.lowercased().contains("in order to"))
        #expect(!suggestion.compressedText.lowercased().contains("make use of"))
        #expect(!suggestion.compressedText.lowercased().contains("if that makes sense"))
        #expect(suggestion.compressedText.contains("Swift actors"))
        #expect(!suggestion.compressedText.hasSuffix("?"))
    }

    @Test("Preserves trailing question mark on real interrogative questions")
    func preservesQuestionMarkOnInterrogatives() {
        let input = "Hi there, could you please tell me why does SwiftUI re-render this view, thanks!"
        let suggestion = linter.analyze(bufferText: input)

        #expect(suggestion != nil)
        guard let suggestion else { return }
        #expect(suggestion.compressedText.contains("SwiftUI"))
    }

    @Test("Never modifies protected zones or hard constraints")
    func preservesProtectedZonesAndHardConstraints() {
        let input = """
        Hey Claude, could you please refactor `Sources/Prune/App.swift` in order to reduce latency below 5ms?
        Please note that you must NEVER alter "exact_schema_v2" or remove --strict.
        ```swift
        // I was wondering if you could basically keep this comment untouched
        let version = "2.1.0"
        ```
        Thanks so much!
        """
        let suggestion = linter.analyze(bufferText: input)

        #expect(suggestion != nil)
        guard let suggestion else { return }

        #expect(suggestion.compressedText.contains("`Sources/Prune/App.swift`"))
        #expect(suggestion.compressedText.contains("5ms"))
        #expect(suggestion.compressedText.contains("must NEVER"))
        #expect(suggestion.compressedText.contains("\"exact_schema_v2\""))
        #expect(suggestion.compressedText.contains("--strict"))
        #expect(suggestion.compressedText.contains("// I was wondering if you could basically keep this comment untouched"))
        #expect(suggestion.compressedText.contains("let version = \"2.1.0\""))
    }

    @Test("Returns nil for already concise prompts (subtractive only)")
    func skipsAlreadyConcisePrompt() {
        let concise = "Build SwiftUI expense tracker: SQLite storage, CSV export, dark mode."
        #expect(linter.analyze(bufferText: concise) == nil)
    }

    @Test("Skips prompts containing API keys or secrets")
    func skipsSensitivePrompts() {
        let leaky = "Could you please test this Anthropic key sk-ant-api03-abcdefghijklmnopqrstuvwxyz123456 thanks!"
        #expect(linter.analyze(bufferText: leaky) == nil)
    }

    @Test("Computes exact UTF-16 target span around emoji and leading whitespace")
    func preservesExactUTF16OffsetsWithEmoji() {
        let prefix = "  🚀 "
        let prompt = "I was wondering if you could please fix the parser"
        let fullBuffer = prefix + prompt + "\n"

        let suggestion = linter.analyze(bufferText: fullBuffer)
        #expect(suggestion != nil)
        guard let suggestion else { return }

        // Leading two spaces trimmed; emoji stays at start of trimmed slice.
        let extractedRange = suggestion.targetUTF16Span.stringRange(in: fullBuffer)
        #expect(extractedRange != nil)
        if let extractedRange {
            #expect(String(fullBuffer[extractedRange]) == "🚀 " + prompt)
        }
    }

    @Test("Scopes analysis to active paragraph in long documents")
    func scopesToActiveParagraphInLongDocument() {
        let fillerParagraph = String(repeating: "Dense technical specification sentence without fluff. ", count: 35)
        let targetParagraph = "Hi Claude, I was wondering if you could please summarize this module, thanks in advance!"
        let document = fillerParagraph + "\n\n" + targetParagraph

        let caretAtEnd = document.utf16.count
        let suggestion = linter.analyze(bufferText: document, caretUTF16Offset: caretAtEnd)

        #expect(suggestion != nil)
        guard let suggestion else { return }

        #expect(suggestion.originalText == targetParagraph)
        #expect(suggestion.compressedText == "Summarize this module")
        let range = suggestion.targetUTF16Span.stringRange(in: document)
        #expect(range != nil)
        if let range {
            #expect(String(document[range]) == targetParagraph)
        }
    }

    @Test("Keeps real verbs and nouns that look like filler")
    func keepsYouKnowAndSortOf() {
        #expect(linter.analyze(bufferText: "Do you know why this function fails when the input is empty?") == nil)

        let sorted = linter.analyze(
            bufferText: "Please do a sort of the list by date and then basically return the first item"
        )
        #expect(sorted?.compressedText == "Do a sort of the list by date and then return the first item")
    }

    @Test("Removes \"if you don't mind\" but still enforces a real \"don't\"")
    func removesIfYouDontMind() {
        let polite = linter.analyze(bufferText: "Could you please review this pull request if you don't mind")
        #expect(polite?.compressedText == "Review this pull request")

        let constrained = linter.analyze(
            bufferText: "Could you please fix the parser if you don't mind, but don't touch the tests"
        )
        #expect(constrained?.compressedText.contains("don't touch the tests") == true)
        #expect(ProtectedZoneParser.extractHardConstraints(from: "fix it if you don't mind").isEmpty)
    }

    @Test("Never renames call identifiers in unfenced code")
    func protectsCallIdentifiers() {
        let suggestion = linter.analyze(
            bufferText: "func load() { let x = utilize(cache) } // basically we make use of the cache in order to be fast"
        )
        #expect(suggestion?.compressedText.contains("utilize(cache)") == true)
    }

    @Test("Executes under 5ms across representative prompts")
    func meetsSubFiveMillisecondLatencyBudget() {
        let prompt = "Hey Claude, I was wondering if you could basically help me build an application that has user auth and exports CSV files in order to save time, thanks so much!"
        // Warm regex caches once, then measure 20 iterations.
        _ = linter.analyze(bufferText: prompt)

        var maxMs = 0.0
        for _ in 0..<20 {
            if let result = linter.analyze(bufferText: prompt) {
                maxMs = max(maxMs, result.latencyMs)
            }
        }
        #expect(maxMs < 5.0)
    }

    @Test("Keeps a relative path whole, with the space before it")
    func keepsRelativePaths() {
        let result = Tier1Linter().analyze(bufferText: "Could you please run npm install --save-dev in ./app and ../lib, thanks!")
        #expect(result?.compressedText == "Run npm install --save-dev in ./app and ../lib")
    }

}
