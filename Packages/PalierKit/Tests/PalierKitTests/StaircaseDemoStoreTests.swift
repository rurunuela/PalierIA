import Foundation
import Testing
@testable import PalierKit

@Suite("Vue Escalier")
@MainActor
struct StaircaseDemoStoreTests {
    @Test("Les six paliers reprennent exactement le catalogue et identifient un seul ajout")
    func loadsExactCatalogSteps() throws {
        let catalog = try PromptTechniqueCatalogLoader().loadBundled()
        let store = StaircaseDemoStore(demo: catalog.escalierDemo, blocks: catalog.blocs, executors: [StaircaseExecutor()])
        #expect(store.results.count == 6)
        #expect(store.results.map(\.step.prompt) == catalog.escalierDemo.paliers.map(\.prompt))
        #expect(store.results.first?.addedBlock == nil)
        for index in 1..<store.results.count {
            let previous = Set(store.results[index - 1].step.blocs)
            let additions = store.results[index].step.blocs.filter { !previous.contains($0) }
            #expect(additions.count == 1)
            #expect(store.results[index].addedBlock?.id == additions.first)
        }
    }

    @Test("L’ordre des colonnes reste stable malgré des terminaisons désordonnées")
    func stableOrder() async throws {
        let catalog = try PromptTechniqueCatalogLoader().loadBundled()
        let executor = StaircaseExecutor(delays: Dictionary(uniqueKeysWithValues: catalog.escalierDemo.paliers.map { ($0.prompt, 6 - $0.palier) }))
        let store = StaircaseDemoStore(demo: catalog.escalierDemo, blocks: catalog.blocs, executors: [executor])
        await store.run()
        #expect(store.results.map(\.step.palier) == [0, 1, 2, 3, 4, 5])
        #expect(store.results.allSatisfy { if case .success = $0.outcome { true } else { false } })
    }

    @Test("Les six paliers ne sollicitent jamais le moteur en concurrence")
    func sequentialExecution() async throws {
        let catalog = try PromptTechniqueCatalogLoader().loadBundled()
        let probe = StaircaseConcurrencyProbe()
        let store = StaircaseDemoStore(demo: catalog.escalierDemo, blocks: catalog.blocs, executors: [ProbedStaircaseExecutor(probe: probe)])
        await store.run()
        #expect(await probe.maximumActive == 1)
    }

    @Test("Un échec reste limité à sa colonne")
    func partialFailure() async throws {
        let catalog = try PromptTechniqueCatalogLoader().loadBundled()
        let failedPrompt = catalog.escalierDemo.paliers[2].prompt
        let store = StaircaseDemoStore(demo: catalog.escalierDemo, blocks: catalog.blocs, executors: [StaircaseExecutor(failedPrompt: failedPrompt)])
        await store.run()
        #expect(store.results.filter { if case .failure = $0.outcome { true } else { false } }.map(\.step.palier) == [2])
        #expect(store.results.filter { if case .success = $0.outcome { true } else { false } }.count == 5)
    }

    @Test("L’annulation arrête tous les paliers encore actifs")
    func cancellation() async throws {
        let catalog = try PromptTechniqueCatalogLoader().loadBundled()
        let store = StaircaseDemoStore(demo: catalog.escalierDemo, blocks: catalog.blocs, executors: [StaircaseExecutor(delays: Dictionary(uniqueKeysWithValues: catalog.escalierDemo.paliers.map { ($0.prompt, 100) }))])
        store.start()
        try await Task.sleep(for: .milliseconds(10))
        store.cancel()
        try await Task.sleep(for: .milliseconds(30))
        #expect(!store.isRunning)
        #expect(store.results.allSatisfy { if case .cancelled = $0.outcome { true } else { false } })
    }
}

private actor StaircaseConcurrencyProbe {
    private var active = 0
    private(set) var maximumActive = 0
    func begin() { active += 1; maximumActive = max(maximumActive, active) }
    func end() { active -= 1 }
}

private struct ProbedStaircaseExecutor: PromptExecuting {
    let descriptor = StaircaseExecutor().descriptor
    let probe: StaircaseConcurrencyProbe

    func execute(prompt: PromptVersion, settings: GenerationSettings) async throws -> PromptExecution {
        await probe.begin()
        do {
            try await Task.sleep(for: .milliseconds(5))
            await probe.end()
            return try PromptExecution(
                promptVersionID: prompt.id,
                engine: descriptor.reference,
                settings: settings,
                response: "OK",
                tokens: ExecutionTokenUsage(input: TokenMeasurement(count: 1, accuracy: .exact)),
                timing: ExecutionTiming(generation: .milliseconds(5))
            )
        } catch {
            await probe.end()
            throw error
        }
    }
}

private struct StaircaseExecutor: PromptExecuting {
    let descriptor = EngineDescriptor(
        reference: EngineReference(id: "test"),
        name: "Test",
        kind: .mlxLocal,
        state: .available,
        contextWindow: TokenMeasurement(count: 4_096, accuracy: .exact),
        dataDestination: .device,
        capabilities: EngineCapabilities(reasoning: false, images: false, structuredOutput: false),
        recommendedFormats: [.plainText]
    )
    let delays: [String: Int]
    let failedPrompt: String?

    init(delays: [String: Int] = [:], failedPrompt: String? = nil) {
        self.delays = delays
        self.failedPrompt = failedPrompt
    }

    func execute(prompt: PromptVersion, settings: GenerationSettings) async throws -> PromptExecution {
        if let delay = delays[prompt.content] { try await Task.sleep(for: .milliseconds(delay)) }
        try Task.checkCancellation()
        if prompt.content == failedPrompt { throw DiagnosticError.operationFailed("Échec simulé") }
        return try PromptExecution(
            promptVersionID: prompt.id,
            engine: descriptor.reference,
            settings: settings,
            response: "Réponse \(prompt.revision)",
            tokens: ExecutionTokenUsage(input: TokenMeasurement(count: prompt.content.count, accuracy: .exact)),
            timing: ExecutionTiming(generation: .milliseconds(1))
        )
    }
}
