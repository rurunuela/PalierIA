import Foundation
import FoundationModels
import Testing
@testable import PalierKit

private func quantizationTestProfile(
    id: String,
    bits: Int,
    architecture: String = "TestArchitecture",
    contextLength: Int = 4_096
) -> MLXModelProfile {
    MLXModelProfile(
        name: "Test \(bits) bits",
        metadata: MLXModelMetadata(
            modelID: id,
            revision: "revision",
            architecture: architecture,
            contextLength: contextLength,
            parameterCount: 1_000,
            quantizationBits: bits,
            quantizationGroupSize: 64,
            vocabularySize: 32_000,
            approximateDownloadBytes: Int64(bits * 100),
            primaryLanguage: "Français",
            license: "Test"
        ),
        recommendedUse: "Test",
        limitations: "Test",
        supportsChatTemplate: true
    )
}

@Test func quantizationPairAcceptsSameModelFamilyAndComputesCumulativeSize() throws {
    let pair = try QuantizationModelPair(
        lowerPrecision: quantizationTestProfile(id: "model-4", bits: 4),
        higherPrecision: quantizationTestProfile(id: "model-8", bits: 8)
    )

    #expect(pair.models.map(\.metadata.quantizationBits) == [4, 8])
    #expect(pair.cumulativeDownloadBytes == 1_200)
}

@Test func quantizationPairRejectsDifferentArchitectures() {
    #expect(throws: QuantizationLabError.incompatibleModels) {
        try QuantizationModelPair(
            lowerPrecision: quantizationTestProfile(id: "model-4", bits: 4),
            higherPrecision: quantizationTestProfile(id: "model-8", bits: 8, architecture: "Other")
        )
    }
}

@Test func quantizationPairRejectsReversedPrecision() {
    #expect(throws: QuantizationLabError.invalidPrecisionOrder) {
        try QuantizationModelPair(
            lowerPrecision: quantizationTestProfile(id: "model-8", bits: 8),
            higherPrecision: quantizationTestProfile(id: "model-4", bits: 4)
        )
    }
}

@Test func ministralQuantizationPairIsPinnedAndCompatible() throws {
    let pair = try QuantizationModelPair.ministralInstruct

    #expect(pair.lowerPrecision.metadata.quantizationBits == 4)
    #expect(pair.higherPrecision.metadata.quantizationBits == 8)
    #expect(pair.higherPrecision.metadata.revision.count == 40)
    #expect(pair.higherPrecision.metadata.weightFileSize == 4_468_021_687)
    #expect(pair.higherPrecision.metadata.weightSHA256?.count == 64)
}

@Test(arguments: [
    (PrivateCloudComputeState.requiresMacOS27, "macOS 27"),
    (.available, "prêt"),
    (.deviceNotEligible, "ne permet pas"),
    (.systemNotReady, "pas encore prêt"),
    (.unavailable, "raison non reconnue")
])
func privateCloudComputeStatesHaveActionableFrenchMessages(
    state: PrivateCloudComputeState,
    expected: String
) {
    let status = PrivateCloudComputeStatus(state: state)
    #expect(status.message.contains(expected))
    #expect(status.isAvailable == (state == .available))
}

@Test func macOSBefore27DoesNotInstantiatePrivateCloudCompute() {
    if #available(macOS 27.0, *) {
        return
    }
    #expect(PrivateCloudComputeDiagnostic.status().state == .requiresMacOS27)
}

@Test(arguments: [
    (SystemLanguageModel.Availability.unavailable(.appleIntelligenceNotEnabled), "désactivé"),
    (.unavailable(.modelNotReady), "téléchargé"),
    (.unavailable(.deviceNotEligible), "compatible"),
    (.available, "prêt")
])
func appleAvailabilityHasActionableFrenchMessage(
    availability: SystemLanguageModel.Availability, expected: String
) {
    #expect(AppleDiagnostic.availabilityMessage(for: availability).contains(expected))
}

@Test(arguments: [
    URLError.Code.notConnectedToInternet,
    .networkConnectionLost,
    .cannotFindHost,
    .timedOut
])
func mlxNetworkFailuresAreExplainedInFrench(code: URLError.Code) {
    #expect(DiagnosticError.message(for: URLError(code)).contains("Connexion réseau indisponible"))
}

