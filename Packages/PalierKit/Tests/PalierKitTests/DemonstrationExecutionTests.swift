import Foundation
import Testing
@testable import PalierKit

private struct StubPromptExecutor: PromptExecuting {
    let descriptor: EngineDescriptor
    let response: String
    let delay: Duration

    func execute(prompt: PromptVersion, settings: GenerationSettings) async throws -> PromptExecution {
        try await Task.sleep(for: delay)
        return try PromptExecution(
            promptVersionID: prompt.id,
            engine: descriptor.reference,
            settings: settings,
            response: response,
            tokens: ExecutionTokenUsage(
                input: TokenMeasurement(count: 4, accuracy: .exact),
                output: TokenMeasurement(count: 2, accuracy: .exact)
            ),
            timing: ExecutionTiming(timeToFirstToken: .milliseconds(5), generation: delay),
            executedAt: Date(timeIntervalSince1970: 1)
        )
    }
}

private struct StreamingStubPromptExecutor: PromptExecuting {
    let descriptor: EngineDescriptor

    func execute(prompt: PromptVersion, settings: GenerationSettings) async throws -> PromptExecution {
        try await result(prompt: prompt, settings: settings)
    }

    func executeStreaming(
        prompt: PromptVersion,
        settings: GenerationSettings,
        onPartialResponse: @escaping @MainActor @Sendable (String) -> Void
    ) async throws -> PromptExecution {
        await onPartialResponse("Bonjour")
        await onPartialResponse("Bonjour monde")
        return try await result(prompt: prompt, settings: settings)
    }

    private func result(prompt: PromptVersion, settings: GenerationSettings) async throws -> PromptExecution {
        try PromptExecution(
            promptVersionID: prompt.id,
            engine: descriptor.reference,
            settings: settings,
            response: "Bonjour monde",
            tokens: ExecutionTokenUsage(
                input: TokenMeasurement(count: 2, accuracy: .exact),
                output: TokenMeasurement(count: 2, accuracy: .exact)
            ),
            timing: ExecutionTiming(timeToFirstToken: .milliseconds(1), generation: .milliseconds(2))
        )
    }
}

private struct FailingPromptExecutor: PromptExecuting {
    let descriptor: EngineDescriptor

    func execute(prompt: PromptVersion, settings: GenerationSettings) async throws -> PromptExecution {
        throw DiagnosticError.operationFailed("échec simulé")
    }
}

private actor ExecutionConcurrencyProbe {
    private var active = 0
    private(set) var maximumActive = 0

    func begin() {
        active += 1
        maximumActive = max(maximumActive, active)
    }

    func end() { active -= 1 }
}

private struct ProbedPromptExecutor: PromptExecuting {
    let descriptor: EngineDescriptor
    let probe: ExecutionConcurrencyProbe

    func execute(prompt: PromptVersion, settings: GenerationSettings) async throws -> PromptExecution {
        await probe.begin()
        do {
            try await Task.sleep(for: .milliseconds(10))
            await probe.end()
            return try PromptExecution(
                promptVersionID: prompt.id,
                engine: descriptor.reference,
                settings: settings,
                response: descriptor.name,
                tokens: ExecutionTokenUsage(input: TokenMeasurement(count: 1, accuracy: .exact)),
                timing: ExecutionTiming(generation: .milliseconds(10))
            )
        } catch {
            await probe.end()
            throw error
        }
    }
}

private func demoDescriptor(_ id: String) -> EngineDescriptor {
    EngineDescriptor(
        reference: EngineReference(id: id, revision: "test"),
        name: id,
        kind: .mlxLocal,
        state: .available,
        contextWindow: TokenMeasurement(count: 2_048, accuracy: .exact),
        dataDestination: .device,
        capabilities: EngineCapabilities(reasoning: false, images: false, structuredOutput: false),
        recommendedFormats: [.plainText]
    )
}

private func unavailableDescriptor(_ id: String) -> EngineDescriptor {
    EngineDescriptor(
        reference: EngineReference(id: id),
        name: id,
        kind: .thirdPartyCloud(provider: "Test"),
        state: .unavailable(.systemNotReady),
        contextWindow: TokenMeasurement(count: 0, accuracy: .estimated),
        dataDestination: .thirdPartyCloud(provider: "Test"),
        capabilities: EngineCapabilities(reasoning: false, images: false, structuredOutput: false),
        recommendedFormats: [.plainText]
    )
}

@MainActor
@Test func comparisonKeepsConfiguredEngineOrderAndSettings() async {
    let first = StubPromptExecutor(descriptor: demoDescriptor("first"), response: "A", delay: .milliseconds(20))
    let second = StubPromptExecutor(descriptor: demoDescriptor("second"), response: "B", delay: .milliseconds(1))
    let store = EngineComparisonStore(prompt: "Question", executors: [first, second])
    store.temperature = 0.6
    store.maximumOutputTokens = 384

    await store.compare()

    #expect(store.results.map(\.engineID) == ["first", "second"])
    guard case .success(let execution) = store.results[0].outcome,
          case .success(let otherExecution) = store.results[1].outcome else {
        Issue.record("La comparaison devait réussir.")
        return
    }
    #expect(execution.settings.temperature == 0.6)
    #expect(execution.settings.maximumOutputTokens == 384)
    #expect(execution.promptVersionID == otherExecution.promptVersionID)
}

