import Foundation
import Observation

@MainActor
@Observable
public final class DiagnosticStore {
    public let machine: MachineDiagnostic
    public private(set) var appleStatus: AppleModelStatus?
    public private(set) var privateCloudComputeStatus: PrivateCloudComputeStatus?
    public private(set) var appleState: ProbeState = .idle
    public private(set) var mlxState: ProbeState = .idle
    public private(set) var mlxMetadata: MLXMetadataReport
    public let mlxModels: [MLXModelProfile]
    public private(set) var selectedMLXModel: MLXModelProfile
    public private(set) var loadedMLXModelID: String?
    public private(set) var mlxCatalogReports: [MLXMetadataReport]
    public private(set) var mlxStorageReports: [String: MLXModelCache.StorageReport]
    public private(set) var isSwitchingMLXModel = false
    public private(set) var resourceSnapshot: ResourceSnapshot
    public private(set) var mlxResourceStart: ResourceSnapshot?
    public private(set) var mlxResourceEnd: ResourceSnapshot?
    public private(set) var cacheOperationError: String?
    public private(set) var cacheOperationMessage: String?

    @ObservationIgnored private let apple: any AppleDiagnosticProviding
    @ObservationIgnored private let privateCloudCompute: any PrivateCloudComputeDiagnosticProviding
    @ObservationIgnored private let mlx: any MLXDiagnosticProviding
    @ObservationIgnored private let mlxMetadataProvider: any MLXMetadataProviding
    @ObservationIgnored private let mlxSelection: any MLXModelSelectionPersisting
    @ObservationIgnored private let resourceMonitor: any ResourceMonitoring
    @ObservationIgnored private var activeTask: Task<Void, Never>?

    public convenience init() {
        self.init(
            machine: LiveMachineDiagnosticProvider(),
            apple: LiveAppleDiagnosticProvider(),
            privateCloudCompute: LivePrivateCloudComputeDiagnosticProvider(),
            mlx: MLXDiagnostic(),
            mlxMetadataProvider: LiveMLXMetadataProvider(),
            mlxSelection: UserDefaultsMLXModelSelection(),
            resourceMonitor: LiveResourceMonitor()
        )
    }

    public init(
        machine: any MachineDiagnosticProviding,
        apple: any AppleDiagnosticProviding,
        privateCloudCompute: any PrivateCloudComputeDiagnosticProviding,
        mlx: any MLXDiagnosticProviding,
        mlxMetadataProvider: any MLXMetadataProviding = LiveMLXMetadataProvider(),
        mlxSelection: any MLXModelSelectionPersisting = UserDefaultsMLXModelSelection(),
        mlxModels: [MLXModelProfile] = MLXModelCatalog.models,
        resourceMonitor: any ResourceMonitoring = LiveResourceMonitor()
    ) {
        let sourceModels = mlxModels.isEmpty ? MLXModelCatalog.models : mlxModels
        var knownModelIDs: Set<String> = []
        let models = sourceModels.filter { knownModelIDs.insert($0.id).inserted }
        let selected = models.first { $0.id == mlxSelection.selectedModelID() } ?? models[0]
        let reports = models.map { mlxMetadataProvider.report(for: $0) }
        self.machine = machine.current()
        self.apple = apple
        self.privateCloudCompute = privateCloudCompute
        self.mlx = mlx
        self.mlxMetadataProvider = mlxMetadataProvider
        self.mlxSelection = mlxSelection
        self.resourceMonitor = resourceMonitor
        self.mlxModels = models
        self.selectedMLXModel = selected
        self.mlxCatalogReports = reports
        self.mlxStorageReports = Dictionary(uniqueKeysWithValues: models.map {
            ($0.id, MLXModelCache.storageReport(model: $0))
        })
        self.mlxMetadata = reports.first { $0.expected.modelID == selected.id }
            ?? mlxMetadataProvider.report(for: selected)
        self.resourceSnapshot = resourceMonitor.sample()
    }

    public var isBusy: Bool {
        appleState.isRunning || mlxState.isRunning || isSwitchingMLXModel
    }

    public var canTestApple: Bool {
        appleStatus?.isAvailable == true && !isBusy
    }

    public var canTestMLX: Bool {
        !isBusy
    }

    public var requiresMLXDownloadConfirmation: Bool {
        !mlxMetadata.localState.isInstalled
    }

    public func refresh() {
        appleStatus = apple.status()
        privateCloudComputeStatus = privateCloudCompute.status()
        refreshMLXMetadata()
        refreshMLXStorage()
    }

    public func startAppleTest() {
        guard canTestApple else { return }
        appleState = .generating
        activeTask = Task { [weak self] in
            guard let self else { return }
            do {
                let result = try await self.apple.run()
                self.appleState = .success(result)
            } catch {
                self.appleState = .failure(DiagnosticError.message(for: error))
            }
            self.refresh()
            self.activeTask = nil
        }
    }