@Test func nestedDownloadNetworkErrorIsRecognized() {
    let error = NSError(
        domain: "Download", code: 1,
        userInfo: [NSUnderlyingErrorKey: URLError(.notConnectedToInternet)]
    )
    #expect(DiagnosticError.message(for: error).contains("Connexion réseau indisponible"))
}

@Test func missingMistralEmbeddingHasActionableRecovery() {
    let error = NSError(
        domain: "MLX", code: 1,
        userInfo: [NSLocalizedDescriptionKey: "embed_token_weight not found"]
    )
    let message = DiagnosticError.message(for: error)
    #expect(message.contains("Purgez"))
    #expect(message.contains("téléchargez"))
}

@Test func emptyModelResponseCannotBeReportedAsSuccess() {
    #expect(throws: DiagnosticError.emptyResponse) {
        try DiagnosticResult(response: " \n ", promptTokens: 3, duration: .zero)
    }
}

@Test func diagnosticResultKeepsExactTokenCounts() throws {
    let result = try DiagnosticResult(
        response: " Bonjour ! ", promptTokens: 17,
        generatedTokens: 4, duration: .milliseconds(1250)
    )
    #expect(result.response == "Bonjour !")
    #expect(result.promptTokens == TokenMeasurement(count: 17, accuracy: .exact))
    #expect(result.generatedTokens == TokenMeasurement(count: 4, accuracy: .exact))
    #expect(DiagnosticFormatting.duration(result.duration) == "1,25 s")
    #expect(DiagnosticFormatting.downloadSize(79_000_000) == "79 Mo")
}

@Test func resourceHealthUsesOnlyObservableWarningSignals() {
    #expect(resourceSnapshot().health == .normal)
    #expect(resourceSnapshot(thermal: .fair, lowPower: true, pressure: .warning).health == .vigilance)
    #expect(resourceSnapshot(thermal: .serious, pressure: .critical).health == .degraded)
}

@Test func mlxThroughputUsesExactGeneratedTokensAndDuration() throws {
    let result = try DiagnosticResult(
        response: "OK", promptTokens: 2, generatedTokens: 20, duration: .seconds(2)
    )
    #expect(result.generatedTokensPerSecond == 10)
    #expect(ResourceFormatting.tokensPerSecond(10).contains("10"))
}

@Test func cancellationIsNotPresentedAsNetworkFailure() {
    #expect(DiagnosticError.message(for: CancellationError()).contains("annulé"))
    #expect(DiagnosticError.message(for: URLError(.cancelled)).contains("annulé"))
}

@Test func onlyActiveProbeStatesBlockAnotherTest() throws {
    let result = try DiagnosticResult(response: "Hello", promptTokens: 2, duration: .zero)
    #expect(ProbeState.downloading(0.5).isRunning)
    #expect(ProbeState.loading(0.5).isRunning)
    #expect(ProbeState.generating.isRunning)
    #expect(!ProbeState.idle.isRunning)
    #expect(!ProbeState.success(result).isRunning)
    #expect(!ProbeState.failure("Erreur").isRunning)
}

@MainActor
@Test func initialStoreDoesNotReadTheAppleModelOrStartDownloads() {
    let store = DiagnosticStore()
    #expect(store.appleStatus == nil)
    #expect(store.privateCloudComputeStatus == nil)
    #expect(store.appleState == .idle)
    #expect(store.mlxState == .idle)
    #expect(!store.canTestApple)
    #expect(store.canTestMLX)
    #expect(store.requiresMLXDownloadConfirmation)
    #expect(!store.machine.macOSVersion.isEmpty)
    #expect(!store.machine.chip.isEmpty)
}

private struct StubMachineProvider: MachineDiagnosticProviding {
    let value = MachineDiagnostic(macOSVersion: "26.0.0", chip: "Test Chip", memoryGB: 32)

    func current() -> MachineDiagnostic { value }
}

private struct StubAppleProvider: AppleDiagnosticProviding {
    let currentStatus: AppleModelStatus
    let result: Result<DiagnosticResult, DiagnosticError>

    func status() -> AppleModelStatus { currentStatus }
    func run() async throws -> DiagnosticResult { try result.get() }
}

private struct StubPrivateCloudProvider: PrivateCloudComputeDiagnosticProviding {
    let currentStatus: PrivateCloudComputeStatus

