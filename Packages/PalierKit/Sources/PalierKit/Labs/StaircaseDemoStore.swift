import Foundation
import Observation

public enum StaircaseStepOutcome: Sendable, Equatable {
    case idle
    case running
    case success(PromptExecution)
    case failure(String)
    case cancelled
}

public struct StaircaseStepResult: Identifiable, Sendable, Equatable {
    public let step: StaircaseStep
    public let addedBlock: PromptBlockDefinition?
    public var promptTokenCount: Int?
    public var addedTokenCount: Int?
    public var streamingResponse: String
    public var outcome: StaircaseStepOutcome

    public var id: Int { step.palier }
}

@MainActor
@Observable
public final class StaircaseDemoStore {
    public var selectedEngineID: String
    public var temperature = 0.3
    public var maximumOutputTokens = 256
    public private(set) var results: [StaircaseStepResult]
    public private(set) var isRunning = false
    public let engines: [EngineDescriptor]
    public let title: String

    @ObservationIgnored private let executors: [any PromptExecuting]
    @ObservationIgnored private let tokenizers: [any TextTokenizing]
    @ObservationIgnored private var activeTask: Task<Void, Never>?

    public var canRun: Bool {
        !isRunning && executors.contains { $0.descriptor.id == selectedEngineID }
    }

    public static func live() -> StaircaseDemoStore {
        let catalog = try? PromptTechniqueCatalogLoader().loadBundled()
        let installed = MLXModelCatalog.installedModels()
        let executors: [any PromptExecuting] = installed.map { MLXPromptExecutor(profile: $0) } + [ApplePromptExecutor()]
        let tokenizers: [any TextTokenizing] = installed.map { CachedMLXTextTokenizer(profile: $0) } + [AppleTextTokenizer()]
        return StaircaseDemoStore(
            demo: catalog?.escalierDemo ?? StaircaseDemo(id: "indisponible", titre: "Escalier indisponible", paliers: []),
            blocks: catalog?.blocs ?? [],
            executors: executors,
            tokenizers: tokenizers
        )
    }

    public init(
        demo: StaircaseDemo,
        blocks: [PromptBlockDefinition],
        executors: [any PromptExecuting],
        tokenizers: [any TextTokenizing] = []
    ) {
        title = demo.titre
        self.executors = executors
        self.tokenizers = tokenizers
        engines = executors.map(\.descriptor)
        selectedEngineID = executors.first?.descriptor.id ?? ""
        let definitions = Dictionary(uniqueKeysWithValues: blocks.map { ($0.id, $0) })
        let sorted = demo.paliers.sorted { $0.palier < $1.palier }
        results = sorted.enumerated().map { index, step in
            let previous = index > 0 ? Set(sorted[index - 1].blocs) : []
            let addedID = index == 0 ? nil : step.blocs.first { !previous.contains($0) }
            return StaircaseStepResult(
                step: step,
                addedBlock: addedID.flatMap { definitions[$0] },
                promptTokenCount: nil,
                addedTokenCount: nil,
                streamingResponse: "",
                outcome: .idle
            )
        }
    }

    public func start() {
        guard canRun else { return }
        activeTask = Task { [weak self] in await self?.run() }
    }

    public func cancel() { activeTask?.cancel() }

    public func run() async {
        guard canRun, let executor = executors.first(where: { $0.descriptor.id == selectedEngineID }) else { return }
        isRunning = true
        results = results.map {
            var value = $0
            value.outcome = .idle
            value.streamingResponse = ""
            value.promptTokenCount = nil
            value.addedTokenCount = nil
            return value
        }
        defer { isRunning = false; activeTask = nil }
        await countPrompts()
        let snapshots = results.map(\.step)
        let settings = GenerationSettings(temperature: temperature, maximumOutputTokens: maximumOutputTokens)

        for step in snapshots {
            guard !Task.isCancelled else { break }
            guard let index = results.firstIndex(where: { $0.step.palier == step.palier }) else { continue }
            results[index].outcome = .running
            do {
                let version = try PromptVersion(promptID: PromptID(rawValue: UUID()), revision: step.palier + 1, content: step.prompt)
                let execution = try await executor.executeStreaming(prompt: version, settings: settings) { [weak self] partial in
                    self?.updateStreaming(partial, at: step.palier)
                }
                results[index].outcome = .success(execution)
            } catch is CancellationError {
                results[index].outcome = .cancelled
                break
            } catch {
                results[index].outcome = .failure(DiagnosticError.message(for: error))
            }
        }
        if Task.isCancelled {
            for index in results.indices where results[index].outcome == .idle || results[index].outcome == .running {
                results[index].outcome = .cancelled
            }
        }
    }

    private func countPrompts() async {
        guard let tokenizer = tokenizers.first(where: { $0.engine.id == selectedEngineID }) else { return }
        var previousCount = 0
        for index in results.indices {
            let report = await tokenizer.tokenize(results[index].step.prompt)
            guard case .success(let measurement, _) = report.outcome else { continue }
            results[index].promptTokenCount = measurement.count
            results[index].addedTokenCount = index == 0 ? measurement.count : measurement.count - previousCount
            previousCount = measurement.count
        }
    }

    private func updateStreaming(_ response: String, at palier: Int) {
        guard let index = results.firstIndex(where: { $0.step.palier == palier }) else { return }
        results[index].streamingResponse = response
    }
}
