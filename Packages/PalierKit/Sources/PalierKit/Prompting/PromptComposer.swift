import Foundation
import Observation

public struct PromptComposerBlock: Identifiable, Codable, Sendable, Equatable {
    public let id: String
    public let name: String
    public let colorHex: String
    public let question: String
    public let help: String
    public var text: String
    public var isEnabled: Bool

    public init(definition: PromptBlockDefinition) {
        id = definition.id
        name = definition.nom
        colorHex = definition.couleur
        question = definition.question
        help = definition.aide
        text = definition.exemple
        isEnabled = definition.obligatoire ?? true
    }
}

public struct PromptComposerEngine: Identifiable, Sendable, Equatable {
    public let id: String
    public let name: String
    public let contextWindow: Int?
}

public struct PromptComposerBlockCount: Identifiable, Sendable, Equatable {
    public let id: String
    public let name: String
    public let count: Int
}

public struct PromptComposerTokenSummary: Sendable, Equatable {
    public let blocks: [PromptComposerBlockCount]
    public let separatorCount: Int
    public let exactTotal: Int

    public var subtotal: Int { blocks.reduce(separatorCount) { $0 + $1.count } }
    public var boundaryAdjustment: Int { exactTotal - subtotal }
}

public protocol PromptComposerStateStoring: Sendable {
    func load() -> Data?
    func save(_ data: Data)
}

public struct UserDefaultsPromptComposerStorage: PromptComposerStateStoring, @unchecked Sendable {
    private let defaults: UserDefaults
    private let key: String

    public init(defaults: UserDefaults = .standard, key: String = "prompt-composer-state-v1") {
        self.defaults = defaults
        self.key = key
    }

    public func load() -> Data? { defaults.data(forKey: key) }
    public func save(_ data: Data) { defaults.set(data, forKey: key) }
}

private struct PromptComposerSavedState: Codable {
    let blocks: [PromptComposerBlock]
    let selectedEngineID: String
}

@MainActor
@Observable
public final class PromptComposerStore {
    public static let separator = "\n\n"

    public private(set) var blocks: [PromptComposerBlock]
    public var selectedEngineID: String {
        didSet { persist(); revision += 1 }
    }
    public private(set) var tokenSummary: PromptComposerTokenSummary?
    public private(set) var tokenizationError: String?
    public private(set) var isTokenizing = false
    public private(set) var revision = 0
    public let engines: [PromptComposerEngine]

    @ObservationIgnored private let tokenizers: [any TextTokenizing]
    @ObservationIgnored private let storage: any PromptComposerStateStoring

