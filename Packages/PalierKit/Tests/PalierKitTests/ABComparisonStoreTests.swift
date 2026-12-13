import Foundation
import Testing
@testable import PalierKit

@Suite("Comparaison A/B")
@MainActor
struct ABComparisonStoreTests {
    @Test("N tirages produisent des paires A puis B avec les mêmes réglages")
    func pairedDraws() async {
        let recorder = ABRecorder()
        let store = ABComparisonStore(executors: [ABExecutor(recorder: recorder)])
        store.drawCount = 3
        store.temperature = 0.7
        await store.run()
        #expect(store.results.map { "\($0.draw)\($0.side.rawValue)" } == ["1A", "1B", "2A", "2B", "3A", "3B"])
        #expect(await recorder.maximumActive == 1)
        #expect(await recorder.temperatures == Array(repeating: 0.7, count: 6))
    }

    @Test("Une technique du catalogue est visible puis révocable")
    func appliesCatalogTechnique() throws {
        let catalog = try PromptTechniqueCatalogLoader().loadBundled()
        let store = ABComparisonStore(executors: [ABExecutor(recorder: ABRecorder())], techniques: catalog.techniques)
        let original = store.promptB
        store.applyTechnique("few-shot")
        #expect(store.appliedTechniqueID == "few-shot")
        #expect(store.promptB == catalog.technique(id: "few-shot")?.apres)
        store.revokeTechnique()
        #expect(store.promptB == original)
        #expect(store.appliedTechniqueID == nil)
    }

    @Test("Le courriel exact est injecté sans normalisation cachée")
    func injectsExactEmail() async {
        let recorder = ABRecorder()
        let store = ABComparisonStore(executors: [ABExecutor(recorder: recorder)])
        store.drawCount = 1
        store.selectEmail(3)
        await store.run()
        #expect(await recorder.prompts.allSatisfy { $0.contains(store.emails[3]) })
    }

    @Test("Un échec d’un côté ne supprime pas l’autre résultat")
    func partialFailure() async {
        let store = ABComparisonStore(executors: [ABExecutor(recorder: ABRecorder(), failedCall: 2)])
        store.drawCount = 1
        await store.run()
        #expect(store.results.count == 2)
        #expect({ if case .success = store.results[0].outcome { true } else { false } }())
        #expect({ if case .failure = store.results[1].outcome { true } else { false } }())
    }

    @Test("Un préremplissage Miroir n’ajoute pas le courriel D10")
    func mirrorPrefillDisablesEmailInjection() async {
        let recorder = ABRecorder()
        let store = ABComparisonStore(executors: [ABExecutor(recorder: recorder)])
        store.drawCount = 1
        store.apply(.init(promptA: "Question A", promptB: "Question B", source: "Vue Miroir"))
        await store.run()

        #expect(await recorder.prompts == ["Question A", "Question B"])
        #expect(!store.includesD10Email)
        #expect(store.prefillSource == "Vue Miroir")
    }
}

private actor ABRecorder {
    private var active = 0
    private var calls = 0
    private(set) var maximumActive = 0
    private(set) var prompts: [String] = []
    private(set) var temperatures: [Double?] = []
    func begin(prompt: String, temperature: Double?) -> Int {
        active += 1; calls += 1; maximumActive = max(maximumActive, active)
        prompts.append(prompt); temperatures.append(temperature)
        return calls
    }
    func end() { active -= 1 }
}

private struct ABExecutor: PromptExecuting {
    let recorder: ABRecorder
    var failedCall: Int?
    let descriptor = EngineDescriptor(
        reference: EngineReference(id: "ab-test"), name: "Test", kind: .mlxLocal, state: .available,
        contextWindow: TokenMeasurement(count: 4_096, accuracy: .exact), dataDestination: .device,
        capabilities: EngineCapabilities(reasoning: false, images: false, structuredOutput: false), recommendedFormats: [.plainText]
    )
    init(recorder: ABRecorder, failedCall: Int? = nil) { self.recorder = recorder; self.failedCall = failedCall }
    func execute(prompt: PromptVersion, settings: GenerationSettings) async throws -> PromptExecution {
        let call = await recorder.begin(prompt: prompt.content, temperature: settings.temperature)
        await recorder.end()
        if call == failedCall { throw DiagnosticError.operationFailed("échec simulé") }
        return try PromptExecution(
            promptVersionID: prompt.id, engine: descriptor.reference, settings: settings, response: "Réponse \(call)",
            tokens: ExecutionTokenUsage(input: TokenMeasurement(count: 1, accuracy: .exact)), timing: ExecutionTiming(generation: .milliseconds(1))
        )
    }
}