@MainActor
@Test func comparisonSupportsThreeAndFourUniqueEnginesInSelectionOrder() async {
    let executors = ["one", "two", "three", "four"].map {
        StubPromptExecutor(descriptor: demoDescriptor($0), response: $0, delay: $0 == "one" ? .milliseconds(20) : .milliseconds(1))
    }
    let store = EngineComparisonStore(prompt: "Question", executors: executors)

    store.toggleSelection("three")
    #expect(store.selectedEngineIDs == ["one", "two", "three"])
    await store.compare()
    #expect(store.results.map(\.engineID) == ["one", "two", "three"])

    store.toggleSelection("four")
    #expect(store.selectedEngineIDs == ["one", "two", "three", "four"])
    await store.compare()
    #expect(store.results.map(\.engineID) == ["one", "two", "three", "four"])
    #expect(store.results.allSatisfy { if case .success = $0.outcome { true } else { false } })
}

@MainActor
@Test func comparisonExecutesEnginesStrictlyInSequence() async {
    let probe = ExecutionConcurrencyProbe()
    let executors = ["one", "two", "three"].map {
        ProbedPromptExecutor(descriptor: demoDescriptor($0), probe: probe)
    }
    let store = EngineComparisonStore(prompt: "Question", executors: executors)
    store.toggleSelection("three")

    await store.compare()

    #expect(await probe.maximumActive == 1)
    #expect(store.results.allSatisfy { if case .success = $0.outcome { true } else { false } })
}

@MainActor
@Test func comparisonPublishesStreamingTextInItsStableColumn() async {
    let streaming = StreamingStubPromptExecutor(descriptor: demoDescriptor("stream"))
    let other = StubPromptExecutor(descriptor: demoDescriptor("other"), response: "Autre", delay: .zero)
    let store = EngineComparisonStore(prompt: "Question", executors: [streaming, other])

    await store.compare()

    #expect(store.results.map(\.engineID) == ["stream", "other"])
    #expect(store.streamingResponses["stream"] == "Bonjour monde")
}

@MainActor
@Test func comparisonPreservesSuccessfulColumnsAfterPartialFailure() async {
    let first = StubPromptExecutor(descriptor: demoDescriptor("success"), response: "OK", delay: .milliseconds(5))
    let failed = FailingPromptExecutor(descriptor: demoDescriptor("failure"))
    let third = StubPromptExecutor(descriptor: demoDescriptor("third"), response: "OK", delay: .milliseconds(1))
    let store = EngineComparisonStore(prompt: "Question", executors: [first, failed, third])
    store.toggleSelection("third")

    await store.compare()

    #expect(store.results.map(\.engineID) == ["success", "failure", "third"])
    guard case .success = store.results[0].outcome,
          case .failure(let message) = store.results[1].outcome,
          case .success = store.results[2].outcome else {
        Issue.record("Le succès, l’échec partiel et l’ordre devaient être conservés.")
        return
    }
    #expect(message.contains("échec simulé"))
}

@MainActor
@Test func unavailableEngineKeepsAGrayedColumnWithoutExecutor() async {
    let first = StubPromptExecutor(descriptor: demoDescriptor("one"), response: "A", delay: .zero)
    let second = StubPromptExecutor(descriptor: demoDescriptor("two"), response: "B", delay: .zero)
    let unavailable = unavailableDescriptor("offline")
    let store = EngineComparisonStore(
        prompt: "Question",
        executors: [first, second],
        unavailableEngines: [unavailable]
    )
    store.toggleSelection("offline")

    await store.compare()

    #expect(store.results.map(\.engineID) == ["one", "two", "offline"])
    guard case .unavailable(let reason) = store.results[2].outcome else {
        Issue.record("La colonne indisponible devait rester présente.")
        return
    }
    #expect(reason.contains("non prêt"))
}

@MainActor
@Test func cancellingComparisonStopsAllSelectedEngines() async {
    let executors = ["one", "two", "three"].map {
        StubPromptExecutor(descriptor: demoDescriptor($0), response: $0, delay: .seconds(2))
    }
    let store = EngineComparisonStore(prompt: "Question", executors: executors)
    store.toggleSelection("three")
    let task = Task { await store.compare() }
    try? await Task.sleep(for: .milliseconds(20))
    task.cancel()
    await task.value

    #expect(!store.isRunning)
    #expect(store.results.allSatisfy {
        if case .failure(let message) = $0.outcome { return message == "Comparaison annulée." }
        return false
    })
}

