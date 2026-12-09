import Foundation
import Testing
@testable import PruneCore
@testable import PruneEngine

private struct MockTier2Provider: Tier2CompressionProvider {
    let tier: CompressionTier = .tier2AppleFoundationModels
    let displayName: String = "Mock Tier 2"
    let output: String

    func availability() async -> ProviderAvailability { .available }
    func compressMasked(_ maskedText: String) async throws -> String { output }
}

@Suite("AppPolicy, Security & CompressionCoordinator")
struct AppPolicyAndEngineTests {

    @Test("Permanently denies password managers even when allow-all mode is enabled")
    func passwordManagersAlwaysDenied() {
        let blockedIDs = [
            "com.1password.1password",
            "com.bitwarden.desktop",
            "com.apple.Passwords",
            "org.keepassxc.keepassxc",
            "com.apple.keychainaccess",
            "com.custom.1password.helper",
        ]
        for id in blockedIDs {
            #expect(
                AppPolicy.evaluate(bundleID: id, allowlistedBundleIDs: [id]) == .deniedPasswordManager,
                "Expected \(id) to be permanently blocked"
            )
        }
    }

    @Test("Allows built-in AI apps, mixed apps and browsers; an added app is allowed; apps for people are not built in")
    func allowsOnlyAISessionApps() {
        for id in [
            "com.anthropic.claudefordesktop",
            "com.todesktop.230313mzl4w4u92",
            "com.microsoft.VSCode",
            "com.apple.Safari",
        ] {
            #expect(AppPolicy.evaluate(bundleID: id) == .allowed)
        }
        for id in ["com.tinyspeck.slackmacgap", "notion.id", "com.apple.TextEdit", "com.unknown.randomapp"] {
            #expect(AppPolicy.evaluate(bundleID: id) == .notAllowlisted)
        }
        #expect(AppPolicy.evaluate(bundleID: "com.new.aichat", allowlistedBundleIDs: ["com.new.aichat"]) == .allowed)
        #expect(AppPolicy.evaluate(bundleID: AppPolicy.selfBundleID) == .deniedSelf)
    }

    @Test("A terminal is never an AI app, also when the user adds it")
    func terminalsAreRefused() {
        for id in ["com.mitchellh.ghostty", "com.apple.Terminal", "com.superlogical.rex"] {
            #expect(AppPolicy.evaluate(bundleID: id) == .deniedTerminal)
            #expect(AppPolicy.evaluate(bundleID: id, allowlistedBundleIDs: [id]) == .deniedTerminal)
        }
    }

    @Test("Manual mode only in mixed apps; AI apps, browsers and added apps get the live pill")
    func manualTriggerOnlyCategories() {
        #expect(!AppPolicy.isManualTriggerOnly(bundleID: "com.anthropic.claudefordesktop"))
        #expect(!AppPolicy.isManualTriggerOnly(bundleID: "com.apple.Safari"))
        #expect(!AppPolicy.isManualTriggerOnly(bundleID: "com.new.aichat"))
        #expect(AppPolicy.isManualTriggerOnly(bundleID: "com.microsoft.VSCode"))
        #expect(AppPolicy.isManualTriggerOnly(bundleID: "com.raycast.macos"))
    }

    @Test("A browser page counts only when its host is an AI site or a subdomain of one")
    func aiSiteMatching() {
        #expect(AppPolicy.isAISite(host: "claude.ai"))
        #expect(AppPolicy.isAISite(host: "www.ChatGPT.com"))
        #expect(!AppPolicy.isAISite(host: "mail.google.com"))
        #expect(!AppPolicy.isAISite(host: "notclaude.ai"))
        #expect(!AppPolicy.isAISite(host: "claude.ai.evil.com"))
        #expect(!AppPolicy.isAISite(host: nil))
        #expect(AppPolicy.isAISite(host: "chat.example.com", sites: ["example.com"]))

        #expect(AppPolicy.normalizedSiteHost(" https://Chat.Example.com/new?x=1 ") == "chat.example.com")
        #expect(AppPolicy.normalizedSiteHost("example.com:8080") == "example.com")
        #expect(AppPolicy.normalizedSiteHost("com") == nil)
        #expect(AppPolicy.normalizedSiteHost("not a site") == nil)
    }

    @Test("Ollama reply that stopped at the token cap is rejected")
    func ollamaRejectsTruncatedReply() throws {
        let complete = Data(#"{"response":" \"Refactor parser.\" ","done":true,"done_reason":"stop","eval_count":5}"#.utf8)
        #expect(try OllamaProvider.parseGenerateResponse(complete, numPredict: 256) == "Refactor parser.")

        let byReason = Data(#"{"response":"Refactor par","done":true,"done_reason":"length","eval_count":3}"#.utf8)
        #expect(throws: CompressionProviderError.self) {
            try OllamaProvider.parseGenerateResponse(byReason, numPredict: 256)
        }
        let byCount = Data(#"{"response":"Refactor par","done":true,"eval_count":256}"#.utf8)
        #expect(throws: CompressionProviderError.self) {
            try OllamaProvider.parseGenerateResponse(byCount, numPredict: 256)
        }
    }

    @Test("SensitiveTextGuard detects API keys, JWTs, PEM blocks, and password assignments")
    func detectsSensitiveData() {
        #expect(SensitiveTextGuard.containsSensitiveData("key is sk-ant-api03-abcdefghijklmnopqrstuv"))
        #expect(SensitiveTextGuard.containsSensitiveData("token: ghp_1234567890abcdefghij123456"))
        #expect(SensitiveTextGuard.containsSensitiveData("password = SuperSecret123"))
        #expect(SensitiveTextGuard.containsSensitiveData("-----BEGIN RSA PRIVATE KEY-----"))
        #expect(!SensitiveTextGuard.containsSensitiveData("Explain how Swift actors prevent data races."))
    }

    @Test("OllamaConfiguration enforces loopback-only URLs ($0 cloud policy)")
    func ollamaRejectsNonLoopbackHosts() {
        let local = OllamaConfiguration(host: "127.0.0.1", port: 11434)
        #expect(local.isLoopbackHost)
        #expect(local.baseURL != nil)

        let remote = OllamaConfiguration(host: "api.example.com", port: 443)
        #expect(!remote.isLoopbackHost)
        #expect(remote.baseURL == nil)
    }

    @Test("CompressionCoordinator accepts valid subtractive Tier 2 rewrite preserving placeholders and constraints")
    func coordinatorAcceptsValidTier2Rewrite() async {
        let input = "I was wondering if you could help me refactor `AppController.swift` so that it must NEVER block the main thread while typing."
        let mock = MockTier2Provider(output: "Refactor ⟦PZ0⟧: must NEVER block main thread.")
        let coordinator = CompressionCoordinator(foundationModels: mock)

        let result = await coordinator.analyzeTier2(
            text: input,
            targetUTF16Span: UTF16Span(location: 0, length: input.utf16.count),
            preference: .appleFoundationModels
        )

        #expect(result != nil)
        #expect(result?.compressedText == "Refactor `AppController.swift`: must NEVER block main thread.")
        #expect(result?.tier == .tier2AppleFoundationModels)
        #expect(result?.savings.isSubtractive == true)
    }

    @Test("CompressionCoordinator rejects Tier 2 rewrites that drop protected zones, drop constraints, or expand text")
    func coordinatorRejectsUnsafeTier2Rewrites() async {
        let input = "I was wondering if you could help me refactor `AppController.swift` so that it must NEVER block the main thread."
        let span = UTF16Span(location: 0, length: input.utf16.count)

        // 1. Dropped placeholder ⟦PZ0⟧
        let droppedZone = CompressionCoordinator(
            foundationModels: MockTier2Provider(output: "Refactor controller: must NEVER block main thread.")
        )
        #expect(await droppedZone.analyzeTier2(text: input, targetUTF16Span: span, preference: .appleFoundationModels) == nil)

        // 2. Dropped hard constraint "NEVER"
        let droppedConstraint = CompressionCoordinator(
            foundationModels: MockTier2Provider(output: "Refactor ⟦PZ0⟧: must keep main thread fast.")
        )
        #expect(await droppedConstraint.analyzeTier2(text: input, targetUTF16Span: span, preference: .appleFoundationModels) == nil)

        // 3. Expanded prompt (violates subtractive-only principle)
        let expanded = CompressionCoordinator(
            foundationModels: MockTier2Provider(
                output: "As a senior Swift engineer, please carefully analyze and refactor ⟦PZ0⟧ step by step so that it must NEVER block the main thread under any circumstances whatsoever."
            )
        )
        #expect(await expanded.analyzeTier2(text: input, targetUTF16Span: span, preference: .appleFoundationModels) == nil)
    }
}