    public var enabledBlocks: [PromptComposerBlock] {
        blocks.filter { $0.isEnabled && !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    }

    public var assembledPrompt: String { enabledBlocks.map(\.text).joined(separator: Self.separator) }
    public var selectedContextWindow: Int? { engines.first { $0.id == selectedEngineID }?.contextWindow }
    public var remainingContext: Int? {
        guard let limit = selectedContextWindow, let total = tokenSummary?.exactTotal else { return nil }
        return max(0, limit - total)
    }

    public static func live() -> PromptComposerStore {
        let catalog = try? PromptTechniqueCatalogLoader().loadBundled()
        let installed = MLXModelCatalog.installedModels()
        let tokenizers: [any TextTokenizing] = installed.map { CachedMLXTextTokenizer(profile: $0) } + [AppleTextTokenizer()]
        let contexts = Dictionary(uniqueKeysWithValues: installed.map { ($0.engineDescriptor.reference.id, $0.metadata.contextLength) })
        return PromptComposerStore(
            definitions: catalog?.blocs.sorted { $0.ordre < $1.ordre } ?? [],
            tokenizers: tokenizers,
            contextWindows: contexts
        )
    }

    public init(
        definitions: [PromptBlockDefinition],
        tokenizers: [any TextTokenizing],
        contextWindows: [String: Int] = [:],
        storage: any PromptComposerStateStoring = UserDefaultsPromptComposerStorage()
    ) {
        self.tokenizers = tokenizers
        self.storage = storage
        engines = tokenizers.map {
            PromptComposerEngine(id: $0.engine.id, name: $0.engineName, contextWindow: contextWindows[$0.engine.id])
        }
        let defaults = definitions.map(PromptComposerBlock.init)
        if let data = storage.load(), let saved = try? JSONDecoder().decode(PromptComposerSavedState.self, from: data) {
            blocks = Self.merging(saved.blocks, with: defaults)
            selectedEngineID = tokenizers.contains { $0.engine.id == saved.selectedEngineID }
                ? saved.selectedEngineID : (tokenizers.first?.engine.id ?? "")
        } else {
            blocks = defaults
            selectedEngineID = tokenizers.first?.engine.id ?? ""
        }
    }

    public func updateText(_ text: String, for id: String) { mutate(id) { $0.text = text } }
    public func setEnabled(_ enabled: Bool, for id: String) { mutate(id) { $0.isEnabled = enabled } }

    public func apply(_ prefill: PromptComposerPrefill) {
        guard blocks.contains(where: { $0.id == prefill.blockID }) else { return }
        if let taskIndex = blocks.firstIndex(where: { $0.id == "tache" }) {
            blocks[taskIndex].text = prefill.blockID == "tache"
                ? "\(prefill.sourcePrompt)\n\nSuggestion à intégrer : \(prefill.suggestion)"
                : prefill.sourcePrompt
            blocks[taskIndex].isEnabled = true
        }
        if prefill.blockID != "tache",
           let suggestionIndex = blocks.firstIndex(where: { $0.id == prefill.blockID }) {
            blocks[suggestionIndex].text = prefill.suggestion
            blocks[suggestionIndex].isEnabled = true
        }
        changed()
    }

    public func move(_ id: String, by offset: Int) {
        guard let source = blocks.firstIndex(where: { $0.id == id }) else { return }
        let destination = source + offset
        guard blocks.indices.contains(destination) else { return }
        blocks.swapAt(source, destination)
        changed()
    }

    public func refreshTokenCounts() async {
        let requestedRevision = revision
        guard let tokenizer = tokenizers.first(where: { $0.engine.id == selectedEngineID }) else {
            tokenSummary = nil
            tokenizationError = "Aucun tokenizer disponible pour ce moteur."
            return
        }
        let snapshot = enabledBlocks
        let prompt = assembledPrompt
        guard !prompt.isEmpty else { tokenSummary = nil; tokenizationError = nil; return }
        isTokenizing = true
        defer {
            if revision == requestedRevision { isTokenizing = false }
        }

        var counts: [PromptComposerBlockCount] = []
        for block in snapshot {
            guard let count = await count(block.text, with: tokenizer),
                  !Task.isCancelled,
                  revision == requestedRevision else { return }
            counts.append(.init(id: block.id, name: block.name, count: count))
        }
        let separators = String(repeating: Self.separator, count: max(0, snapshot.count - 1))
        guard let separatorCount = await count(separators, with: tokenizer),
              !Task.isCancelled,
              revision == requestedRevision,
              let total = await count(prompt, with: tokenizer),
              !Task.isCancelled,
              revision == requestedRevision else { return }
        tokenSummary = .init(blocks: counts, separatorCount: separatorCount, exactTotal: total)
        tokenizationError = nil
    }

    private func count(_ text: String, with tokenizer: any TextTokenizing) async -> Int? {
        guard !text.isEmpty else { return 0 }
        let report = await tokenizer.tokenize(text)
        switch report.outcome {
        case .success(let measurement, _): return measurement.count
        case .unavailable(let reason):
            guard !Task.isCancelled else { return nil }
            tokenSummary = nil
            tokenizationError = reason
            return nil
        }
    }

    private func mutate(_ id: String, change: (inout PromptComposerBlock) -> Void) {
        guard let index = blocks.firstIndex(where: { $0.id == id }) else { return }
        change(&blocks[index])
        changed()
    }

    private func changed() { persist(); revision += 1 }

    private func persist() {
        guard let data = try? JSONEncoder().encode(PromptComposerSavedState(blocks: blocks, selectedEngineID: selectedEngineID)) else { return }
        storage.save(data)
    }

    private static func merging(_ saved: [PromptComposerBlock], with defaults: [PromptComposerBlock]) -> [PromptComposerBlock] {
        let known = Set(defaults.map(\.id))
        let retained = saved.filter { known.contains($0.id) }
        let retainedIDs = Set(retained.map(\.id))
        return retained + defaults.filter { !retainedIDs.contains($0.id) }
    }
}
