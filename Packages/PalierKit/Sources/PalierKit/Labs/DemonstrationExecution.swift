import Foundation
import FoundationModels
import Observation

public protocol PromptExecuting: Sendable {
    var descriptor: EngineDescriptor { get }
    func execute(prompt: PromptVersion, settings: GenerationSettings) async throws -> PromptExecution
    func executeStreaming(
        prompt: PromptVersion,
        settings: GenerationSettings,
        onPartialResponse: @escaping @MainActor @Sendable (String) -> Void
    ) async throws -> PromptExecution
}

public extension PromptExecuting {
    func executeStreaming(
        prompt: PromptVersion,
        settings: GenerationSettings,
        onPartialResponse: @escaping @MainActor @Sendable (String) -> Void
    ) async throws -> PromptExecution {
        let execution = try await execute(prompt: prompt, settings: settings)
        await onPartialResponse(execution.response)
        return execution
    }
}

public struct ApplePromptExecutor: PromptExecuting {
    public let descriptor: EngineDescriptor

    public init(status: AppleModelStatus = AppleDiagnostic.status()) {
        descriptor = status.engineDescriptor
    }

    public func execute(
        prompt: PromptVersion,
        settings: GenerationSettings
    ) async throws -> PromptExecution {
        let model = SystemLanguageModel.default
        guard model.isAvailable else {
            throw DiagnosticError.appleUnavailable(
                AppleDiagnostic.availabilityMessage(for: model.availability)
            )
        }
        let inputTokens = try await model.tokenCount(for: prompt.content)
        let requestedOutputTokens = settings.maximumOutputTokens ?? 256
        let effectiveOutputTokens = OutputTokenBudget.effectiveMaximum(
            requested: requestedOutputTokens,
            contextWindow: descriptor.contextWindow.count,
            inputTokens: inputTokens
        )
        guard effectiveOutputTokens > 0 else {
            throw DiagnosticError.operationFailed("L’entrée occupe toute la fenêtre de contexte du modèle Apple.")
        }
        let effectiveSettings = settings.withMaximumOutputTokens(effectiveOutputTokens)
        let clock = ContinuousClock()
        let start = clock.now
        let session = LanguageModelSession(model: model)
        let response = try await session.respond(
            to: prompt.content,
            options: GenerationOptions(
                temperature: settings.temperature ?? 0.2,
                maximumResponseTokens: effectiveOutputTokens
            )
        )
        try Task.checkCancellation()
        let outputTokens = try await model.tokenCount(for: response.content)
        return try PromptExecution(
            promptVersionID: prompt.id,
            engine: descriptor.reference,
            settings: effectiveSettings,
            response: response.content,
            tokens: ExecutionTokenUsage(
                input: TokenMeasurement(count: inputTokens, accuracy: .exact),
                output: TokenMeasurement(count: outputTokens, accuracy: .exact)
            ),
            inputDetails: PromptInputDetails(
                userPrompt: prompt.content,
                userTokens: TokenMeasurement(count: inputTokens, accuracy: .exact),
                internalRepresentationNote: "Foundation Models ne publie pas le message système ni la représentation interne réellement préparée."
            ),
            timing: ExecutionTiming(generation: start.duration(to: clock.now))
        )
    }
}

