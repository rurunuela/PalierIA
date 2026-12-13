import PalierKit
import Foundation
import Testing
import SwiftUI
@testable import PalierIA

@MainActor
@Test func projectionModePersistsAndNeverShrinksAccessibilityText() throws {
    let defaults = try #require(UserDefaults(suiteName: UUID().uuidString))
    let first = ProjectionModeStore(defaults: defaults)
    #expect(!first.isEnabled)
    first.setEnabled(true)

    let restored = ProjectionModeStore(defaults: defaults)
    #expect(restored.isEnabled)
    #expect(restored.effectiveDynamicTypeSize(current: .large) == .xxLarge)
    #expect(restored.effectiveDynamicTypeSize(current: .accessibility3) == .accessibility3)
}

@Test func executionInspectorNeverTurnsMissingMetricsIntoZero() throws {
    let descriptor = EngineDescriptor(
        reference: EngineReference(id: "test"),
        name: "Moteur test",
        kind: .mlxLocal,
        state: .ready,
        contextWindow: TokenMeasurement(count: 4_096, accuracy: .exact),
        dataDestination: .device,
        capabilities: EngineCapabilities(reasoning: false, images: false, structuredOutput: false),
        recommendedFormats: [.plainText]
    )
    let execution = try PromptExecution(
        promptVersionID: PromptVersionID(rawValue: UUID()),
        engine: descriptor.reference,
        settings: GenerationSettings(),
        response: "Réponse",
        tokens: ExecutionTokenUsage(input: TokenMeasurement(count: 4, accuracy: .exact)),
        timing: ExecutionTiming(generation: .seconds(1))
    )

    let report = ExecutionInspectorReport(execution: execution, descriptor: descriptor)
    let output = try #require(report.tokens.first { $0.id == "output" })
    let resources = try #require(report.resources.first)

    #expect(output.value == "Non fourni")
    #expect(output.qualification == .notProvided)
    #expect(resources.value == "Non fournies")
    #expect(resources.qualification == .notProvided)
}

@Test func generationSettingsGuideUsesOnlyDeclaredCapabilities() {
    let capabilities = EngineCapabilities(
        reasoning: false,
        images: false,
        structuredOutput: false,
        supported: [.temperature, .outputTokenLimit]
    )

    #expect(capabilities.supports(.temperature))
    #expect(capabilities.supports(.outputTokenLimit))
    #expect(!capabilities.supports(.topP))
    #expect(!capabilities.supports(.systemPrompt))
    #expect(Set(GenerationSettingsCatalog.explanations.map(\.id)).count == 6)
}

@Test func appleGenerationStateHasFrenchPresentation() {
    #expect(ProbePresentation.title(for: .generating) == "Génération de la réponse…")
    #expect(ProbePresentation.title(for: .failure("Apple Intelligence désactivé")) == "Test échoué")
}

@Test func mlxDownloadStateHasFrenchPresentation() {
    #expect(ProbePresentation.title(for: .downloading(0.5)).contains("Téléchargement"))
    #expect(ProbePresentation.title(for: .loading(0.5)).contains("disque"))
    #expect(ProbePresentation.title(for: .idle) == "En attente")
}

@Test func everyDiagnosticHelpTopicHasStructuredFrenchContent() {
    #expect(DiagnosticHelpTopic.allCases.count == 6)
    for topic in DiagnosticHelpTopic.allCases {
        #expect(!topic.title.isEmpty)
        #expect(topic.sections.count >= 2)
        #expect(topic.sections.allSatisfy { !$0.title.isEmpty && $0.body.count > 40 })
    }
    #expect(DiagnosticHelpTopic.apple.sections.contains { $0.body.contains("hors ligne") })
    #expect(DiagnosticHelpTopic.privateCloudCompute.sections.contains { $0.body.contains("aucune donnée") })
    #expect(DiagnosticHelpTopic.measurements.sections.contains { $0.body.contains("estimation") })
}

@MainActor
@Test func helpRouterPresentsOnlyOneTopicAtATime() {
    let router = DiagnosticHelpRouter()
    router.present(.apple)
    #expect(router.presentedTopic == .apple)

    router.present(.mlx)
    #expect(router.presentedTopic == .mlx)

    router.dismiss()
    #expect(router.presentedTopic == nil)
}

