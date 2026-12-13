import Foundation
import Testing
@testable import PalierKit

@Test func promptVariantKeepsLineageAndIncrementsRevision() throws {
    let promptID = PromptID(rawValue: UUID())
    let root = try PromptVersion(promptID: promptID, revision: 1, content: "  Résume ce texte.  ")
    let variant = try root.creatingVariant(content: "Résume ce texte en trois points.")

    #expect(root.content == "Résume ce texte.")
    #expect(variant.promptID == promptID)
    #expect(variant.parentVersionID == root.id)
    #expect(variant.revision == 2)
}

@Test func invalidPromptVersionsAreRejected() {
    let promptID = PromptID(rawValue: UUID())
    #expect(throws: PromptValidationError.emptyContent) {
        try PromptVersion(promptID: promptID, revision: 1, content: "  ")
    }
    #expect(throws: PromptValidationError.invalidRevision) {
        try PromptVersion(promptID: promptID, revision: 0, content: "Texte")
    }
}

@Test func tokenUsageKeepsIndependentAccuracyAndProviderDetails() {
    let usage = ExecutionTokenUsage(
        input: TokenMeasurement(count: 100, accuracy: .exact),
        output: TokenMeasurement(count: 30, accuracy: .estimated),
        cachedInput: TokenMeasurement(count: 40, accuracy: .exact),
        reasoning: TokenMeasurement(count: 12, accuracy: .estimated)
    )

    #expect(usage.input.accuracy == .exact)
    #expect(usage.output?.accuracy == .estimated)
    #expect(usage.cachedInput?.count == 40)
    #expect(usage.reasoning?.count == 12)
}

@Test func outputBudgetUsesOnlyTheContextRemainingAfterPreparedInput() {
    #expect(OutputTokenBudget.effectiveMaximum(
        requested: 256,
        contextWindow: 1_024,
        inputTokens: 900
    ) == 124)
    #expect(OutputTokenBudget.effectiveMaximum(
        requested: 64,
        contextWindow: 1_024,
        inputTokens: 900
    ) == 64)
    #expect(OutputTokenBudget.effectiveMaximum(
        requested: 256,
        contextWindow: 1_024,
        inputTokens: 1_024
    ) == 0)
}

@Test func executionReportsWhenTheEffectiveOutputLimitIsReached() throws {
    let versionID = PromptVersionID(rawValue: UUID())
    let limited = try PromptExecution(
        promptVersionID: versionID,
        engine: EngineReference(id: "test-engine"),
        settings: GenerationSettings(maximumOutputTokens: 32),
        response: "Réponse limitée",
        tokens: ExecutionTokenUsage(
            input: TokenMeasurement(count: 10, accuracy: .exact),
            output: TokenMeasurement(count: 32, accuracy: .exact)
        ),
        timing: ExecutionTiming(generation: .seconds(1))
    )
    let complete = try PromptExecution(
        promptVersionID: versionID,
        engine: EngineReference(id: "test-engine"),
        settings: GenerationSettings(maximumOutputTokens: 32),
        response: "Réponse complète",
        tokens: ExecutionTokenUsage(
            input: TokenMeasurement(count: 10, accuracy: .exact),
            output: TokenMeasurement(count: 12, accuracy: .exact)
        ),
        timing: ExecutionTiming(generation: .seconds(1))
    )

    #expect(limited.reachedOutputLimit)
    #expect(!complete.reachedOutputLimit)
}

@Test func executionRecordsSettingsTimingAndDate() throws {
    let date = Date(timeIntervalSince1970: 1_800_000_000)
    let versionID = PromptVersionID(rawValue: UUID())
    let settings = GenerationSettings(
        temperature: 0.7,
        maximumOutputTokens: 300,
        seed: 42,
        reasoningLevel: .medium,
        requestedFormat: .markdown
    )
    let execution = try PromptExecution(
        promptVersionID: versionID,
        engine: EngineReference(id: "test-engine", revision: "v1"),
        settings: settings,
        response: " Réponse ",
        tokens: ExecutionTokenUsage(input: TokenMeasurement(count: 10, accuracy: .exact)),
        timing: ExecutionTiming(
            timeToFirstToken: .milliseconds(100),
            generation: .seconds(2),
            loading: .milliseconds(500)
        ),
        executedAt: date
    )

    #expect(execution.response == "Réponse")
    #expect(execution.settings == settings)
    #expect(execution.timing.total == .milliseconds(2_500))
    #expect(execution.executedAt == date)
}

@Test func diagnosticResultConvertsWithoutInventingUnavailableMeasurements() throws {
    let diagnostic = try DiagnosticResult(
        response: "Bonjour",
        promptTokens: 8,
        promptTokenAccuracy: .exact,
        generatedTokens: 3,
        generatedTokenAccuracy: .exact,
        duration: .milliseconds(400),
        loadingDuration: .milliseconds(100)
    )
    let execution = try PromptExecution(
        promptVersionID: PromptVersionID(rawValue: UUID()),
        engine: EngineReference(id: "local"),
        settings: GenerationSettings(temperature: 0.2),
        diagnosticResult: diagnostic
    )

    #expect(execution.tokens.input == diagnostic.promptTokens)
    #expect(execution.tokens.output == diagnostic.generatedTokens)
    #expect(execution.tokens.cachedInput == nil)
    #expect(execution.tokens.reasoning == nil)
    #expect(execution.timing.timeToFirstToken == nil)
    #expect(execution.timing.total == .milliseconds(500))
}
