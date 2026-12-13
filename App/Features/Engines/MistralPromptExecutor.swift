import Foundation
import PalierKit

struct MistralPricing: Sendable, Equatable {
    let inputPerMillionTokens: Decimal
    let outputPerMillionTokens: Decimal
    let currencyCode: String
}

struct MistralPromptExecutor: PromptExecuting {
    let descriptor: EngineDescriptor
    private let modelID: String
    private let apiKeyStore: any APIKeyStoring
    private let transport: any MistralEventTransport
    private let pricing: MistralPricing?
    private let baseURL: URL

    init(
        modelID: String,
        contextLength: Int? = nil,
        apiKeyStore: any APIKeyStoring = KeychainAPIKeyStore.shared,
        transport: any MistralEventTransport = URLSessionMistralEventTransport(),
        pricing: MistralPricing? = nil,
        baseURL: URL = URL(string: "https://api.mistral.ai")!
    ) {
        self.modelID = modelID
        self.apiKeyStore = apiKeyStore
        self.transport = transport
        self.pricing = pricing
        self.baseURL = baseURL
        descriptor = EngineDescriptor(
            reference: EngineReference(id: "mistral.api.\(modelID)"),
            name: modelID,
            kind: .thirdPartyCloud(provider: "Mistral"),
            state: .ready,
            contextWindow: TokenMeasurement(count: contextLength ?? 0, accuracy: contextLength == nil ? .estimated : .exact),
            dataDestination: .thirdPartyCloud(provider: "Mistral"),
            capabilities: EngineCapabilities(
                reasoning: true,
                images: false,
                structuredOutput: true,
                supported: [.streaming, .temperature, .topP, .seed, .outputTokenLimit, .reasoning, .structuredOutput, .exactTokenMetrics, .performanceMetrics]
            ),
            recommendedFormats: [.plainText, .markdown, .json]
        )
    }

    func execute(prompt: PromptVersion, settings: GenerationSettings) async throws -> PromptExecution {
        try await executeStreaming(prompt: prompt, settings: settings) { _ in }
    }

    func executeStreaming(
        prompt: PromptVersion,
        settings: GenerationSettings,
        onPartialResponse: @escaping @MainActor @Sendable (String) -> Void
    ) async throws -> PromptExecution {
        guard let apiKey = try apiKeyStore.read(), !apiKey.isEmpty else {
            throw MistralAPIError.authentication
        }
        var request = URLRequest(url: baseURL.appending(path: "v1/chat/completions"), timeoutInterval: 120)
        request.httpMethod = "POST"
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(RequestBody(
            model: modelID,
            messages: [.init(role: "user", content: prompt.content)],
            temperature: settings.temperature,
            topP: settings.topP,
            maxTokens: settings.maximumOutputTokens,
            randomSeed: settings.seed,
            stream: true,
            streamOptions: .init(includeUsage: true)
        ))

        let clock = ContinuousClock()
        let start = clock.now
        let eventResponse = try await transport.eventLines(for: request)
        try Self.validate(eventResponse.response)
        var responseText = ""
        var usage: Usage?
        var firstTokenTime: ContinuousClock.Instant?
        var sawDone = false

        for try await line in eventResponse.lines {
            try Task.checkCancellation()
            guard line.hasPrefix("data:") else { continue }
            let payload = line.dropFirst(5).trimmingCharacters(in: .whitespaces)
            if payload == "[DONE]" {
                sawDone = true
                break
            }
            guard let data = payload.data(using: .utf8) else { continue }
            let chunk = try JSONDecoder().decode(StreamChunk.self, from: data)
            if let chunkUsage = chunk.usage { usage = chunkUsage }
            let fragment = chunk.choices.first?.delta.content ?? ""
            if !fragment.isEmpty {
                if firstTokenTime == nil { firstTokenTime = clock.now }
                responseText += fragment
                await onPartialResponse(responseText)
            }
        }
        guard sawDone, let usage else { throw MistralAPIError.incompleteStream }
        let end = clock.now
        let rateLimits = Self.rateLimitHeaders(from: eventResponse.response)
        let cost = estimatedCost(usage: usage)
        return try PromptExecution(
            promptVersionID: prompt.id,
            engine: descriptor.reference,
            settings: settings,
            response: responseText,
            tokens: ExecutionTokenUsage(
                input: TokenMeasurement(count: usage.promptTokens, accuracy: .exact),
                output: TokenMeasurement(count: usage.completionTokens, accuracy: .exact)
            ),
            inputDetails: PromptInputDetails(
                userPrompt: prompt.content,
                userTokens: TokenMeasurement(count: usage.promptTokens, accuracy: .exact),
                internalRepresentationNote: "Comptage exact renvoyé par Mistral après la requête. Le fournisseur ne permet pas à Palier IA de borner exactement la sortie à partir de l’entrée avant l’envoi."
            ),
            timing: ExecutionTiming(
                timeToFirstToken: firstTokenTime.map { start.duration(to: $0) },
                generation: start.duration(to: end)
            ),
            cloudMetrics: CloudExecutionMetrics(
                provider: "Mistral",
                estimatedCost: cost,
                currencyCode: pricing?.currencyCode,
                rateLimitHeaders: rateLimits,
                retryAfter: eventResponse.response.value(forHTTPHeaderField: "Retry-After")
            )
        )
    }

    private func estimatedCost(usage: Usage) -> Decimal? {
        guard let pricing else { return nil }
        return Decimal(usage.promptTokens) * pricing.inputPerMillionTokens / 1_000_000
            + Decimal(usage.completionTokens) * pricing.outputPerMillionTokens / 1_000_000
    }

    private static func validate(_ response: HTTPURLResponse) throws {
        switch response.statusCode {
        case 200..<300: return
        case 401, 403: throw MistralAPIError.authentication
        case 429: throw MistralAPIError.rateLimited(retryAfter: response.value(forHTTPHeaderField: "Retry-After"))
        case 500...599: throw MistralAPIError.server(response.statusCode)
        default: throw MistralAPIError.request(response.statusCode)
        }
    }

    private static func rateLimitHeaders(from response: HTTPURLResponse) -> [String: String] {
        response.allHeaderFields.reduce(into: [:]) { result, pair in
            let name = String(describing: pair.key)
            if name.lowercased().hasPrefix("x-ratelimit-") {
                result[name] = String(describing: pair.value)
            }
        }
    }
}

private struct RequestBody: Encodable {
    struct Message: Encodable { let role: String; let content: String }
    struct StreamOptions: Encodable {
        let includeUsage: Bool
        enum CodingKeys: String, CodingKey { case includeUsage = "include_usage" }
    }
    let model: String
    let messages: [Message]
    let temperature: Double?
    let topP: Double?
    let maxTokens: Int?
    let randomSeed: Int?
    let stream: Bool
    let streamOptions: StreamOptions

    enum CodingKeys: String, CodingKey {
        case model, messages, temperature, stream
        case topP = "top_p"
        case maxTokens = "max_tokens"
        case randomSeed = "random_seed"
        case streamOptions = "stream_options"
    }
}

private struct StreamChunk: Decodable {
    struct Choice: Decodable {
        struct Delta: Decodable { let content: String? }
        let delta: Delta
    }
    let choices: [Choice]
    let usage: Usage?
}

private struct Usage: Decodable {
    let promptTokens: Int
    let completionTokens: Int
    enum CodingKeys: String, CodingKey {
        case promptTokens = "prompt_tokens"
        case completionTokens = "completion_tokens"
    }
}
