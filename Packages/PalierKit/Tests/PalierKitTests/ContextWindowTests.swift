import Foundation
import Testing
@testable import PalierKit

@Test func contextBudgetSeparatesPromptReserveRemainingAndOverflow() {
    let available = ContextBudget(
        contextWindow: TokenMeasurement(count: 1_000, accuracy: .exact),
        promptTokens: TokenMeasurement(count: 600, accuracy: .exact),
        reservedResponseTokens: 200
    )
    #expect(available.occupiedTokens == 800)
    #expect(available.remainingTokens == 200)
    #expect(available.overflowTokens == 0)
    #expect(available.usageFraction == 0.8)

    let overflow = ContextBudget(
        contextWindow: TokenMeasurement(count: 1_000, accuracy: .exact),
        promptTokens: TokenMeasurement(count: 900, accuracy: .exact),
        reservedResponseTokens: 250
    )
    #expect(overflow.remainingTokens == 0)
    #expect(overflow.overflowTokens == 150)
}

@MainActor
@Test func contextStoreUsesSelectedInjectedTokenizer() async {
    let descriptor = EngineDescriptor(
        reference: EngineReference(id: "small"),
        name: "Petit moteur",
        kind: .mlxLocal,
        state: .available,
        contextWindow: TokenMeasurement(count: 100, accuracy: .exact),
        dataDestination: .device,
        capabilities: EngineCapabilities(reasoning: false, images: false, structuredOutput: false),
        recommendedFormats: [.plainText]
    )
    let tokenizer = ContextStubTokenizer(count: 80)
    let store = ContextWindowStore(
        text: "Test",
        reservedResponseTokens: 30,
        engines: [ContextTokenizingEngine(descriptor: descriptor, tokenizer: tokenizer)]
    )

    await store.analyze()

    guard case .success(let budget) = store.report?.outcome else {
        Issue.record("Le budget devait être disponible.")
        return
    }
    #expect(budget.overflowTokens == 10)
}

private struct ContextStubTokenizer: TextTokenizing {
    let count: Int
    let engine = EngineReference(id: "small")
    let engineName = "Petit moteur"

    func tokenize(_ text: String) async -> TokenizationReport {
        TokenizationReport(
            engine: engine,
            engineName: engineName,
            characterCount: text.count,
            outcome: .success(
                measurement: TokenMeasurement(count: count, accuracy: .exact),
                pieces: nil
            )
        )
    }
}