    func status() -> PrivateCloudComputeStatus { currentStatus }
}

private struct StubMLXProvider: MLXDiagnosticProviding {
    let result: Result<DiagnosticResult, DiagnosticError>

    func run(
        model: MLXModelProfile,
        progress: @escaping @Sendable (Double) -> Void,
        ready: @escaping @MainActor @Sendable () -> Void
    ) async throws -> DiagnosticResult {
        progress(0.5)
        await ready()
        return try result.get()
    }

    func unload() async {}
}

private struct WaitingMLXProvider: MLXDiagnosticProviding {
    func run(
        model: MLXModelProfile,
        progress: @escaping @Sendable (Double) -> Void,
        ready: @escaping @MainActor @Sendable () -> Void
    ) async throws -> DiagnosticResult {
        progress(0.25)
        try await Task.sleep(for: .seconds(30))
        throw DiagnosticError.operationFailed("Le test aurait dû être annulé.")
    }

    func unload() async {}
}

private func resourceSnapshot(
    thermal: ThermalLevel = .nominal,
    lowPower: Bool = false,
    processMemory: UInt64 = 100_000_000,
    pressure: MemoryPressureLevel = .normal
) -> ResourceSnapshot {
    ResourceSnapshot(
        timestamp: Date(timeIntervalSince1970: 1),
        thermalLevel: thermal,
        lowPowerModeEnabled: lowPower,
        processorCount: 8,
        activeProcessorCount: 8,
        physicalMemoryBytes: 16_000_000_000,
        processMemoryBytes: processMemory,
        processCPUPercent: 25,
        memoryPressure: pressure
    )
}

private final class SequenceResourceMonitor: ResourceMonitoring, @unchecked Sendable {
    private let lock = NSLock()
    private let snapshots: [ResourceSnapshot]
    private var index = 0

    init(_ snapshots: [ResourceSnapshot]) {
        self.snapshots = snapshots
    }

    func sample() -> ResourceSnapshot {
        lock.withLock {
            let snapshot = snapshots[min(index, snapshots.count - 1)]
            index += 1
            return snapshot
        }
    }
}

@MainActor
private func testStore(
    appleResult: Result<DiagnosticResult, DiagnosticError>,
    mlxResult: Result<DiagnosticResult, DiagnosticError>
) -> DiagnosticStore {
    let appleStatus = AppleModelStatus(
        isAvailable: true,
        message: "Disponible",
        contextSize: 4_096,
        languages: ["français"],
        supportsFrench: true
    )
    return DiagnosticStore(
        machine: StubMachineProvider(),
        apple: StubAppleProvider(currentStatus: appleStatus, result: appleResult),
        privateCloudCompute: StubPrivateCloudProvider(
            currentStatus: PrivateCloudComputeStatus(state: .requiresMacOS27)
        ),
        mlx: StubMLXProvider(result: mlxResult)
    )
}

@MainActor
private func waitUntilFinished(_ store: DiagnosticStore) async {
    for _ in 0..<100 where store.isBusy {
        await Task.yield()
    }
}

@MainActor
@Test func refreshUsesInjectedDiagnosticProviders() throws {
    let result = try DiagnosticResult(response: "OK", promptTokens: 1, duration: .zero)
    let store = testStore(appleResult: .success(result), mlxResult: .success(result))

    store.refresh()

    #expect(store.machine.chip == "Test Chip")
    #expect(store.appleStatus?.isAvailable == true)
    #expect(store.privateCloudComputeStatus?.state == .requiresMacOS27)
}

@MainActor
@Test func appleProbeIsOrchestratedThroughInjectedProvider() async throws {
    let result = try DiagnosticResult(response: "Bonjour", promptTokens: 2, duration: .milliseconds(10))
    let store = testStore(appleResult: .success(result), mlxResult: .success(result))
    store.refresh()

    store.startAppleTest()
    await waitUntilFinished(store)

    #expect(store.appleState == .success(result))
    #expect(!store.isBusy)
}

@MainActor
@Test func mlxProbeFailureIsPresentedWithoutRealDownload() async throws {
    let result = try DiagnosticResult(response: "OK", promptTokens: 1, duration: .zero)
    let store = testStore(
        appleResult: .success(result),
        mlxResult: .failure(.networkUnavailable)
    )

    store.startMLXTest()
    await waitUntilFinished(store)

    guard case .failure(let message) = store.mlxState else {
        Issue.record("Le store devait publier un échec MLX.")
        return
    }
    #expect(message.contains("Connexion réseau indisponible"))
    #expect(!store.isBusy)
}

