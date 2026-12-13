import Foundation
import Testing
@testable import PalierKit

private struct StubTokenizer: TextTokenizing {
    let engine: EngineReference
    let engineName: String
    let outcome: TokenizationOutcome

    func tokenize(_ text: String) async -> TokenizationReport {
        TokenizationReport(
            engine: engine,
            engineName: engineName,
            characterCount: text.count,
            outcome: outcome
        )
    }
}

@Test func tokenReportComputesCharactersPerToken() {
    let report = TokenizationReport(
        engine: EngineReference(id: "test"),
        engineName: "Test",
        characterCount: 12,
        outcome: .success(
            measurement: TokenMeasurement(count: 3, accuracy: .exact),
            pieces: nil
        )
    )

    #expect(report.charactersPerToken == 4)
}

@Test func emptyTokenReportDoesNotDivideByZero() {
    let report = TokenizationReport(
        engine: EngineReference(id: "test"),
        engineName: "Test",
        characterCount: 0,
        outcome: .success(
            measurement: TokenMeasurement(count: 0, accuracy: .exact),
            pieces: []
        )
    )

    #expect(report.charactersPerToken == nil)
    #expect(report.tokensPerWord(wordCount: 0) == nil)
}

@Test func tokenReportComputesTokensPerWord() {
    let report = TokenizationReport(
        engine: EngineReference(id: "test"),
        engineName: "Test",
        characterCount: 20,
        outcome: .success(
            measurement: TokenMeasurement(count: 9, accuracy: .exact),
            pieces: nil
        )
    )

    #expect(report.tokensPerWord(wordCount: 6) == 1.5)
}

@MainActor
@Test func tokenizationStoreUsesInjectedProvidersInStableOrder() async {
    let apple = StubTokenizer(
        engine: EngineReference(id: "apple"),
        engineName: "Apple",
        outcome: .success(
            measurement: TokenMeasurement(count: 5, accuracy: .exact),
            pieces: nil
        )
    )
    let mlx = StubTokenizer(
        engine: EngineReference(id: "mlx", revision: "fixed"),
        engineName: "MLX",
        outcome: .success(
            measurement: TokenMeasurement(count: 6, accuracy: .exact),
            pieces: [TokenPiece(position: 0, tokenID: 42, value: "Bonjour")]
        )
    )
    let store = TokenizationStore(text: "Bonjour", tokenizers: [apple, mlx])
    store.selectedEngineID = "mlx"

    await store.analyze()

    #expect(store.engines.map(\.id) == ["apple", "mlx"])
    #expect(store.reports.map(\.engine.id) == ["mlx"])
    #expect(!store.isAnalyzing)
    guard case .success(let measurement, let pieces) = store.reports[0].outcome else {
        Issue.record("Le rapport MLX devait réussir.")
        return
    }
    #expect(measurement == TokenMeasurement(count: 6, accuracy: .exact))
    #expect(pieces?.first?.tokenID == 42)
}

@MainActor
@Test func tokenizationStoreCountsWordsSeparatelyFromTokens() {
    let tokenizer = StubTokenizer(
        engine: EngineReference(id: "test"),
        engineName: "Test",
        outcome: .unavailable("Sans importance")
    )
    let store = TokenizationStore(
        text: "Bonjour, le monde ! C’est utile.",
        tokenizers: [tokenizer]
    )
    #expect(store.wordCount == 6)
}

@MainActor
@Test func emptyInputClearsPreviousReportsWithoutCallingAProvider() async {
    let tokenizer = StubTokenizer(
        engine: EngineReference(id: "test"),
        engineName: "Test",
        outcome: .unavailable("Ne devrait pas être conservé")
    )
    let store = TokenizationStore(text: "Texte", tokenizers: [tokenizer])
    await store.analyze()
    #expect(store.reports.count == 1)

    store.text = ""
    await store.analyze()

    #expect(store.reports.isEmpty)
}

@Test func comparisonReportsFrenchMinusEnglishTokenDifference() {
    func report(_ count: Int) -> TokenizationReport {
        TokenizationReport(
            engine: EngineReference(id: "test"),
            engineName: "Test",
            characterCount: 10,
            outcome: .success(
                measurement: TokenMeasurement(count: count, accuracy: .exact),
                pieces: nil
            )
        )
    }

    let comparison = TokenizationComparison(french: report(12), english: report(9))
    #expect(comparison.tokenDifference == 3)
}

@MainActor
@Test func customComparisonUsesSelectedEngineAndKeepsVoteHidden() async {
    let tokenizer = StubTokenizer(
        engine: EngineReference(id: "mlx"),
        engineName: "MLX",
        outcome: .success(
            measurement: TokenMeasurement(count: 7, accuracy: .exact),
            pieces: [TokenPiece(position: 0, tokenID: 1, value: "test")]
        )
    )
    let store = TokenizationStore(text: "Texte", tokenizers: [tokenizer])
    store.comparisonLeftText = "Premier texte"
    store.comparisonRightText = "Second texte"
    store.isVoteMode = true

    await store.compareTexts()

    #expect(store.textComparison?.french.engine.id == "mlx")
    #expect(store.textComparison?.english.engine.id == "mlx")
    #expect(!store.isVoteRevealed)
    store.revealVote()
    #expect(store.isVoteRevealed)
    store.hideVote()
    #expect(!store.isVoteRevealed)
}
