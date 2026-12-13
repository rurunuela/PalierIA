import Foundation
import Observation

public enum ModelFitVerdict: String, Sendable, Equatable, Codable {
    case shouldFit
    case tight
    case unlikely
}

public struct ModelFitAssessment: Sendable, Equatable, Identifiable {
    public let model: MLXModelProfile
    public let estimatedMemoryBytes: Int64
    public let physicalMemoryBytes: UInt64
    public let verdict: ModelFitVerdict

    public var id: String { model.id }

    public init(model: MLXModelProfile, physicalMemoryBytes: UInt64) {
        self.model = model
        self.physicalMemoryBytes = physicalMemoryBytes
        estimatedMemoryBytes = MLXModelCache.storageReport(model: model).estimatedMemoryBytes
        let ratio = physicalMemoryBytes == 0
            ? 1
            : Double(estimatedMemoryBytes) / Double(physicalMemoryBytes)
        if ratio <= 0.55 {
            verdict = .shouldFit
        } else if ratio <= 0.75 {
            verdict = .tight
        } else {
            verdict = .unlikely
        }
    }
}

public struct LocalBenchmarkProtocol: Sendable, Equatable, Codable {
    public static let currentID = "palieria.local-capability.v1"
    public static let defaultPrompt = "Explique en deux phrases ce qu’est un modèle de langage local."

    public let identifier: String
    public let prompt: String
    public let maximumOutputTokens: Int
    public let temperature: Double
    public let seed: Int

    public init(
        identifier: String = currentID,
        prompt: String = defaultPrompt,
        maximumOutputTokens: Int = 64,
        temperature: Double = 0,
        seed: Int = 42
    ) {
        self.identifier = identifier
        self.prompt = prompt
        self.maximumOutputTokens = maximumOutputTokens
        self.temperature = temperature
        self.seed = seed
    }
}

public struct LocalBenchmarkRecord: Sendable, Equatable, Identifiable, Codable {
    public let id: UUID
    public let date: Date
    public let protocolDefinition: LocalBenchmarkProtocol
    public let modelID: String
    public let modelRevision: String
    public let inputTokens: Int
    public let outputTokens: Int
    public let timeToFirstTokenSeconds: Double?
    public let generationSeconds: Double
    public let tokensPerSecond: Double?
    public let peakMemoryBytes: UInt64?
    public let initialThermalLevel: ThermalLevel
    public let finalThermalLevel: ThermalLevel

    public init(
        id: UUID = UUID(),
        date: Date = Date(),
        protocolDefinition: LocalBenchmarkProtocol,
        modelID: String,
        modelRevision: String,
        inputTokens: Int,
        outputTokens: Int,
        timeToFirstTokenSeconds: Double?,
        generationSeconds: Double,
        tokensPerSecond: Double?,
        peakMemoryBytes: UInt64?,
        initialThermalLevel: ThermalLevel,
        finalThermalLevel: ThermalLevel
    ) {
        self.id = id
        self.date = date
        self.protocolDefinition = protocolDefinition
        self.modelID = modelID
        self.modelRevision = modelRevision
        self.inputTokens = inputTokens
        self.outputTokens = outputTokens
        self.timeToFirstTokenSeconds = timeToFirstTokenSeconds
        self.generationSeconds = generationSeconds
        self.tokensPerSecond = tokensPerSecond
        self.peakMemoryBytes = peakMemoryBytes
        self.initialThermalLevel = initialThermalLevel
        self.finalThermalLevel = finalThermalLevel
    }

    public func isComparable(to other: LocalBenchmarkRecord) -> Bool {
        protocolDefinition == other.protocolDefinition
            && modelID == other.modelID
            && modelRevision == other.modelRevision
    }
}

public struct LocalBenchmarkHistory: Sendable, Equatable, Codable {
    public static let currentSchemaVersion = 1

    public let schemaVersion: Int
    public var records: [LocalBenchmarkRecord]

    public init(schemaVersion: Int = currentSchemaVersion, records: [LocalBenchmarkRecord] = []) {
        self.schemaVersion = schemaVersion
        self.records = records
    }
}

public protocol LocalBenchmarkHistoryPersisting: Sendable {
    func load() -> LocalBenchmarkHistory
    func save(_ history: LocalBenchmarkHistory)
    func clear()
}

public struct UserDefaultsLocalBenchmarkHistory: LocalBenchmarkHistoryPersisting, @unchecked Sendable {
    private let defaults: UserDefaults
    private let key: String

    public init(
        defaults: UserDefaults = .standard,
        key: String = "mac-capability.history.v1"
    ) {
        self.defaults = defaults
        self.key = key
    }