@MainActor
@Test func cancellingMLXProbePublishesCancellation() async throws {
    let result = try DiagnosticResult(response: "OK", promptTokens: 1, duration: .zero)
    let status = AppleModelStatus(
        isAvailable: true,
        message: "Disponible",
        contextSize: 4_096,
        languages: ["français"],
        supportsFrench: true
    )
    let store = DiagnosticStore(
        machine: StubMachineProvider(),
        apple: StubAppleProvider(currentStatus: status, result: .success(result)),
        privateCloudCompute: StubPrivateCloudProvider(
            currentStatus: PrivateCloudComputeStatus(state: .requiresMacOS27)
        ),
        mlx: WaitingMLXProvider()
    )

    store.startMLXTest()
    store.cancelTest()
    await waitUntilFinished(store)

    guard case .failure(let message) = store.mlxState else {
        Issue.record("Le store devait publier l’annulation MLX.")
        return
    }
    #expect(message.contains("annulé"))
}

private final class MemoryModelSelection: MLXModelSelectionPersisting, @unchecked Sendable {
    private let lock = NSLock()
    private var value: String?

    init(_ value: String? = nil) {
        self.value = value
    }

    func selectedModelID() -> String? {
        lock.withLock { value }
    }

    func saveSelectedModelID(_ id: String) {
        lock.withLock { value = id }
    }
}

private struct StubMetadataProvider: MLXMetadataProviding {
    func report(for model: MLXModelProfile) -> MLXMetadataReport {
        MLXMetadataReport(expected: model.metadata, localState: .notCached)
    }
}

private actor RecordingMLXProvider: MLXDiagnosticProviding {
    private(set) var runModelIDs: [String] = []
    private(set) var unloadCount = 0

    func run(
        model: MLXModelProfile,
        progress: @escaping @Sendable (Double) -> Void,
        ready: @escaping @MainActor @Sendable () -> Void
    ) async throws -> DiagnosticResult {
        runModelIDs.append(model.id)
        progress(1)
        await ready()
        return try DiagnosticResult(
            response: "Hello",
            promptTokens: 3,
            generatedTokens: 2,
            duration: .milliseconds(20),
            model: DiagnosticModelReference(id: model.id, revision: model.metadata.revision)
        )
    }

    func unload() {
        unloadCount += 1
    }
}

@MainActor
@Test func modelSelectionPersistsAndUnloadsPreviousContainer() async throws {
    let models = MLXModelCatalog.models
    let persistence = MemoryModelSelection(models[0].id)
    let mlx = RecordingMLXProvider()
    let result = try DiagnosticResult(response: "OK", promptTokens: 1, duration: .zero)
    let appleStatus = AppleModelStatus(
        isAvailable: true,
        message: "Disponible",
        contextSize: 4_096,
        languages: ["français"],
        supportsFrench: true
    )
    let store = DiagnosticStore(
        machine: StubMachineProvider(),
        apple: StubAppleProvider(currentStatus: appleStatus, result: .success(result)),
        privateCloudCompute: StubPrivateCloudProvider(
            currentStatus: PrivateCloudComputeStatus(state: .requiresMacOS27)
        ),
        mlx: mlx,
        mlxMetadataProvider: StubMetadataProvider(),
        mlxSelection: persistence,
        mlxModels: models
    )

    await store.selectMLXModel(id: models[1].id)

    #expect(store.selectedMLXModel.id == models[1].id)
    #expect(persistence.selectedModelID() == models[1].id)
    #expect(await mlx.unloadCount == 1)
    #expect(store.mlxMetadata.expected.modelID == models[1].id)
}