public actor MLXPromptExecutor: PromptExecuting {
    public nonisolated let descriptor: EngineDescriptor
    private let profile: MLXModelProfile
    private let diagnostic: MLXDiagnostic

    public init(profile: MLXModelProfile, diagnostic: MLXDiagnostic = MLXDiagnostic()) {
        self.profile = profile
        self.descriptor = profile.engineDescriptor
        self.diagnostic = diagnostic
    }

    public func execute(
        prompt: PromptVersion,
        settings: GenerationSettings
    ) async throws -> PromptExecution {
        try await executeStreaming(prompt: prompt, settings: settings) { _ in }
    }

    public func executeStreaming(
        prompt: PromptVersion,
        settings: GenerationSettings,
        onPartialResponse: @escaping @MainActor @Sendable (String) -> Void
    ) async throws -> PromptExecution {
        let resourceMonitor = LiveResourceMonitor()
        let resourceBefore = resourceMonitor.sample()
        let peakRecorder = PeakMemoryRecorder(initialValue: resourceBefore.processMemoryBytes)
        let samplingTask = Task {
            while !Task.isCancelled {
                peakRecorder.record(resourceMonitor.sample().processMemoryBytes)
                try? await Task.sleep(for: .milliseconds(100))
            }
        }
        do {
            let hasChatTemplate = profile.supportsChatTemplate && MLXModelCache.hasChatTemplate(model: profile)
            let applyChatTemplate = (settings.applyChatTemplate ?? !profile.name.contains("Base")) && hasChatTemplate
            let tokenizer = CachedMLXTextTokenizer(profile: profile)
            let inspectedInput: PromptInputDetails?
            do {
                let details = try await tokenizer.inspectPrompt(
                    prompt.content,
                    applyChatTemplate: applyChatTemplate
                )
                inspectedInput = PromptInputDetails(
                    userPrompt: details.userPrompt,
                    userTokens: details.userTokens,
                    completeInputTokens: details.completeInputTokens,
                    renderedInput: details.renderedInput,
                    internalRepresentationNote: hasChatTemplate
                        ? nil
                        : "Ce dépôt ne fournit aucun chat template. Le prompt est transmis en mode brut."
                )
            } catch {
                inspectedInput = nil
            }
            let preparedTokenCount = inspectedInput?.completeInputTokens?.count
                ?? inspectedInput?.userTokens.count
                ?? 0
            let effectiveOutputTokens = OutputTokenBudget.effectiveMaximum(
                requested: settings.maximumOutputTokens ?? 256,
                contextWindow: profile.metadata.contextLength,
                inputTokens: preparedTokenCount
            )
            guard effectiveOutputTokens > 0 else {
                throw DiagnosticError.operationFailed("L’entrée préparée occupe toute la fenêtre de contexte du modèle MLX.")
            }
            let effectiveSettings = settings.withMaximumOutputTokens(effectiveOutputTokens)
            let result = try await diagnostic.run(
                model: profile,
                prompt: prompt.content,
                temperature: settings.temperature ?? 0,
                maximumOutputTokens: effectiveOutputTokens,
                applyChatTemplate: applyChatTemplate,
                seed: settings.seed,
                onChunk: onPartialResponse,
                progress: { _ in },
                ready: {}
            )
            let resourceAfter = resourceMonitor.sample()
            peakRecorder.record(resourceAfter.processMemoryBytes)
            samplingTask.cancel()
            _ = await samplingTask.result
            await diagnostic.unload()
            return try PromptExecution(
                promptVersionID: prompt.id,
                engine: descriptor.reference,
                settings: effectiveSettings,
                diagnosticResult: result,
                inputDetails: inspectedInput.map {
                    PromptInputDetails(
                        userPrompt: $0.userPrompt,
                        userTokens: $0.userTokens,
                        completeInputTokens: result.promptTokens,
                        renderedInput: $0.renderedInput
                    )
                },
                resourceMetrics: ExecutionResourceMetrics(
                    memoryBeforeBytes: resourceBefore.processMemoryBytes,
                    memoryAfterBytes: resourceAfter.processMemoryBytes,
                    peakMemoryBytes: peakRecorder.value,
                    thermalBefore: resourceBefore.thermalLevel,
                    thermalAfter: resourceAfter.thermalLevel
                )
            )
        } catch {
            samplingTask.cancel()
            _ = await samplingTask.result
            await diagnostic.unload()
            throw error
        }
    }
}

private final class PeakMemoryRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var maximum: UInt64

    init(initialValue: UInt64) {
        maximum = initialValue
    }

    var value: UInt64 {
        lock.withLock { maximum }
    }

    func record(_ value: UInt64) {
        lock.withLock { maximum = max(maximum, value) }
    }
}

public enum EngineExecutionOutcome: Sendable, Equatable {
    case running
    case success(PromptExecution)
    case failure(String)
    case unavailable(String)
}