    public func load() -> LocalBenchmarkHistory {
        guard let data = defaults.data(forKey: key),
              let history = try? JSONDecoder().decode(LocalBenchmarkHistory.self, from: data),
              history.schemaVersion == LocalBenchmarkHistory.currentSchemaVersion else {
            return LocalBenchmarkHistory()
        }
        return history
    }

    public func save(_ history: LocalBenchmarkHistory) {
        guard let data = try? JSONEncoder().encode(history) else { return }
        defaults.set(data, forKey: key)
    }

    public func clear() {
        defaults.removeObject(forKey: key)
    }
}

@MainActor
@Observable
public final class MacCapabilityLabStore {
    public let machine: MachineDiagnostic
    public let protocolDefinition: LocalBenchmarkProtocol
    public private(set) var assessments: [ModelFitAssessment]
    public private(set) var installedModels: [MLXModelProfile]
    public private(set) var history: LocalBenchmarkHistory
    public private(set) var currentModelID: String?
    public private(set) var isRunning = false
    public private(set) var errorMessage: String?

    @ObservationIgnored private let executors: [String: any PromptExecuting]
    @ObservationIgnored private let persistence: any LocalBenchmarkHistoryPersisting

    public convenience init() {
        let installed = MLXModelCatalog.installedModels()
        self.init(
            machine: .current(),
            physicalMemoryBytes: ProcessInfo.processInfo.physicalMemory,
            models: MLXModelCatalog.models,
            installedModels: installed,
            executors: installed.map { MLXPromptExecutor(profile: $0) },
            persistence: UserDefaultsLocalBenchmarkHistory()
        )
    }

    public init(
        machine: MachineDiagnostic,
        physicalMemoryBytes: UInt64,
        models: [MLXModelProfile],
        installedModels: [MLXModelProfile],
        executors: [any PromptExecuting],
        persistence: any LocalBenchmarkHistoryPersisting,
        protocolDefinition: LocalBenchmarkProtocol = LocalBenchmarkProtocol()
    ) {
        self.machine = machine
        self.protocolDefinition = protocolDefinition
        assessments = models.map {
            ModelFitAssessment(model: $0, physicalMemoryBytes: physicalMemoryBytes)
        }
        self.installedModels = installedModels
        self.executors = Dictionary(uniqueKeysWithValues: executors.map { ($0.descriptor.id, $0) })
        self.persistence = persistence
        history = persistence.load()
    }

    public var canRun: Bool { !isRunning && !installedModels.isEmpty }

    public func runInstalledModels() async {
        guard canRun else { return }
        isRunning = true
        errorMessage = nil
        defer {
            currentModelID = nil
            isRunning = false
        }

        do {
            let prompt = try PromptVersion(
                promptID: PromptID(rawValue: UUID()),
                revision: 1,
                content: protocolDefinition.prompt
            )
            let settings = GenerationSettings(
                temperature: protocolDefinition.temperature,
                maximumOutputTokens: protocolDefinition.maximumOutputTokens,
                seed: protocolDefinition.seed,
                applyChatTemplate: true
            )
            for model in installedModels {
                try Task.checkCancellation()
                currentModelID = model.id
                guard let executor = executors[model.id] else { continue }
                let execution = try await executor.execute(prompt: prompt, settings: settings)
                history.records.insert(record(execution: execution, model: model), at: 0)
                persistence.save(history)
            }
        } catch {
            errorMessage = DiagnosticError.message(for: error)
        }
    }

    public func clearHistory() {
        persistence.clear()
        history = LocalBenchmarkHistory()
    }

    private func record(execution: PromptExecution, model: MLXModelProfile) -> LocalBenchmarkRecord {
        let outputCount = execution.tokens.output?.count ?? 0
        let generationSeconds = Self.seconds(execution.timing.generation)
        let firstToken = execution.timing.timeToFirstToken.map(Self.seconds)
        let throughput = generationSeconds > 0 ? Double(outputCount) / generationSeconds : nil
        return LocalBenchmarkRecord(
            protocolDefinition: protocolDefinition,
            modelID: model.id,
            modelRevision: model.metadata.revision,
            inputTokens: execution.tokens.input.count,
            outputTokens: outputCount,
            timeToFirstTokenSeconds: firstToken,
            generationSeconds: generationSeconds,
            tokensPerSecond: throughput,
            peakMemoryBytes: execution.resourceMetrics?.peakMemoryBytes,
            initialThermalLevel: execution.resourceMetrics?.thermalBefore ?? .nominal,
            finalThermalLevel: execution.resourceMetrics?.thermalAfter ?? .nominal
        )
    }

    private static func seconds(_ duration: Duration) -> Double {
        let components = duration.components
        return Double(components.seconds) + Double(components.attoseconds) / 1e18
    }
}
