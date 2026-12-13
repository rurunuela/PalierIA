import Foundation
import Observation

public struct QuantizationModelPair: Sendable, Equatable {
    public let lowerPrecision: MLXModelProfile
    public let higherPrecision: MLXModelProfile

    public init(lowerPrecision: MLXModelProfile, higherPrecision: MLXModelProfile) throws {
        let lower = lowerPrecision.metadata
        let higher = higherPrecision.metadata
        guard lower.architecture == higher.architecture,
              lower.contextLength == higher.contextLength,
              lower.parameterCount == higher.parameterCount,
              lower.vocabularySize == higher.vocabularySize else {
            throw QuantizationLabError.incompatibleModels
        }
        guard lower.quantizationBits < higher.quantizationBits else {
            throw QuantizationLabError.invalidPrecisionOrder
        }
        self.lowerPrecision = lowerPrecision
        self.higherPrecision = higherPrecision
    }

    public var models: [MLXModelProfile] { [lowerPrecision, higherPrecision] }

    public var cumulativeDownloadBytes: Int64 {
        models.reduce(0) { $0 + $1.metadata.approximateDownloadBytes }
    }

    public static var ministralInstruct: QuantizationModelPair {
        get throws {
            guard let fourBit = MLXModelCatalog.models.first(where: {
                $0.id == "mlx-community/Ministral-3-3B-Instruct-2512-4bit"
            }), let eightBit = MLXModelCatalog.models.first(where: {
                $0.id == "mlx-community/Ministral-3-3B-Instruct-2512-8bit"
            }) else {
                throw QuantizationLabError.catalogPairMissing
            }
            return try QuantizationModelPair(lowerPrecision: fourBit, higherPrecision: eightBit)
        }
    }
}

public enum QuantizationLabError: LocalizedError, Sendable, Equatable {
    case catalogPairMissing
    case incompatibleModels
    case invalidPrecisionOrder
    case modelsNotInstalled

    public var errorDescription: String? {
        switch self {
        case .catalogPairMissing:
            "Le couple de modèles 4/8 bits est absent du catalogue."
        case .incompatibleModels:
            "Les deux modèles n’ont pas la même architecture, fenêtre de contexte ou vocabulaire."
        case .invalidPrecisionOrder:
            "La précision du premier modèle doit être inférieure à celle du second."
        case .modelsNotInstalled:
            "Téléchargez et vérifiez les deux modèles avant de lancer la comparaison."
        }
    }
}

public struct QuantizationBenchmarkResult: Sendable, Equatable, Identifiable {
    public let profile: MLXModelProfile
    public let localMetadata: MLXLocalModelMetadata
    public let execution: PromptExecution

    public var id: String { profile.id }

    public init(
        profile: MLXModelProfile,
        localMetadata: MLXLocalModelMetadata,
        execution: PromptExecution
    ) {
        self.profile = profile
        self.localMetadata = localMetadata
        self.execution = execution
    }
}

@MainActor
@Observable
public final class QuantizationLabStore {
    public enum ModelState: Sendable, Equatable {
        case missing
        case installed(MLXLocalModelMetadata)
        case downloading(Double)
        case failed(String)
    }

    public var prompt = "Explique en trois phrases pourquoi un dossier administratif peut prendre du retard."
    public var maximumOutputTokens = 128
    public private(set) var states: [String: ModelState] = [:]
    public private(set) var results: [QuantizationBenchmarkResult] = []
    public private(set) var currentModelID: String?
    public private(set) var isRunning = false
    public private(set) var errorMessage: String?
    public let pair: QuantizationModelPair

    @ObservationIgnored private let executors: [String: any PromptExecuting]
    @ObservationIgnored private let diagnostic: MLXDiagnostic

    public convenience init() {
        let pair: QuantizationModelPair
        do {
            pair = try .ministralInstruct
        } catch {
            preconditionFailure(error.localizedDescription)
        }
        self.init(pair: pair)
    }

    public init(
        pair: QuantizationModelPair,
        executors: [any PromptExecuting]? = nil,
        diagnostic: MLXDiagnostic = MLXDiagnostic()
    ) {
        self.pair = pair
        let values = executors ?? pair.models.map { MLXPromptExecutor(profile: $0) }
        self.executors = Dictionary(uniqueKeysWithValues: values.map { ($0.descriptor.id, $0) })
        self.diagnostic = diagnostic
        refresh()
    }

    public var canRun: Bool {
        !isRunning
            && !prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && pair.models.allSatisfy { model in
                if case .installed = states[model.id] { return true }
                return false
            }
    }

    public func refresh() {
        for model in pair.models {
            let report = MLXModelMetadataReader.cachedReport(expected: model.metadata)
            switch report.localState {
            case .matches(let metadata), .differs(let metadata, _):
                states[model.id] = .installed(metadata)
            case .notCached, .unreadable:
                if case .downloading = states[model.id] { continue }
                states[model.id] = .missing
            }
        }
    }

    public func download(_ model: MLXModelProfile) async {
        guard pair.models.contains(where: { $0.id == model.id }), !isRunning else { return }
        errorMessage = nil
        states[model.id] = .downloading(0)
        do {
            _ = try await diagnostic.run(
                model: model,
                prompt: "Réponds uniquement : prêt.",
                temperature: 0,
                maximumOutputTokens: 4,
                progress: { [weak self] fraction in
                    Task { @MainActor in self?.states[model.id] = .downloading(fraction) }
                },
                ready: {}
            )
            await diagnostic.unload()
            refresh()
        } catch {
            await diagnostic.unload()
            let message = DiagnosticError.message(for: error)
            states[model.id] = .failed(message)
            errorMessage = message
        }
    }

    public func run() async {
        guard canRun else {
            errorMessage = QuantizationLabError.modelsNotInstalled.localizedDescription
            return
        }
        isRunning = true
        errorMessage = nil
        results = []
        defer {
            currentModelID = nil
            isRunning = false
        }

        do {
            let promptVersion = try PromptVersion(
                promptID: PromptID(rawValue: UUID()),
                revision: 1,
                content: prompt
            )
            let settings = GenerationSettings(
                temperature: 0,
                maximumOutputTokens: maximumOutputTokens,
                seed: 42,
                applyChatTemplate: true
            )
            for model in pair.models {
                try Task.checkCancellation()
                currentModelID = model.id
                guard let executor = executors[model.id],
                      case .installed(let metadata) = states[model.id] else {
                    throw QuantizationLabError.modelsNotInstalled
                }
                let execution = try await executor.execute(prompt: promptVersion, settings: settings)
                results.append(
                    QuantizationBenchmarkResult(
                        profile: model,
                        localMetadata: metadata,
                        execution: execution
                    )
                )
            }
        } catch {
            errorMessage = DiagnosticError.message(for: error)
        }
    }
}
