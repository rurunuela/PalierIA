import PalierKit
import SwiftUI

struct DiagnosticView: View {
    @State private var store = DiagnosticStore()
    @State private var helpRouter = DiagnosticHelpRouter()
    @State private var selection: AppDestination? = .tokens
    @State private var composerPrefill: PromptComposerPrefill?
    @State private var comparisonPrefill: ABComparisonPrefill?
    @State private var projectionMode = ProjectionModeStore()
    @AppStorage(AppModePreference.trainerModeKey) private var trainerModeEnabled = false
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        NavigationSplitView {
            List(selection: $selection) {
                ForEach(AppNavigationSection.visibleSections(trainerModeEnabled: trainerModeEnabled)) { section in
                    Section {
                        ForEach(section.destinations) { destination in
                            Label {
                                Text(destination.title)
                            } icon: {
                                Image(systemName: destination.systemImage)
                            }
                                .tag(destination)
                                .accessibilityIdentifier("navigation-\(destination.rawValue)")
                        }
                    } header: {
                        Text(section.title)
                    }
                }
            }
            .navigationTitle("Palier IA")
            .navigationSplitViewColumnWidth(
                min: projectionMode.isEnabled ? 250 : 190,
                ideal: projectionMode.isEnabled ? 290 : 220,
                max: projectionMode.isEnabled ? 340 : 260
            )
            .safeAreaInset(edge: .bottom) {
                if !projectionMode.isEnabled {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Hubo Soft").font(.headline)
                        Text("Comprendre l’IA, pas à pas")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(20)
                }
            }
        } detail: {
            switch selection ?? .tokens {
            case .diagnostic:
                DiagnosticContentView(store: store, helpRouter: helpRouter)
            case .macCapability:
                MacCapabilityLabView()
            case .tokens:
                TokensView()
            case .context:
                ContextWindowView()
            case .composer:
                PromptComposerView(prefill: composerPrefill) {
                    composerPrefill = nil
                }
            case .staircase:
                StaircaseDemoView()
            case .abComparison:
                ABComparisonView(prefill: comparisonPrefill) {
                    comparisonPrefill = nil
                }
            case .promptAnalysis:
                PromptAnalysisView { prefill in
                    composerPrefill = prefill
                    selection = .composer
                }
            case .document:
                DocumentModeView()
            case .mirror:
                MirrorPromptView { prefill in
                    comparisonPrefill = prefill
                    selection = .abComparison
                }
            case .comparison:
                EngineComparisonView()
            case .nonDeterminism:
                NonDeterminismView()
            case .underHood:
                UnderHoodLabView()
            case .quantization:
                QuantizationLabView()
            case .localVision:
                LocalVisionView()
            case .mistralCloud:
                MistralCloudView()
            case .demoOperator:
                DemoOperatorView()
            }
        }
        .tint(.teal)
        .environment(\.projectionModeEnabled, projectionMode.isEnabled)
        .dynamicTypeSize(projectionMode.effectiveDynamicTypeSize(current: dynamicTypeSize))
        .controlSize(projectionMode.isEnabled ? .large : .regular)
        .frame(minWidth: 920, minHeight: 700)
        .toolbar {
            if trainerModeEnabled {
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        projectionMode.toggle()
                    } label: {
                        Label(
                            projectionMode.isEnabled ? "Quitter le mode projection" : "Activer le mode projection",
                            systemImage: projectionMode.isEnabled ? "rectangle.compress.vertical" : "rectangle.expand.vertical"
                        )
                    }
                    .help(projectionMode.isEnabled ? "Revenir à l’affichage normal" : "Agrandir l’interface pour une projection")
                    .accessibilityIdentifier("projection-mode-toggle")
                }
            }
        }
        .task {
            store.refresh()
            await store.monitorResources()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { store.refresh() }
        }
        .onChange(of: installedMLXModelIDs) { _, _ in
            AppEngineRegistry.shared.refresh()
        }
        .onChange(of: trainerModeEnabled) { _, isEnabled in
            guard !isEnabled else { return }
            if selection?.isTrainerOnly == true {
                selection = .tokens
            }
            projectionMode.setEnabled(false)
        }
    }

    private var installedMLXModelIDs: [String] {
        store.mlxCatalogReports
            .filter { $0.localState.isInstalled }
            .map(\.expected.modelID)
            .sorted()
    }

}

