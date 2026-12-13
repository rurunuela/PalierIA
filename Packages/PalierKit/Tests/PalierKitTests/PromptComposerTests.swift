import Foundation
import Testing
@testable import PalierKit

@Suite("Prompt Composer")
@MainActor
struct PromptComposerTests {
    @Test("Le catalogue initialise et assemble les six blocs dans l’ordre")
    func initializesFromCatalog() throws {
        let catalog = try PromptTechniqueCatalogLoader().loadBundled()
        let store = PromptComposerStore(definitions: catalog.blocs.sorted { $0.ordre < $1.ordre }, tokenizers: [WordTokenizer()], storage: MemoryStorage())
        #expect(store.blocks.count == 6)
        #expect(store.blocks.map(\.id) == catalog.blocs.sorted { $0.ordre < $1.ordre }.map(\.id))
        #expect(store.assembledPrompt == store.enabledBlocks.map(\.text).joined(separator: PromptComposerStore.separator))
    }

    @Test("Activation et ordre conservent le contenu")
    func activationAndOrdering() throws {
        let catalog = try PromptTechniqueCatalogLoader().loadBundled()
        let store = PromptComposerStore(definitions: catalog.blocs.sorted { $0.ordre < $1.ordre }, tokenizers: [WordTokenizer()], storage: MemoryStorage())
        let first = try #require(store.blocks.first)
        let second = try #require(store.blocks.dropFirst().first)
        store.setEnabled(false, for: first.id)
        #expect(!store.assembledPrompt.contains(first.text))
        store.setEnabled(true, for: first.id)
        store.move(first.id, by: 1)
        #expect(store.blocks.first?.id == second.id)
        #expect(store.blocks[1].text == first.text)
    }

    @Test("Le comptage distingue blocs, séparateurs et total exact")
    func tokenAccounting() async throws {
        let catalog = try PromptTechniqueCatalogLoader().loadBundled()
        let store = PromptComposerStore(definitions: catalog.blocs.sorted { $0.ordre < $1.ordre }, tokenizers: [CharacterTokenizer()], contextWindows: ["test": 10_000], storage: MemoryStorage())
        for block in store.blocks { store.setEnabled(false, for: block.id) }
        let first = try #require(store.blocks.first)
        let second = try #require(store.blocks.dropFirst().first)
        store.updateText("abc", for: first.id)
        store.updateText("de", for: second.id)
        store.setEnabled(true, for: first.id)
        store.setEnabled(true, for: second.id)
        await store.refreshTokenCounts()
        #expect(store.tokenSummary?.blocks.map(\.count) == [3, 2])
        #expect(store.tokenSummary?.separatorCount == 2)
        #expect(store.tokenSummary?.exactTotal == 7)
        #expect(store.remainingContext == 9_993)
    }

    @Test("L’état survit à la recréation du store")
    func persistence() throws {
        let catalog = try PromptTechniqueCatalogLoader().loadBundled()
        let storage = MemoryStorage()
        let definitions = catalog.blocs.sorted { $0.ordre < $1.ordre }
        let firstStore = PromptComposerStore(definitions: definitions, tokenizers: [WordTokenizer()], storage: storage)
        let first = try #require(firstStore.blocks.first)
        firstStore.updateText("Texte conservé", for: first.id)
        firstStore.setEnabled(false, for: first.id)
        let restored = PromptComposerStore(definitions: definitions, tokenizers: [WordTokenizer()], storage: storage)
        #expect(restored.blocks.first?.text == "Texte conservé")
        #expect(restored.blocks.first?.isEnabled == false)
    }

    @Test("Un recalcul remplacé ne publie pas une fausse analyse annulée")
    func supersededAnalysisIsSilent() async throws {
        let catalog = try PromptTechniqueCatalogLoader().loadBundled()
        let store = PromptComposerStore(definitions: catalog.blocs, tokenizers: [CancellingTokenizer()], storage: MemoryStorage())
        let task = Task { await store.refreshTokenCounts() }
        try await Task.sleep(for: .milliseconds(5))
        task.cancel()
        await task.value
        #expect(store.tokenizationError != "Analyse annulée.")
    }

    @Test("Le préremplissage conserve le prompt source, y compris pour la tâche")
    func analysisPrefillPreservesSource() throws {
        let catalog = try PromptTechniqueCatalogLoader().loadBundled()
        let store = PromptComposerStore(
            definitions: catalog.blocs,
            tokenizers: [WordTokenizer()],
            storage: MemoryStorage()
        )
        store.apply(.init(sourcePrompt: "Demande initiale", blockID: "tache", suggestion: "Rédige…"))

        let task = try #require(store.blocks.first { $0.id == "tache" })
        #expect(task.text.contains("Demande initiale"))
        #expect(task.text.contains("Rédige…"))
    }
}

private final class MemoryStorage: PromptComposerStateStoring, @unchecked Sendable {
    private var data: Data?
    func load() -> Data? { data }
    func save(_ data: Data) { self.data = data }
}

private struct WordTokenizer: TextTokenizing {
    let engine = EngineReference(id: "test")
    let engineName = "Test"
    func tokenize(_ text: String) async -> TokenizationReport { makeReport(text, count: text.split(whereSeparator: \.isWhitespace).count) }
}

private struct CharacterTokenizer: TextTokenizing {
    let engine = EngineReference(id: "test")
    let engineName = "Test"
    func tokenize(_ text: String) async -> TokenizationReport { makeReport(text, count: text.count) }
}

private struct CancellingTokenizer: TextTokenizing {
    let engine = EngineReference(id: "test")
    let engineName = "Test"
    func tokenize(_ text: String) async -> TokenizationReport {
        do {
            try await Task.sleep(for: .seconds(1))
            return makeReport(text, count: text.count)
        } catch {
            return TokenizationReport(engine: engine, engineName: engineName, characterCount: text.count, outcome: .unavailable("Analyse annulée."))
        }
    }
}

private func makeReport(_ text: String, count: Int) -> TokenizationReport {
    TokenizationReport(engine: EngineReference(id: "test"), engineName: "Test", characterCount: text.count, outcome: .success(measurement: TokenMeasurement(count: count, accuracy: .exact), pieces: nil))
}