@MainActor
@Test func mistralKeyIsClearedAfterSavingAndNeverWrittenToPreferences() throws {
    let defaults = try #require(UserDefaults(suiteName: UUID().uuidString))
    let keyStore = InMemoryAPIKeyStore()
    let store = EngineSettingsStore(
        preferences: UserDefaultsEnginePreferences(defaults: defaults),
        keyStore: keyStore,
        client: MistralAPIClient(transport: StubMistralTransport(statusCode: 200, body: #"{"data":[]}"#))
    )

    store.pendingAPIKey = "secret-test-key"
    store.saveAPIKey()

    #expect(store.pendingAPIKey.isEmpty)
    #expect(store.hasStoredAPIKey)
    #expect(try keyStore.read() == "secret-test-key")
    #expect(defaults.dictionaryRepresentation().values.contains { ($0 as? String) == "secret-test-key" } == false)
}

@MainActor
@Test func disablingDefaultEngineSelectsAnExplicitFallback() {
    let preferences = InMemoryEnginePreferences()
    let store = EngineSettingsStore(
        preferences: preferences,
        keyStore: InMemoryAPIKeyStore(),
        client: MistralAPIClient(transport: StubMistralTransport(statusCode: 200, body: #"{"data":[]}"#))
    )
    store.selectDefault("mlx.local")

    store.setEnabled(false, for: "mlx.local")

    #expect(store.defaultEngineID != "mlx.local")
    #expect(store.enabledAndAvailableEngines.contains { $0.id == store.defaultEngineID })
}

@MainActor
@Test func testingMistralKeyUsesModelsEndpointAndBearerAuthentication() async {
    let transport = RecordingMistralTransport(
        statusCode: 200,
        body: #"{"data":[{"id":"mistral-small-latest"}]}"#
    )
    let keyStore = InMemoryAPIKeyStore(value: "stored-key")
    let store = EngineSettingsStore(
        preferences: InMemoryEnginePreferences(),
        keyStore: keyStore,
        client: MistralAPIClient(transport: transport, baseURL: URL(string: "https://example.test")!)
    )

    await store.testAPIKey()

    let request = await transport.lastRequest
    #expect(request?.url?.path == "/v1/models")
    #expect(request?.httpMethod == "GET")
    #expect(request?.value(forHTTPHeaderField: "Authorization") == "Bearer stored-key")
    #expect(store.keyStatus.contains("1 modèle"))
}

@MainActor
@Test func mistralAuthenticationFailureHasAUsefulMessage() async {
    let store = EngineSettingsStore(
        preferences: InMemoryEnginePreferences(),
        keyStore: InMemoryAPIKeyStore(value: "invalid-key"),
        client: MistralAPIClient(transport: StubMistralTransport(statusCode: 401, body: "{}"))
    )

    await store.testAPIKey()

    #expect(store.keyStatus == "Clé refusée par Mistral.")
}

@MainActor
@Test func mistralStreamingUsesExactFinalUsageAndCloudMetrics() async throws {
    let lines = [
        #"data: {"choices":[{"delta":{"content":"Bon"}}]}"#,
        #"data: {"choices":[{"delta":{"content":"jour"}}],"usage":{"prompt_tokens":12,"completion_tokens":2}}"#,
        "data: [DONE]"
    ]
    let transport = StubMistralEventTransport(
        statusCode: 200,
        headers: ["X-RateLimit-Remaining": "42"],
        lines: lines
    )
    let executor = MistralPromptExecutor(
        modelID: "mistral-small-latest",
        contextLength: 32_768,
        apiKeyStore: InMemoryAPIKeyStore(value: "test-key"),
        transport: transport,
        pricing: MistralPricing(inputPerMillionTokens: 1, outputPerMillionTokens: 2, currencyCode: "EUR"),
        baseURL: URL(string: "https://example.test")!
    )
    let prompt = try PromptVersion(promptID: PromptID(rawValue: UUID()), revision: 1, content: "Bonjour")
    var partials: [String] = []

    let execution = try await executor.executeStreaming(prompt: prompt, settings: GenerationSettings(maximumOutputTokens: 50)) {
        partials.append($0)
    }

    #expect(execution.response == "Bonjour")
    #expect(execution.tokens.input == TokenMeasurement(count: 12, accuracy: .exact))
    #expect(execution.tokens.output == TokenMeasurement(count: 2, accuracy: .exact))
    #expect(execution.cloudMetrics?.estimatedCost == Decimal(string: "0.000016"))
    #expect(execution.cloudMetrics?.rateLimitHeaders.values.contains("42") == true)
    #expect(partials == ["Bon", "Bonjour"])
    let request = await transport.lastRequest
    let body = try #require(request?.httpBody)
    let object = try #require(JSONSerialization.jsonObject(with: body) as? [String: Any])
    #expect(object["stream"] as? Bool == true)
    #expect((object["stream_options"] as? [String: Any])?["include_usage"] as? Bool == true)
}

@MainActor
@Test func mistralStreamingMapsRateLimitFailure() async throws {
    let executor = MistralPromptExecutor(
        modelID: "mistral-small-latest",
        apiKeyStore: InMemoryAPIKeyStore(value: "test-key"),
        transport: StubMistralEventTransport(statusCode: 429, headers: ["Retry-After": "10"], lines: [])
    )
    let prompt = try PromptVersion(promptID: PromptID(rawValue: UUID()), revision: 1, content: "Bonjour")

    await #expect(throws: MistralAPIError.rateLimited(retryAfter: "10")) {
        try await executor.execute(prompt: prompt, settings: GenerationSettings())
    }
}

@MainActor
@Test func mistralStreamingMapsAuthenticationFailure() async throws {
    let executor = MistralPromptExecutor(
        modelID: "mistral-small-latest",
        apiKeyStore: InMemoryAPIKeyStore(value: "invalid-key"),
        transport: StubMistralEventTransport(statusCode: 401, headers: [:], lines: [])
    )
    let prompt = try PromptVersion(promptID: PromptID(rawValue: UUID()), revision: 1, content: "Bonjour")

    await #expect(throws: MistralAPIError.authentication) {
        try await executor.execute(prompt: prompt, settings: GenerationSettings())
    }
}

@MainActor
@Test func mistralStreamingHonorsTaskCancellation() async throws {
    let executor = MistralPromptExecutor(
        modelID: "mistral-small-latest",
        apiKeyStore: InMemoryAPIKeyStore(value: "test-key"),
        transport: StubMistralEventTransport(
            statusCode: 200,
            headers: [:],
            lines: [#"data: {"choices":[{"delta":{"content":"Bonjour"}}]}"#, "data: [DONE]"]
        )
    )
    let prompt = try PromptVersion(promptID: PromptID(rawValue: UUID()), revision: 1, content: "Bonjour")
    let task = Task { try await executor.execute(prompt: prompt, settings: GenerationSettings()) }
    task.cancel()

    await #expect(throws: CancellationError.self) {
        try await task.value
    }
}

@MainActor
@Test func mistralStreamingRejectsAStreamWithoutFinalUsage() async throws {
    let executor = MistralPromptExecutor(
        modelID: "mistral-small-latest",
        apiKeyStore: InMemoryAPIKeyStore(value: "test-key"),
        transport: StubMistralEventTransport(
            statusCode: 200,
            headers: [:],
            lines: [#"data: {"choices":[{"delta":{"content":"Bonjour"}}]}"#, "data: [DONE]"]
        )
    )
    let prompt = try PromptVersion(promptID: PromptID(rawValue: UUID()), revision: 1, content: "Bonjour")

    await #expect(throws: MistralAPIError.incompleteStream) {
        try await executor.execute(prompt: prompt, settings: GenerationSettings())
    }
}

private final class InMemoryAPIKeyStore: APIKeyStoring, @unchecked Sendable {
    private var value: String?

    init(value: String? = nil) { self.value = value }
    func containsKey() throws -> Bool { value != nil }
    func read() throws -> String? { value }
    func save(_ apiKey: String) throws { value = apiKey }
    func delete() throws { value = nil }
}

private final class InMemoryEnginePreferences: EnginePreferencesStoring, @unchecked Sendable {
    private var enabled: Set<String>?
    private var selectedDefault: String?
    private var budget: Double?
    private var prices = (input: 0.0, output: 0.0)

    func enabledEngineIDs() -> Set<String>? { enabled }
    func saveEnabledEngineIDs(_ ids: Set<String>) { enabled = ids }
    func defaultEngineID() -> String? { selectedDefault }
    func saveDefaultEngineID(_ id: String?) { selectedDefault = id }
    func monthlyBudget() -> Double? { budget }
    func saveMonthlyBudget(_ value: Double?) { budget = value }
    func inputPrice() -> Double { prices.input }
    func outputPrice() -> Double { prices.output }
    func savePrices(input: Double, output: Double) { prices = (input, output) }
}

private struct StubMistralTransport: MistralHTTPTransport {
    let statusCode: Int
    let body: String

    func data(for request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let response = HTTPURLResponse(
            url: request.url!,
            statusCode: statusCode,
            httpVersion: nil,
            headerFields: nil
        )!
        return (Data(body.utf8), response)
    }
}

private actor RecordingMistralTransport: MistralHTTPTransport {
    private(set) var lastRequest: URLRequest?
    private let statusCode: Int
    private let body: String

    init(statusCode: Int, body: String) {
        self.statusCode = statusCode
        self.body = body
    }

    func data(for request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        lastRequest = request
        let response = HTTPURLResponse(
            url: request.url!,
            statusCode: statusCode,
            httpVersion: nil,
            headerFields: nil
        )!
        return (Data(body.utf8), response)
    }
}

private actor StubMistralEventTransport: MistralEventTransport {
    private(set) var lastRequest: URLRequest?
    private let statusCode: Int
    private let headers: [String: String]
    private let lines: [String]

    init(statusCode: Int, headers: [String: String], lines: [String]) {
        self.statusCode = statusCode
        self.headers = headers
        self.lines = lines
    }

    func eventLines(for request: URLRequest) async throws -> MistralEventResponse {
        lastRequest = request
        let response = HTTPURLResponse(
            url: request.url!,
            statusCode: statusCode,
            httpVersion: nil,
            headerFields: headers
        )!
        return MistralEventResponse(
            response: response,
            lines: AsyncThrowingStream { continuation in
                for line in lines { continuation.yield(line) }
                continuation.finish()
            }
        )
    }
}