private struct DiagnosticContentView: View {
    let store: DiagnosticStore
    let helpRouter: DiagnosticHelpRouter
    @State private var pendingDownload: MLXModelProfile?
    @State private var pendingPurge: MLXModelProfile?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                DiagnosticIntroduction()
                MachineDiagnosticCard(machine: store.machine, helpRouter: helpRouter)
                ResourceDiagnosticCard(
                    snapshot: store.resourceSnapshot,
                    mlxStart: store.mlxResourceStart,
                    mlxEnd: store.mlxResourceEnd,
                    mlxResult: mlxResult,
                    thermalConditionWorsened: store.thermalConditionWorsenedDuringLastMLXTest,
                    helpRouter: helpRouter
                )
                AppleDiagnosticCard(
                    status: store.appleStatus,
                    state: store.appleState,
                    canTest: store.canTestApple,
                    helpRouter: helpRouter,
                    startTest: store.startAppleTest
                )
                PrivateCloudComputeDiagnosticCard(status: store.privateCloudComputeStatus, helpRouter: helpRouter)
                MLXDiagnosticCard(
                    state: store.mlxState,
                    models: store.mlxModels,
                    reports: store.mlxCatalogReports,
                    storageReports: store.mlxStorageReports,
                    physicalMemoryBytes: store.resourceSnapshot.physicalMemoryBytes,
                    selectedModelID: store.selectedMLXModel.id,
                    loadedModelID: store.loadedMLXModelID,
                    canTest: store.canTestMLX,
                    cacheOperationError: store.cacheOperationError,
                    cacheOperationMessage: store.cacheOperationMessage,
                    helpRouter: helpRouter,
                    testModel: { id in Task { await store.startMLXTest(modelID: id) } },
                    downloadModel: { pendingDownload = $0 },
                    purgeModel: { pendingPurge = $0 },
                    cancelOperation: store.cancelTest
                )
                Label("Les prompts et les réponses restent sur ce Mac.", systemImage: "lock.shield")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
            }
            .padding(28)
            .frame(maxWidth: 1050)
            .frame(maxWidth: .infinity)
        }
        .background(.quaternary.opacity(0.3))
        .navigationTitle("Diagnostic")
        .confirmationDialog(
            "Télécharger \(pendingDownload?.name ?? "le modèle") ?",
            isPresented: Binding(
                get: { pendingDownload != nil },
                set: { if !$0 { pendingDownload = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("Télécharger et tester") {
                guard let model = pendingDownload else { return }
                Task { await store.downloadAndTest(modelID: model.id) }
                pendingDownload = nil
            }
            Button("Annuler", role: .cancel) {}
        } message: {
            Text(downloadConfirmationMessage)
        }
        .confirmationDialog(
            "Purger \(pendingPurge?.name ?? "le modèle") ?",
            isPresented: Binding(
                get: { pendingPurge != nil },
                set: { if !$0 { pendingPurge = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("Supprimer les fichiers locaux", role: .destructive) {
                guard let model = pendingPurge else { return }
                Task { await store.purgeMLXModel(id: model.id) }
                pendingPurge = nil
            }
            Button("Annuler", role: .cancel) {}
        } message: {
            Text(purgeConfirmationMessage)
        }
        .toolbar {
            if store.isBusy {
                Button("Annuler le test", systemImage: "stop.circle", action: store.cancelTest)
            }
            Button("Actualiser le diagnostic", systemImage: "arrow.clockwise", action: store.refresh)
                .disabled(store.isBusy)
        }
    }

    private var mlxResult: DiagnosticResult? {
        guard case .success(let result) = store.mlxState else { return nil }
        return result
    }

    private var downloadConfirmationMessage: String {
        guard let model = pendingDownload else { return "Le téléchargement doit être confirmé explicitement." }
        let license = model.metadata.license.trimmingCharacters(in: .whitespacesAndNewlines)
        return "Taille annoncée : \(DiagnosticFormatting.downloadSize(model.metadata.approximateDownloadBytes)). Licence : \(license.isEmpty ? "inconnue" : license). Le modèle sera conservé dans le cache local ; vous pourrez annuler pendant le téléchargement."
    }

    private var purgeConfirmationMessage: String {
        guard let model = pendingPurge else { return "Seul le cache local sera supprimé." }
        let occupied = store.mlxStorageReports[model.id]?.occupiedBytes
            .map(DiagnosticFormatting.downloadSize) ?? "taille réelle indisponible"
        return "Le cache local de cette révision sera supprimé (\(occupied)). Le modèle restera disponible dans le catalogue."
    }

}