@MainActor
@Test func nonDeterminismRunCreatesRequestedIndependentExecutions() async {
    let executor = StubPromptExecutor(
        descriptor: demoDescriptor("repeat"),
        response: "Variante",
        delay: .zero
    )
    let store = NonDeterminismStore(prompt: "Question", executors: [executor])
    store.temperature = 0.9
    store.maximumOutputTokens = 320
    store.repetitionCount = 4

    await store.run()

    #expect(store.results.count == 4)
    #expect(Set(store.results.map(\.id)).count == 4)
    for result in store.results {
        guard case .success(let execution) = result.outcome else {
            Issue.record("Chaque passe devait réussir.")
            continue
        }
        #expect(execution.settings.temperature == 0.9)
        #expect(execution.settings.maximumOutputTokens == 320)
    }
}

@MainActor
@Test func settingsReplayKeepsPromptAndChangesOnlyTemperature() async {
    let executor = StubPromptExecutor(descriptor: demoDescriptor("settings"), response: "Variante", delay: .zero)
    let store = NonDeterminismStore(prompt: "Même prompt", executors: [executor])
    store.temperature = 0.2
    store.comparisonTemperature = 0.9
    store.maximumOutputTokens = 320

    await store.compareSettings()

    #expect(store.settingsComparisonResults.count == 2)
    let executions = store.settingsComparisonResults.compactMap { result -> PromptExecution? in
        guard case .success(let execution) = result.outcome else { return nil }
        return execution
    }
    #expect(executions.map { $0.settings.temperature } == [0.2, 0.9])
    #expect(executions.allSatisfy { $0.settings.maximumOutputTokens == 320 })
    #expect(Set(executions.map(\.promptVersionID)).count == 1)
}

@Test func promptInputDetailsSeparatesUserAndTemplateTokens() {
    let details = PromptInputDetails(
        userPrompt: "Question",
        userTokens: TokenMeasurement(count: 15, accuracy: .exact),
        completeInputTokens: TokenMeasurement(count: 550, accuracy: .exact),
        renderedInput: "[SYSTEM_PROMPT]…[INST]Question[/INST]"
    )

    #expect(details.templateTokens == 535)
}

@Test func preparedPromptSegmentationPreservesExactInput() {
    let raw = "<s>[SYSTEM_PROMPT]Tu aides.[/SYSTEM_PROMPT][INST]Question[/INST]"
    let segments = PreparedPromptSegmenter.segments(in: raw, userPrompt: "Question")

    #expect(segments.map(\.text).joined() == raw)
    #expect(segments.contains { $0.kind == .system && $0.text == "Tu aides." })
    #expect(segments.contains { $0.kind == .user && $0.text == "Question" })
    #expect(segments.contains { $0.kind == .template })
}

@Test func preparedPromptSegmentationFallsBackWithoutInventingUserContent() {
    let raw = "<s>[INST]Texte transformé[/INST]"
    let segments = PreparedPromptSegmenter.segments(in: raw, userPrompt: "Texte absent")

    #expect(segments.map(\.text).joined() == raw)
    #expect(!segments.contains { $0.kind == .user })
}

@MainActor
@Test func outputTokenLimitUsesTheSmallestSelectedContextWindow() {
    let first = StubPromptExecutor(descriptor: demoDescriptor("first"), response: "A", delay: .zero)
    let second = StubPromptExecutor(descriptor: demoDescriptor("second"), response: "B", delay: .zero)
    let store = EngineComparisonStore(prompt: "Question", executors: [first, second])

    #expect(store.maximumOutputTokens == 256)
    #expect(store.maximumOutputTokenLimit == 2_047)
}

@MainActor
@Test func nonDeterminismDefaultsToFiveRunsAndPublishesStreamingOutput() async {
    let executor = StreamingStubPromptExecutor(descriptor: demoDescriptor("stream"))
    let store = NonDeterminismStore(prompt: "Question", executors: [executor])
    #expect(store.repetitionCount == 5)
    store.repetitionCount = 1

    await store.run()

    #expect(store.results.count == 1)
    #expect(store.streamingResponse == "Bonjour monde")
    #expect(store.currentRepetition == 1)
}

@MainActor
@Test func deterministicModePropagatesSeedAndZeroTemperature() async {
    let executor = StubPromptExecutor(descriptor: demoDescriptor("seed"), response: "A", delay: .zero)
    let store = NonDeterminismStore(prompt: "Question", executors: [executor])
    store.repetitionCount = 1
    store.fixedSeed = 123
    store.useDeterministicSettings()

    await store.run()

    guard case .success(let execution) = store.results.first?.outcome else {
        Issue.record("Le tirage devait réussir.")
        return
    }
    #expect(execution.settings.temperature == 0)
    #expect(execution.settings.seed == 123)
}

@Test func reasoningTagsAreSeparatedWithoutLosingTheAnswer() {
    let content = ReasoningContent.parse("<think>Étape interne</think>Réponse finale")

    #expect(content.reasoning == "Étape interne")
    #expect(content.answer == "Réponse finale")
    #expect(ReasoningContent.parse("Réponse brute").answer == "Réponse brute")
}