    public func startMLXTest() {
        guard canTestMLX else { return }
        let selectedModel = selectedMLXModel
        cacheOperationError = nil
        cacheOperationMessage = nil
        mlxResourceStart = resourceMonitor.sample()
        mlxResourceEnd = nil
        let isInstalled = report(for: selectedModel)?.localState.isInstalled == true
        mlxState = isInstalled ? .loading(0) : .downloading(0)
        activeTask = Task { [weak self] in
            guard let self else { return }
            do {
                let result = try await self.mlx.run(
                    model: selectedModel,
                    progress: { [weak self] fraction in
                        Task { @MainActor in
                            guard let self else { return }
                            switch self.mlxState {
                            case .downloading:
                                self.mlxState = .downloading(fraction)
                            case .loading:
                                self.mlxState = .loading(fraction)
                            default:
                                return
                            }
                        }
                    },
                    ready: { [weak self] in
                        self?.mlxState = .generating
                    }
                )
                self.mlxState = .success(result)
                self.loadedMLXModelID = selectedModel.id
            } catch {
                let message = DiagnosticError.message(for: error)
                self.mlxState = .failure(message)
                self.cacheOperationError = "Échec du téléchargement de \(selectedModel.name) : \(message)"
            }
            self.refreshMLXMetadata()
            self.refreshMLXStorage()
            self.mlxResourceEnd = self.resourceMonitor.sample()
            self.activeTask = nil
        }
    }

    public func startMLXTest(modelID: String) async {
        guard let model = mlxModels.first(where: { $0.id == modelID }),
              report(for: model)?.localState.isInstalled == true else { return }
        if selectedMLXModel.id != modelID {
            await selectMLXModel(id: modelID)
        }
        startMLXTest()
    }

    public func downloadAndTest(modelID: String) async {
        guard mlxModels.contains(where: { $0.id == modelID }) else { return }
        if selectedMLXModel.id != modelID {
            await selectMLXModel(id: modelID)
        }
        startMLXTest()
    }

    public func purgeMLXModel(id: String) async {
        guard !isBusy, let model = mlxModels.first(where: { $0.id == id }) else { return }
        cacheOperationError = nil
        cacheOperationMessage = nil
        if loadedMLXModelID == id {
            await mlx.unload()
            loadedMLXModelID = nil
        }
        do {
            let freedBytes = try await Task.detached { try MLXModelCache.purge(model: model) }.value
            cacheOperationMessage = "\(model.name) supprimé · \(ByteCountFormatter.string(fromByteCount: freedBytes, countStyle: .file)) libérés."
            if selectedMLXModel.id == id {
                mlxState = .idle
            }
        } catch {
            cacheOperationError = "Impossible de purger \(model.name) : \(error.localizedDescription)"
        }
        refreshMLXMetadata()
        refreshMLXStorage()
    }

    public func monitorResources() async {
        while !Task.isCancelled {
            resourceSnapshot = resourceMonitor.sample()
            do {
                try await Task.sleep(for: isBusy ? .seconds(2) : .seconds(5))
            } catch {
                return
            }
        }
    }

    public var thermalConditionWorsenedDuringLastMLXTest: Bool {
        guard let start = mlxResourceStart, let end = mlxResourceEnd else { return false }
        return end.thermalLevel > start.thermalLevel || end.thermalLevel >= .serious
    }

    public func selectMLXModel(id: String) async {
        guard !isBusy,
              let model = mlxModels.first(where: { $0.id == id }),
              model.id != selectedMLXModel.id else { return }
        isSwitchingMLXModel = true
        await mlx.unload()
        loadedMLXModelID = nil
        selectedMLXModel = model
        mlxSelection.saveSelectedModelID(model.id)
        mlxState = .idle
        refreshMLXMetadata()
        isSwitchingMLXModel = false
    }

    public func report(for model: MLXModelProfile) -> MLXMetadataReport? {
        mlxCatalogReports.first { $0.expected.modelID == model.id }
    }

    private func refreshMLXMetadata() {
        mlxCatalogReports = mlxModels.map { mlxMetadataProvider.report(for: $0) }
        mlxMetadata = mlxCatalogReports.first { $0.expected.modelID == selectedMLXModel.id }
            ?? mlxMetadataProvider.report(for: selectedMLXModel)
    }

    private func refreshMLXStorage() {
        mlxStorageReports = Dictionary(uniqueKeysWithValues: mlxModels.map {
            ($0.id, MLXModelCache.storageReport(model: $0))
        })
    }

    public func cancelTest() {
        activeTask?.cancel()
    }
}
