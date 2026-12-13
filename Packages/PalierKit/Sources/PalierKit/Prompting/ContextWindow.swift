import Foundation
import Observation

public struct ContextBudget: Sendable, Equatable {
    public let contextWindow: TokenMeasurement
    public let promptTokens: TokenMeasurement
    public let reservedResponseTokens: Int

    public init(
        contextWindow: TokenMeasurement,
        promptTokens: TokenMeasurement,
        reservedResponseTokens: Int
    ) {
        self.contextWindow = contextWindow
        self.promptTokens = promptTokens
        self.reservedResponseTokens = max(0, reservedResponseTokens)
    }

    public var occupiedTokens: Int { promptTokens.count + reservedResponseTokens }
    public var remainingTokens: Int { max(0, contextWindow.count - occupiedTokens) }
    public var overflowTokens: Int { max(0, occupiedTokens - contextWindow.count) }
    public var usageFraction: Double {
        guard contextWindow.count > 0 else { return 0 }
        return Double(occupiedTokens) / Double(contextWindow.count)
    }
}

public enum ContextBudgetOutcome: Sendable, Equatable {
    case success(ContextBudget)
    case unavailable(String)
}

public struct ContextBudgetReport: Sendable, Equatable {
    public let engine: EngineDescriptor
    public let outcome: ContextBudgetOutcome

    public init(engine: EngineDescriptor, outcome: ContextBudgetOutcome) {
        self.engine = engine
        self.outcome = outcome
    }
}

public struct ContextTokenizingEngine: Sendable {
    public let descriptor: EngineDescriptor
    public let tokenizer: any TextTokenizing

    public init(descriptor: EngineDescriptor, tokenizer: any TextTokenizing) {
        self.descriptor = descriptor
        self.tokenizer = tokenizer
    }
}

@MainActor
@Observable
public final class ContextWindowStore {
    public var text: String
    public var reservedResponseTokens: Int
    public var selectedEngineID: String
    public private(set) var report: ContextBudgetReport?
    public private(set) var isAnalyzing = false
    public let engines: [EngineDescriptor]

    @ObservationIgnored private let tokenizingEngines: [ContextTokenizingEngine]

    public convenience init() {
        let appleStatus = AppleDiagnostic.status()
        let values = [
            ContextTokenizingEngine(
                descriptor: appleStatus.engineDescriptor,
                tokenizer: AppleTextTokenizer()
            )
        ] + MLXModelCatalog.installedModels().map {
            ContextTokenizingEngine(
                descriptor: $0.engineDescriptor,
                tokenizer: CachedMLXTextTokenizer(profile: $0)
            )
        }
        self.init(
            text: TokenizationExamples.french,
            reservedResponseTokens: 256,
            engines: values
        )
    }

    public init(
        text: String,
        reservedResponseTokens: Int,
        engines: [ContextTokenizingEngine]
    ) {
        self.text = text
        self.reservedResponseTokens = reservedResponseTokens
        self.tokenizingEngines = engines
        self.engines = engines.map(\.descriptor)
        self.selectedEngineID = engines.first?.descriptor.id ?? ""
    }

    public func analyze() async {
        guard !isAnalyzing,
              let selected = tokenizingEngines.first(where: { $0.descriptor.id == selectedEngineID })
        else { return }
        isAnalyzing = true
        defer { isAnalyzing = false }
        let tokenization = await selected.tokenizer.tokenize(text)
        switch tokenization.outcome {
        case .success(let measurement, _):
            report = ContextBudgetReport(
                engine: selected.descriptor,
                outcome: .success(
                    ContextBudget(
                        contextWindow: selected.descriptor.contextWindow,
                        promptTokens: measurement,
                        reservedResponseTokens: reservedResponseTokens
                    )
                )
            )
        case .unavailable(let message):
            report = ContextBudgetReport(engine: selected.descriptor, outcome: .unavailable(message))
        }
    }
}
