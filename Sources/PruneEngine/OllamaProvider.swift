import Foundation
import PruneCore

#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Configuration for the local-only Ollama Tier 2 fallback engine.
public struct OllamaConfiguration: Sendable, Equatable, Codable {
    public var host: String
    public var port: Int
    public var model: String
    public var timeoutSeconds: Double

    public init(
        host: String = "127.0.0.1",
        port: Int = 11434,
        model: String = "qwen2.5:3b",
        timeoutSeconds: Double = 4.0
    ) {
        self.host = host
        self.port = port
        self.model = model
        self.timeoutSeconds = timeoutSeconds
    }

    public var isLoopbackHost: Bool {
        let lower = host.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return lower == "127.0.0.1" || lower == "localhost" || lower == "::1"
    }

    public var baseURL: URL? {
        guard isLoopbackHost else { return nil }
        return URL(string: "http://\(host):\(port)")
    }
}

/// Local Ollama HTTP provider (`127.0.0.1:11434`) used as Tier 2 fallback when Apple Foundation Models
/// are unavailable or when the user selects a custom local model. Strictly enforces loopback-only URLs.
public struct OllamaProvider: Tier2CompressionProvider {
    public let tier: CompressionTier = .tier2Ollama
    public let displayName: String = "Local Ollama"
    public let configuration: OllamaConfiguration

    public init(configuration: OllamaConfiguration = OllamaConfiguration()) {
        self.configuration = configuration
    }

    public func availability() async -> ProviderAvailability {
        guard configuration.isLoopbackHost, let baseURL = configuration.baseURL else {
            return .unavailable(reason: "Non-localhost Ollama host rejected")
        }
        let tagsURL = baseURL.appendingPathComponent("api/tags")
        var request = URLRequest(url: tagsURL)
        request.httpMethod = "GET"
        request.timeoutInterval = 1.0

        do {
            let (_, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
                return .unavailable(reason: "Ollama server did not respond on \(configuration.host):\(configuration.port)")
            }
            return .available
        } catch {
            return .unavailable(reason: "Ollama not running locally on port \(configuration.port)")
        }
    }

    public func compressMasked(_ maskedText: String) async throws -> String {
        guard configuration.isLoopbackHost, let baseURL = configuration.baseURL else {
            throw CompressionProviderError.nonLocalEndpointRejected
        }

        let generateURL = baseURL.appendingPathComponent("api/generate")
        var request = URLRequest(url: generateURL)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.timeoutInterval = configuration.timeoutSeconds

        // A rewrite is shorter than its input, so twice the input estimate leaves room for tokenizer differences.
        let numPredict = max(256, TokenEstimator.estimateTokens(maskedText) * 2)
        let payload = OllamaGenerateRequest(
            model: configuration.model,
            system: Tier2PromptTemplates.systemInstructions,
            prompt: Tier2PromptTemplates.userPrompt(forMaskedText: maskedText),
            stream: false,
            options: OllamaOptions(temperature: 0.1, numPredict: numPredict)
        )
        request.httpBody = try JSONEncoder().encode(payload)

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw CompressionProviderError.invalidResponse
        }

        return try Self.parseGenerateResponse(data, numPredict: numPredict)
    }

    /// Decodes a non-streaming `/api/generate` reply. Throws when the model stopped at the token cap:
    /// a cut-off rewrite is shorter than the input, so it would pass every subtractive check.
    static func parseGenerateResponse(_ data: Data, numPredict: Int) throws -> String {
        let decoded = try JSONDecoder().decode(OllamaGenerateResponse.self, from: data)
        if decoded.doneReason == "length" || (decoded.evalCount ?? 0) >= numPredict {
            throw CompressionProviderError.truncatedOutput
        }
        let cleaned = sanitizeModelOutput(decoded.response)
        guard !cleaned.isEmpty else {
            throw CompressionProviderError.emptyOutput
        }
        return cleaned
    }

    private static func sanitizeModelOutput(_ raw: String) -> String {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        // Strip accidental surrounding quotes if a small local model wrapped its response.
        if text.count >= 2,
           (text.hasPrefix("\"") && text.hasSuffix("\"")) || (text.hasPrefix("'") && text.hasSuffix("'"))
        {
            text.removeFirst()
            text.removeLast()
            text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return text
    }
}

private struct OllamaGenerateRequest: Encodable {
    let model: String
    let system: String
    let prompt: String
    let stream: Bool
    let options: OllamaOptions
}

private struct OllamaOptions: Encodable {
    let temperature: Double
    let numPredict: Int

    enum CodingKeys: String, CodingKey {
        case temperature
        case numPredict = "num_predict"
    }
}

private struct OllamaGenerateResponse: Decodable {
    let response: String
    let doneReason: String?
    let evalCount: Int?

    enum CodingKeys: String, CodingKey {
        case response
        case doneReason = "done_reason"
        case evalCount = "eval_count"
    }
}
