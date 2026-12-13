import Foundation
import Observation

public enum ABComparisonSide: String, Sendable, Equatable { case a = "A"; case b = "B" }

public struct ABComparisonResult: Identifiable, Sendable, Equatable {
    public let side: ABComparisonSide
    public let draw: Int
    public var outcome: EngineExecutionOutcome
    public var id: String { "\(draw)-\(side.rawValue)" }
}

@MainActor
@Observable
public final class ABComparisonStore {
    public var promptA: String
    public var promptB: String
    public var selectedEngineID: String
    public var temperature = 0.7
    public var drawCount = 3
    public var selectedEmailIndex = 0
    public private(set) var appliedTechniqueID: String?
    public private(set) var includesD10Email = true
    public private(set) var prefillSource: String?
    public private(set) var results: [ABComparisonResult] = []
    public private(set) var isRunning = false
    public let engines: [EngineDescriptor]
    public let techniques: [PromptTechniqueDefinition]
    public let emails = [
        "Je n'ai toujours pas reçu mon certificat d'immatriculation après mon déménagement.",
        "Notre club de pétanque change de président, quelles démarches ?",
        "J'ai perdu des points, comment savoir combien il m'en reste ?",
        "Peut-on organiser une buvette lors de notre fête de quartier ?",
        "Bonjour, j'aimerais savoir les horaires d'ouverture de l'accueil."
    ]

    @ObservationIgnored private let executors: [any PromptExecuting]
    @ObservationIgnored private var originalPromptB: String?
    @ObservationIgnored private var activeTask: Task<Void, Never>?

    public static func live() -> ABComparisonStore {
        let catalog = try? PromptTechniqueCatalogLoader().loadBundled()
        let installed = MLXModelCatalog.installedModels()
        let executors: [any PromptExecuting] = installed.map { MLXPromptExecutor(profile: $0) } + [ApplePromptExecutor()]
        return ABComparisonStore(executors: executors, techniques: catalog?.techniques ?? [])
    }

    public init(executors: [any PromptExecuting], techniques: [PromptTechniqueDefinition] = []) {
        self.executors = executors
        self.techniques = techniques.filter { ["few-shot", "question-ouverte"].contains($0.id) }
        engines = executors.map(\.descriptor)
        selectedEngineID = executors.first?.descriptor.id ?? ""
        let defaultPrompt = "Classe ce courriel d'usager dans un service : Cartes grises, Permis de conduire, Associations, Autre."
        promptA = defaultPrompt
        promptB = defaultPrompt
    }

    public var currentEmail: String { emails[selectedEmailIndex] }
    public var canRun: Bool { !isRunning && !promptA.isEmpty && !promptB.isEmpty && executors.contains { $0.descriptor.id == selectedEngineID } }

    public func selectEmail(_ index: Int) {
        guard emails.indices.contains(index) else { return }
        selectedEmailIndex = index
    }

    public func applyTechnique(_ id: String) {
        guard let technique = techniques.first(where: { $0.id == id }) else { return }
        if originalPromptB == nil { originalPromptB = promptB }
        promptB = technique.apres
        appliedTechniqueID = id
    }

    public func revokeTechnique() {
        if let originalPromptB { promptB = originalPromptB }
        originalPromptB = nil
        appliedTechniqueID = nil
    }

    public func apply(_ prefill: ABComparisonPrefill) {
        promptA = prefill.promptA
        promptB = prefill.promptB
        includesD10Email = false
        prefillSource = prefill.source
        originalPromptB = nil
        appliedTechniqueID = nil
        results = []
    }

    public func start() { guard canRun else { return }; activeTask = Task { [weak self] in await self?.run() } }
    public func cancel() { activeTask?.cancel() }

    public func run() async {
        guard canRun, let executor = executors.first(where: { $0.descriptor.id == selectedEngineID }) else { return }
        isRunning = true
        results = (1...drawCount).flatMap { draw in
            [ABComparisonResult(side: .a, draw: draw, outcome: .running), ABComparisonResult(side: .b, draw: draw, outcome: .running)]
        }
        defer { isRunning = false; activeTask = nil }
        let settings = GenerationSettings(temperature: temperature, maximumOutputTokens: 256)
        for index in results.indices {
            guard !Task.isCancelled else { break }
            let side = results[index].side
            let template = side == .a ? promptA : promptB
            let content: String
            if includesD10Email {
                content = template.replacingOccurrences(of: "{courriel}", with: currentEmail)
                    + (template.contains("{courriel}") ? "" : "\n\nCourriel :\n\(currentEmail)")
            } else {
                content = template
            }
            do {
                let version = try PromptVersion(promptID: PromptID(rawValue: UUID()), revision: results[index].draw, content: content)
                results[index].outcome = .success(try await executor.executeStreaming(prompt: version, settings: settings) { _ in })
            } catch is CancellationError { break }
            catch { results[index].outcome = .failure(DiagnosticError.message(for: error)) }
        }
        if Task.isCancelled {
            for index in results.indices where results[index].outcome == .running {
                results[index].outcome = .failure("Comparaison annulée.")
            }
        }
    }
}