public struct EngineExecutionResult: Sendable, Equatable, Identifiable {
    public let id: UUID
    public let descriptor: EngineDescriptor
    public let outcome: EngineExecutionOutcome

    public var engineID: String { descriptor.id }

    public init(
        id: UUID = UUID(),
        descriptor: EngineDescriptor,
        outcome: EngineExecutionOutcome
    ) {
        self.id = id
        self.descriptor = descriptor
        self.outcome = outcome
    }
}

@MainActor
@Observable
public final class EngineComparisonStore {
    public var prompt: String
    public var temperature: Double
    public var selectedEngineIDs: [String]
    public var maximumOutputTokens = 256
    public private(set) var results: [EngineExecutionResult] = []
    public private(set) var streamingResponses: [String: String] = [:]
    public private(set) var isRunning = false
    public private(set) var currentEngineID: String?
    public let engines: [EngineDescriptor]

    public var firstEngineID: String {
        get { selectedEngineIDs.first ?? "" }
        set { setSelection(newValue, at: 0) }
    }

    public var secondEngineID: String {
        get { selectedEngineIDs.dropFirst().first ?? "" }
        set { setSelection(newValue, at: 1) }
    }

    public var canCompare: Bool {
        !isRunning && !prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && (2...4).contains(selectedEngineIDs.count)
            && Set(selectedEngineIDs).count == selectedEngineIDs.count
            && selectedEngineIDs.allSatisfy { id in engines.contains { $0.id == id } }
    }

    public var maximumOutputTokenLimit: Int {
        let contexts = selectedEngineIDs.compactMap { id in
            let count = engines.first { $0.id == id }?.contextWindow.count ?? 0
            return count > 0 ? count : nil
        }
        return min(4_096, max(32, (contexts.min() ?? 4_096) - 1))
    }

    @ObservationIgnored private let executors: [any PromptExecuting]
    @ObservationIgnored private var activeTask: Task<Void, Never>?

    public convenience init() {
        self.init(
            prompt: "Explique en deux phrases pourquoi un même prompt peut produire des réponses différentes.",
            executors: [ApplePromptExecutor()] + MLXModelCatalog.installedModels().map {
                MLXPromptExecutor(profile: $0)
            },
            unavailableEngines: []
        )
    }

    public init(
        prompt: String,
        executors: [any PromptExecuting],
        unavailableEngines: [EngineDescriptor] = []
    ) {
        self.prompt = prompt
        self.temperature = 0.2
        self.executors = executors
        self.engines = executors.map(\.descriptor) + unavailableEngines
        self.selectedEngineIDs = Array(self.engines.prefix(2).map(\.id))
    }

    public var containsThirdPartyCloud: Bool {
        selectedEngineIDs.contains { id in
            guard let engine = engines.first(where: { $0.id == id }) else { return false }
            if case .thirdPartyCloud = engine.dataDestination { return true }
            return false
        }
    }

    public func isSelected(_ id: String) -> Bool { selectedEngineIDs.contains(id) }

    public func toggleSelection(_ id: String) {
        if let index = selectedEngineIDs.firstIndex(of: id) {
            guard selectedEngineIDs.count > 2 else { return }
            selectedEngineIDs.remove(at: index)
        } else if selectedEngineIDs.count < 4 {
            selectedEngineIDs.append(id)
        }
    }

    public func startComparison() {
        guard !isRunning else { return }
        activeTask = Task { [weak self] in await self?.compare() }
    }

    public func cancel() {
        activeTask?.cancel()
    }

