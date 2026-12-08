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
                AppPolicy.evaluate(bundleID: id, allowAllNonDeniedApps: true) == .deniedPasswordManager,
                "Expected \(id) to be permanently blocked"
            )
        }
    }

    @Test("Allows default AI apps, IDEs, browsers, and terminals")
    func allowsDefaultTargetApps() {
        for id in [
            "com.anthropic.claudefordesktop",
            "com.todesktop.230313mzl4w4u92",
            "com.microsoft.VSCode",
            "com.apple.Safari",
            "com.mitchellh.ghostty",
        ] {
            #expect(AppPolicy.evaluate(bundleID: id) == .allowed)
        }
        #expect(AppPolicy.evaluate(bundleID: AppPolicy.selfBundleID) == .deniedSelf)
        #expect(AppPolicy.evaluate(bundleID: "com.unknown.randomapp") == .notAllowlisted)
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