@MainActor
@Test func diagnosticCatalogRemovesDuplicateModelIdentifiers() throws {
    let model = try #require(MLXModelCatalog.models.first)
    let result = try DiagnosticResult(response: "OK", promptTokens: 1, duration: .zero)
    let store = DiagnosticStore(
        machine: StubMachineProvider(),
        apple: StubAppleProvider(
            currentStatus: AppleModelStatus(
                isAvailable: true,
                message: "Disponible",
                contextSize: 4_096,
                languages: ["français"],
                supportsFrench: true
            ),
            result: .success(result)
        ),
        privateCloudCompute: StubPrivateCloudProvider(
            currentStatus: PrivateCloudComputeStatus(state: .requiresMacOS27)
        ),
        mlx: RecordingMLXProvider(),
        mlxMetadataProvider: StubMetadataProvider(),
        mlxSelection: MemoryModelSelection(model.id),
        mlxModels: [model, model]
    )

    #expect(store.mlxModels.map(\.id) == [model.id])
    #expect(store.mlxCatalogReports.count == 1)
}

@MainActor
@Test func selectedModelAndRevisionAreRecordedByExecution() async throws {
    let models = MLXModelCatalog.models
    let persistence = MemoryModelSelection(models[1].id)
    let mlx = RecordingMLXProvider()
    let result = try DiagnosticResult(response: "OK", promptTokens: 1, duration: .zero)
    let appleStatus = AppleModelStatus(
        isAvailable: true,
        message: "Disponible",
        contextSize: 4_096,
        languages: ["français"],
        supportsFrench: true
    )
    let store = DiagnosticStore(
        machine: StubMachineProvider(),
        apple: StubAppleProvider(currentStatus: appleStatus, result: .success(result)),
        privateCloudCompute: StubPrivateCloudProvider(
            currentStatus: PrivateCloudComputeStatus(state: .requiresMacOS27)
        ),
        mlx: mlx,
        mlxMetadataProvider: StubMetadataProvider(),
        mlxSelection: persistence,
        mlxModels: models
    )

    store.startMLXTest()
    await waitUntilFinished(store)

    #expect(await mlx.runModelIDs == [models[1].id])
    guard case .success(let execution) = store.mlxState else {
        Issue.record("L’exécution MLX devait réussir.")
        return
    }
    #expect(execution.model?.id == models[1].id)
    #expect(execution.model?.revision == models[1].metadata.revision)
    #expect(store.loadedMLXModelID == models[1].id)
}

@MainActor
@Test func mlxExecutionCapturesResourceSnapshotsAndThermalDegradation() async throws {
    let initial = resourceSnapshot()
    let start = resourceSnapshot(processMemory: 150_000_000)
    let end = resourceSnapshot(thermal: .serious, processMemory: 300_000_000)
    let monitor = SequenceResourceMonitor([initial, start, end])
    let mlx = RecordingMLXProvider()
    let result = try DiagnosticResult(response: "OK", promptTokens: 1, duration: .zero)
    let appleStatus = AppleModelStatus(
        isAvailable: true, message: "Disponible", contextSize: 4_096,
        languages: ["français"], supportsFrench: true
    )
    let store = DiagnosticStore(
        machine: StubMachineProvider(),
        apple: StubAppleProvider(currentStatus: appleStatus, result: .success(result)),
        privateCloudCompute: StubPrivateCloudProvider(
            currentStatus: PrivateCloudComputeStatus(state: .requiresMacOS27)
        ),
        mlx: mlx,
        mlxMetadataProvider: StubMetadataProvider(),
        mlxSelection: MemoryModelSelection(),
        resourceMonitor: monitor
    )

    store.startMLXTest()
    await waitUntilFinished(store)

    #expect(store.mlxResourceStart == start)
    #expect(store.mlxResourceEnd == end)
    #expect(store.thermalConditionWorsenedDuringLastMLXTest)
    guard case .success(let execution) = store.mlxState else {
        Issue.record("L’exécution MLX devait réussir.")
        return
    }
    #expect(execution.generatedTokensPerSecond == 100)
}

@Test func modelFitAssessmentUsesDocumentedMemoryThresholds() {
    let model = quantizationTestProfile(id: "fit-model", bits: 4)

    #expect(ModelFitAssessment(model: model, physicalMemoryBytes: 1_000).verdict == .shouldFit)
    #expect(ModelFitAssessment(model: model, physicalMemoryBytes: 800).verdict == .tight)
    #expect(ModelFitAssessment(model: model, physicalMemoryBytes: 500).verdict == .unlikely)
}

