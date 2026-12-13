import Foundation
import PalierKit

@MainActor
enum AppEngineRegistry {
    static let shared = EngineRegistry(snapshotProvider: makeSnapshot)

    static func makeComparisonStore() -> EngineComparisonStore {
        shared.refresh()
        return EngineComparisonStore(
            prompt: "Explique en deux phrases pourquoi un même prompt peut produire des réponses différentes.",
            executors: shared.executors,
            unavailableEngines: shared.unavailableEngines
        )
    }

    static func makeNonDeterminismStore() -> NonDeterminismStore {
        shared.refresh()
        return NonDeterminismStore(
            prompt: "Propose un slogan court pour un atelier de découverte de l’IA.",
            executors: localExecutors
        )
    }

    static func makeABComparisonStore() -> ABComparisonStore {
        shared.refresh()
        let catalog = try? PromptTechniqueCatalogLoader().loadBundled()
        return ABComparisonStore(
            executors: localExecutors,
            techniques: catalog?.techniques ?? []
        )
    }

    static func makeDocumentStore() -> DocumentModeStore {
        shared.refresh()
        let engines = localExecutors.compactMap { executor -> DocumentModeEngine? in
            if executor.descriptor.kind == .appleOnDevice {
                return DocumentModeEngine(
                    descriptor: executor.descriptor,
                    executor: executor,
                    tokenizer: AppleTextTokenizer()
                )
            }
            guard let profile = MLXModelCatalog.models.first(where: { $0.id == executor.descriptor.id }) else {
                return nil
            }
            return DocumentModeEngine(
                descriptor: executor.descriptor,
                executor: executor,
                tokenizer: CachedMLXTextTokenizer(profile: profile)
            )
        }
        let technique = try? PromptTechniqueCatalogLoader()
            .loadBundled()
            .technique(id: "ancrage-document")
        return DocumentModeStore(engines: engines, anchoringTechnique: technique)
    }

    static func makeLocalVisionStore() -> LocalVisionStore {
        shared.refresh()
        let visionIDs = Set(shared.descriptors(supporting: .vision).map(\.id))
        let models = MLXModelCatalog.installedModels().filter { visionIDs.contains($0.id) }
        return LocalVisionStore(models: models)
    }

    private static var localExecutors: [any PromptExecuting] {
        shared.executors.filter { $0.descriptor.dataDestination == .device }
    }

    private static func makeSnapshot() -> EngineRegistrySnapshot {
        var executors: [any PromptExecuting] = [ApplePromptExecutor()]
        executors += MLXModelCatalog.installedModels().map { MLXPromptExecutor(profile: $0) }

        let privateCloud = PrivateCloudComputeDiagnostic.status().engineDescriptor
        var unavailable = [copyAsUnavailable(privateCloud)]
        let selectedModel = UserDefaults.standard.string(forKey: "mistral.selected-model")
        let keyAvailable = (try? KeychainAPIKeyStore.shared.containsKey()) == true

        if let selectedModel, keyAvailable {
            let preferences = UserDefaultsEnginePreferences()
            let pricing = (preferences.inputPrice() > 0 || preferences.outputPrice() > 0)
                ? MistralPricing(
                    inputPerMillionTokens: Decimal(preferences.inputPrice()),
                    outputPerMillionTokens: Decimal(preferences.outputPrice()),
                    currencyCode: "EUR"
                )
                : nil
            executors.append(MistralPromptExecutor(modelID: selectedModel, pricing: pricing))
        } else {
            unavailable.append(mistralUnavailableDescriptor)
        }

        return EngineRegistrySnapshot(executors: executors, unavailableEngines: unavailable)
    }

    private static func copyAsUnavailable(_ descriptor: EngineDescriptor) -> EngineDescriptor {
        EngineDescriptor(
            reference: descriptor.reference,
            name: descriptor.name,
            kind: descriptor.kind,
            state: descriptor.state == .ready ? .unavailable(.systemUnavailable) : descriptor.state,
            contextWindow: descriptor.contextWindow,
            dataDestination: descriptor.dataDestination,
            capabilities: descriptor.capabilities,
            recommendedFormats: descriptor.recommendedFormats,
            pricing: descriptor.pricing
        )
    }

    private static var mistralUnavailableDescriptor: EngineDescriptor {
        EngineDescriptor(
            reference: EngineReference(id: "mistral.api.unconfigured"),
            name: "Mistral API",
            kind: .thirdPartyCloud(provider: "Mistral"),
            state: .unavailable(.systemNotReady),
            contextWindow: TokenMeasurement(count: 0, accuracy: .estimated),
            dataDestination: .thirdPartyCloud(provider: "Mistral"),
            capabilities: EngineCapabilities(
                reasoning: true,
                images: false,
                structuredOutput: true,
                supported: [.streaming, .temperature, .topP, .seed, .outputTokenLimit, .exactTokenMetrics, .performanceMetrics]
            ),
            recommendedFormats: [.plainText, .markdown, .json]
        )
    }
}