    public func compare() async {
        guard canCompare else { return }
        isRunning = true
        streamingResponses = [:]
        results = selectedEngineIDs.compactMap { id in
            guard let descriptor = engines.first(where: { $0.id == id }) else { return nil }
            if let reason = unavailableMessage(for: descriptor) {
                return EngineExecutionResult(descriptor: descriptor, outcome: .unavailable(reason))
            }
            return EngineExecutionResult(descriptor: descriptor, outcome: .running)
        }
        defer {
            isRunning = false
            currentEngineID = nil
            activeTask = nil
        }
        let version: PromptVersion
        do {
            version = try PromptVersion(promptID: PromptID(rawValue: UUID()), revision: 1, content: prompt)
        } catch {
            return
        }
        let settings = GenerationSettings(
            temperature: temperature,
            maximumOutputTokens: min(maximumOutputTokens, maximumOutputTokenLimit),
            requestedFormat: .plainText
        )
        let selectedExecutors = selectedEngineIDs.compactMap { id in
            executors.first { $0.descriptor.id == id }
        }
        for executor in selectedExecutors {
            guard !Task.isCancelled else { break }
            currentEngineID = executor.descriptor.id
            let value: EngineExecutionResult
            do {
                value = EngineExecutionResult(
                    descriptor: executor.descriptor,
                    outcome: .success(try await executor.executeStreaming(
                        prompt: version,
                        settings: settings
                    ) { [weak self] partialResponse in
                        self?.streamingResponses[executor.descriptor.id] = partialResponse
                    })
                )
            } catch is CancellationError {
                break
            } catch {
                value = EngineExecutionResult(
                    descriptor: executor.descriptor,
                    outcome: .failure(DiagnosticError.message(for: error))
                )
            }
            if let index = results.firstIndex(where: { $0.engineID == value.engineID }) {
                results[index] = value
            }
        }
        if Task.isCancelled {
            for index in results.indices where results[index].outcome == .running {
                results[index] = EngineExecutionResult(
                    id: results[index].id,
                    descriptor: results[index].descriptor,
                    outcome: .failure("Comparaison annulée.")
                )
            }
        }
    }

    private func setSelection(_ id: String, at index: Int) {
        guard engines.contains(where: { $0.id == id }) else { return }
        while selectedEngineIDs.count <= index { selectedEngineIDs.append("") }
        selectedEngineIDs[index] = id
    }

    private func unavailableMessage(for descriptor: EngineDescriptor) -> String? {
        guard case let .unavailable(reason) = descriptor.state else { return nil }
        switch reason {
        case .modelNotInstalled: return "Modèle non installé."
        case .deviceNotEligible: return "Appareil non éligible."
        case .systemNotReady: return "Système non prêt."
        case .systemUnavailable: return "Moteur indisponible."
        case let .operatingSystemTooOld(version): return "Nécessite macOS \(version)."
        case .unknown: return "Indisponible pour une raison inconnue."
        }
    }
}

@MainActor
@Observable
public final class NonDeterminismStore {
    public var prompt: String
    public var temperature: Double = 0.8
    public var repetitionCount: Int = 5
    public var maximumOutputTokens = 256
    public var applyChatTemplate = true
    public var usesFixedSeed = false
    public var fixedSeed = 42
    public var selectedEngineID: String
    public private(set) var results: [EngineExecutionResult] = []
    public private(set) var streamingResponse = ""
    public private(set) var currentRepetition = 0
    public private(set) var isRunning = false
    public var comparisonTemperature = 1.0
    public private(set) var settingsComparisonResults: [EngineExecutionResult] = []
    public let engines: [EngineDescriptor]

    public var maximumOutputTokenLimit: Int {
        let context = engines.first { $0.id == selectedEngineID }?.contextWindow.count ?? 4_096
        return min(4_096, max(32, context - 1))
    }

    public var selectedEngineIsLocal: Bool {
        engines.first { $0.id == selectedEngineID }?.dataDestination == .device
    }

    public var selectedEngineSupportsChatTemplate: Bool {
        guard let profile = MLXModelCatalog.models.first(where: { $0.id == selectedEngineID }) else {
            return false
        }
        return profile.supportsChatTemplate && MLXModelCache.hasChatTemplate(model: profile)
    }

    public var selectedEngineChatTemplateMessage: String? {
        guard selectedEngineIsLocal, !selectedEngineSupportsChatTemplate else { return nil }
        return "Ce dépôt ne fournit aucun chat template. Le prompt sera transmis en mode brut."
    }