@Test func benchmarkRecordsRequireIdenticalProtocolModelAndRevisionToCompare() {
    let protocolDefinition = LocalBenchmarkProtocol()
    let first = LocalBenchmarkRecord(
        protocolDefinition: protocolDefinition,
        modelID: "model",
        modelRevision: "revision-a",
        inputTokens: 10,
        outputTokens: 20,
        timeToFirstTokenSeconds: 0.1,
        generationSeconds: 1,
        tokensPerSecond: 20,
        peakMemoryBytes: 100,
        initialThermalLevel: .nominal,
        finalThermalLevel: .fair
    )
    let same = LocalBenchmarkRecord(
        protocolDefinition: protocolDefinition,
        modelID: "model",
        modelRevision: "revision-a",
        inputTokens: 10,
        outputTokens: 20,
        timeToFirstTokenSeconds: 0.2,
        generationSeconds: 2,
        tokensPerSecond: 10,
        peakMemoryBytes: 120,
        initialThermalLevel: .nominal,
        finalThermalLevel: .nominal
    )
    let changedRevision = LocalBenchmarkRecord(
        protocolDefinition: protocolDefinition,
        modelID: "model",
        modelRevision: "revision-b",
        inputTokens: 10,
        outputTokens: 20,
        timeToFirstTokenSeconds: 0.2,
        generationSeconds: 2,
        tokensPerSecond: 10,
        peakMemoryBytes: 120,
        initialThermalLevel: .nominal,
        finalThermalLevel: .nominal
    )

    #expect(first.isComparable(to: same))
    #expect(!first.isComparable(to: changedRevision))
}

@Test func benchmarkHistoryPersistsSchemaAndCanBeEntirelyCleared() throws {
    let suite = "MacCapabilityLabTests-\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let persistence = UserDefaultsLocalBenchmarkHistory(defaults: defaults, key: "history")
    let record = LocalBenchmarkRecord(
        protocolDefinition: LocalBenchmarkProtocol(),
        modelID: "model",
        modelRevision: "revision",
        inputTokens: 1,
        outputTokens: 1,
        timeToFirstTokenSeconds: nil,
        generationSeconds: 1,
        tokensPerSecond: 1,
        peakMemoryBytes: nil,
        initialThermalLevel: .nominal,
        finalThermalLevel: .nominal
    )

    persistence.save(LocalBenchmarkHistory(records: [record]))
    #expect(persistence.load().schemaVersion == LocalBenchmarkHistory.currentSchemaVersion)
    #expect(persistence.load().records == [record])

    persistence.clear()
    #expect(persistence.load().records.isEmpty)
}

@MainActor
@Test func benchmarkWithNoInstalledModelsCannotRunOrTriggerDownload() async {
    let persistence = InMemoryBenchmarkHistory()
    let store = MacCapabilityLabStore(
        machine: MachineDiagnostic(macOSVersion: "26.4", chip: "Test", memoryGB: 16),
        physicalMemoryBytes: 16_000_000_000,
        models: [quantizationTestProfile(id: "absent", bits: 4)],
        installedModels: [],
        executors: [],
        persistence: persistence
    )

    #expect(!store.canRun)
    await store.runInstalledModels()
    #expect(store.history.records.isEmpty)
}

private final class InMemoryBenchmarkHistory: LocalBenchmarkHistoryPersisting, @unchecked Sendable {
    private let lock = NSLock()
    private var value = LocalBenchmarkHistory()

    func load() -> LocalBenchmarkHistory { lock.withLock { value } }
    func save(_ history: LocalBenchmarkHistory) { lock.withLock { value = history } }
    func clear() { lock.withLock { value = LocalBenchmarkHistory() } }
}

@MainActor
@Test func underHoodRecommendsRawInputForBaseAndChatTemplateForInstruct() throws {
    let base = try #require(MLXModelCatalog.models.first { $0.name == "Ministral 3 3B Base" })
    let instruct = try #require(MLXModelCatalog.models.first { $0.name == "Ministral 3 3B Instruct" })

    #expect(!UnderHoodLabStore.recommendsChatTemplate(for: base))
    #expect(UnderHoodLabStore.recommendsChatTemplate(for: instruct))

    let store = UnderHoodLabStore(models: [base, instruct])
    #expect(!store.applyChatTemplate)
    store.selectModel(id: instruct.id)
    #expect(store.applyChatTemplate)
    #expect(store.inputDetails == nil)
}