    @ObservationIgnored private let executors: [any PromptExecuting]
    @ObservationIgnored private var activeTask: Task<Void, Never>?

    public convenience init() {
        self.init(
            prompt: "Propose un slogan court pour un atelier de découverte de l’IA.",
            executors: [ApplePromptExecutor()] + MLXModelCatalog.installedModels().map {
                MLXPromptExecutor(profile: $0)
            }
        )
    }

    public init(prompt: String, executors: [any PromptExecuting]) {
        self.prompt = prompt
        self.executors = executors
        self.engines = executors.map(\.descriptor)
        self.selectedEngineID = executors.first?.descriptor.id ?? ""
        updateChatTemplateDefault()
    }

    public func start() {
        guard !isRunning else { return }
        activeTask = Task { [weak self] in await self?.run() }
    }

    public func startSettingsComparison() {
        guard !isRunning else { return }
        activeTask = Task { [weak self] in await self?.compareSettings() }
    }

    public func cancel() { activeTask?.cancel() }

    public func updateChatTemplateDefault() {
        guard let profile = MLXModelCatalog.models.first(where: { $0.id == selectedEngineID }) else {
            applyChatTemplate = false
            return
        }
        applyChatTemplate = profile.supportsChatTemplate && !profile.name.contains("Base")
    }

    public func useDeterministicSettings() {
        temperature = 0
        usesFixedSeed = true
    }

    public func run() async {
        guard !isRunning,
              let executor = executors.first(where: { $0.descriptor.id == selectedEngineID }),
              !prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        isRunning = true
        results = []
        streamingResponse = ""
        currentRepetition = 0
        defer {
            isRunning = false
            activeTask = nil
        }
        let version: PromptVersion
        do {
            version = try PromptVersion(promptID: PromptID(rawValue: UUID()), revision: 1, content: prompt)
        } catch { return }
        let count = min(8, max(1, repetitionCount))
        let settings = GenerationSettings(
            temperature: temperature,
            maximumOutputTokens: min(maximumOutputTokens, maximumOutputTokenLimit),
            seed: usesFixedSeed ? fixedSeed : nil,
            applyChatTemplate: selectedEngineSupportsChatTemplate ? applyChatTemplate : nil,
            requestedFormat: .plainText
        )
        for index in 0..<count {
            guard !Task.isCancelled else { return }
            currentRepetition = index + 1
            streamingResponse = ""
            do {
                let execution = try await executor.executeStreaming(
                    prompt: version,
                    settings: settings
                ) { [weak self] partial in
                    self?.streamingResponse = partial
                }
                results.append(EngineExecutionResult(descriptor: executor.descriptor, outcome: .success(execution)))
            } catch {
                results.append(EngineExecutionResult(
                    descriptor: executor.descriptor,
                    outcome: .failure(DiagnosticError.message(for: error))
                ))
            }
        }
    }

    public func compareSettings() async {
        guard !isRunning,
              let executor = executors.first(where: { $0.descriptor.id == selectedEngineID }),
              !prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        isRunning = true
        settingsComparisonResults = []
        defer { isRunning = false; activeTask = nil }
        guard let version = try? PromptVersion(promptID: PromptID(rawValue: UUID()), revision: 1, content: prompt) else { return }
        for value in [temperature, comparisonTemperature] {
            guard !Task.isCancelled else { return }
            let settings = GenerationSettings(
                temperature: value,
                maximumOutputTokens: min(maximumOutputTokens, maximumOutputTokenLimit),
                seed: usesFixedSeed ? fixedSeed : nil,
                applyChatTemplate: selectedEngineSupportsChatTemplate ? applyChatTemplate : nil
            )
            do {
                let execution = try await executor.executeStreaming(prompt: version, settings: settings) { _ in }
                settingsComparisonResults.append(EngineExecutionResult(descriptor: executor.descriptor, outcome: .success(execution)))
            } catch {
                settingsComparisonResults.append(EngineExecutionResult(descriptor: executor.descriptor, outcome: .failure(DiagnosticError.message(for: error))))
            }
        }
    }
}
