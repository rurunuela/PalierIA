import Foundation
import FoundationModels
import HuggingFace
import Observation
import Tokenizers

public struct TokenPiece: Sendable, Equatable, Identifiable {
    public let position: Int
    public let tokenID: Int
    public let value: String

    public var id: Int { position }

    public init(position: Int, tokenID: Int, value: String) {
        self.position = position
        self.tokenID = tokenID
        self.value = value
    }
}

public enum TokenizationOutcome: Sendable, Equatable {
    case success(measurement: TokenMeasurement, pieces: [TokenPiece]?)
    case unavailable(String)
}

public struct TokenizationReport: Sendable, Equatable, Identifiable {
    public let engine: EngineReference
    public let engineName: String
    public let characterCount: Int
    public let outcome: TokenizationOutcome

    public var id: String { engine.id }

    public init(
        engine: EngineReference,
        engineName: String,
        characterCount: Int,
        outcome: TokenizationOutcome
    ) {
        self.engine = engine
        self.engineName = engineName
        self.characterCount = characterCount
        self.outcome = outcome
    }

    public var charactersPerToken: Double? {
        guard case .success(let measurement, _) = outcome, measurement.count > 0 else { return nil }
        return Double(characterCount) / Double(measurement.count)
    }

    public func tokensPerWord(wordCount: Int) -> Double? {
        guard wordCount > 0,
              case .success(let measurement, _) = outcome else { return nil }
        return Double(measurement.count) / Double(wordCount)
    }
}

public struct TokenizationComparison: Sendable, Equatable, Identifiable {
    public let french: TokenizationReport
    public let english: TokenizationReport

    public var id: String { french.engine.id }

    public init(french: TokenizationReport, english: TokenizationReport) {
        self.french = french
        self.english = english
    }

    public var tokenDifference: Int? {
        guard case .success(let frenchMeasurement, _) = french.outcome,
              case .success(let englishMeasurement, _) = english.outcome else { return nil }
        return frenchMeasurement.count - englishMeasurement.count
    }
}

public protocol TextTokenizing: Sendable {
    var engine: EngineReference { get }
    var engineName: String { get }
    func tokenize(_ text: String) async -> TokenizationReport
}

public struct TokenizationEngineOption: Sendable, Equatable, Identifiable {
    public let id: String
    public let name: String

    public init(id: String, name: String) {
        self.id = id
        self.name = name
    }
}

public struct AppleTextTokenizer: TextTokenizing {
    public let engine = EngineReference(id: "apple.foundation-model.on-device")
    public let engineName = "Modèle Apple local"

    public init() {}

    public func tokenize(_ text: String) async -> TokenizationReport {
        let model = SystemLanguageModel.default
        guard model.isAvailable else {
            return report(text, outcome: .unavailable(
                AppleDiagnostic.availabilityMessage(for: model.availability)
            ))
        }
        do {
            let count = try await model.tokenCount(for: text)
            return report(
                text,
                outcome: .success(
                    measurement: TokenMeasurement(count: count, accuracy: .exact),
                    pieces: nil
                )
            )
        } catch {
            return report(text, outcome: .unavailable(error.localizedDescription))
        }
    }

    private func report(_ text: String, outcome: TokenizationOutcome) -> TokenizationReport {
        TokenizationReport(
            engine: engine,
            engineName: engineName,
            characterCount: text.count,
            outcome: outcome
        )
    }
}

public struct CachedMLXTextTokenizer: TextTokenizing {
    public let profile: MLXModelProfile
    public let cacheDirectory: URL

    public var engine: EngineReference { profile.engineDescriptor.reference }
    public var engineName: String { profile.name }

    public init(
        profile: MLXModelProfile = MLXModelCatalog.defaultModel,
        cacheDirectory: URL = DiagnosticConfiguration.mlxCacheDirectory
    ) {
        self.profile = profile
        self.cacheDirectory = cacheDirectory
    }

    public func tokenize(_ text: String) async -> TokenizationReport {
        let directory: URL
        do {
            directory = try await cachedModelDirectory()
        } catch is CancellationError {
            return report(text, outcome: .unavailable("Analyse annulée."))
        } catch {
            return report(
                text,
                outcome: .unavailable(
                    "Tokenizer MLX absent du cache local. Téléchargez d’abord ce modèle depuis Diagnostic."
                )
            )
        }

        do {
            let tokenizer = try await AutoTokenizer.from(modelFolder: directory)
            try Task.checkCancellation()
            let tokenIDs = tokenizer.encode(text: text, addSpecialTokens: false)
            let pieces = tokenIDs.enumerated().map { position, tokenID in
                TokenPiece(
                    position: position,
                    tokenID: tokenID,
                    value: tokenizer.convertIdToToken(tokenID)
                        ?? tokenizer.decode(tokens: [tokenID], skipSpecialTokens: false)
                )
            }
            return report(
                text,
                outcome: .success(
                    measurement: TokenMeasurement(count: tokenIDs.count, accuracy: .exact),
                    pieces: pieces
                )
            )
        } catch is CancellationError {
            return report(text, outcome: .unavailable("Analyse annulée."))
        } catch {
            return report(
                text,
                outcome: .unavailable("Le tokenizer MLX installé est illisible ou incompatible.")
            )
        }
    }

    public func inspectPrompt(_ text: String, applyChatTemplate: Bool = true) async throws -> PromptInputDetails {
        let directory = try await cachedModelDirectory()
        let tokenizer = try await AutoTokenizer.from(modelFolder: directory)
        try Task.checkCancellation()
        let rawIDs = tokenizer.encode(text: text, addSpecialTokens: false)
        guard applyChatTemplate else {
            return PromptInputDetails(
                userPrompt: text,
                userTokens: TokenMeasurement(count: rawIDs.count, accuracy: .exact),
                completeInputTokens: TokenMeasurement(count: rawIDs.count, accuracy: .exact),
                renderedInput: text
            )
        }
        let messages: [[String: any Sendable]] = [[
            "role": "user",
            "content": text
        ]]
        let preparedIDs = try tokenizer.applyChatTemplate(
            messages: messages,
            tools: nil,
            additionalContext: nil
        )
        return PromptInputDetails(
            userPrompt: text,
            userTokens: TokenMeasurement(count: rawIDs.count, accuracy: .exact),
            completeInputTokens: TokenMeasurement(count: preparedIDs.count, accuracy: .exact),
            renderedInput: tokenizer.decode(tokens: preparedIDs, skipSpecialTokens: false)
        )
    }

    private func cachedModelDirectory() async throws -> URL {
        guard let repository = Repo.ID(rawValue: profile.id) else {
            throw DiagnosticError.operationFailed("Identifiant MLX invalide.")
        }
        let client = HubClient(
            host: HubClient.defaultHost,
            bearerToken: nil,
            cache: HubCache(cacheDirectory: cacheDirectory)
        )
        return try await client.downloadSnapshot(
            of: repository,
            revision: profile.metadata.revision,
            matching: ["*.json", "tokenizer.model"],
            localFilesOnly: true
        )
    }

    private func report(_ text: String, outcome: TokenizationOutcome) -> TokenizationReport {
        TokenizationReport(
            engine: engine,
            engineName: engineName,
            characterCount: text.count,
            outcome: outcome
        )
    }
}

@MainActor
@Observable
public final class TokenizationStore {
    public var text: String
    public var comparisonLeftText: String
    public var comparisonRightText: String
    public var selectedEngineID: String
    public var isVoteMode = false
    public private(set) var reports: [TokenizationReport] = []
    public private(set) var comparisons: [TokenizationComparison] = []
    public private(set) var textComparison: TokenizationComparison?
    public private(set) var isVoteRevealed = false
    public private(set) var isAnalyzing = false
    public let engines: [TokenizationEngineOption]

    public var wordCount: Int {
        Self.wordCount(in: text)
    }

    public var comparisonLeftWordCount: Int { Self.wordCount(in: comparisonLeftText) }
    public var comparisonRightWordCount: Int { Self.wordCount(in: comparisonRightText) }

    @ObservationIgnored private let tokenizers: [any TextTokenizing]

    public convenience init() {
        self.init(
            text: TokenizationExamples.french,
            tokenizers: [AppleTextTokenizer()] + MLXModelCatalog.installedModels().map {
                CachedMLXTextTokenizer(profile: $0)
            }
        )
    }

    public init(text: String, tokenizers: [any TextTokenizing]) {
        self.text = text
        self.comparisonLeftText = TokenizationExamples.french
        self.comparisonRightText = TokenizationExamples.english
        self.tokenizers = tokenizers
        self.engines = tokenizers.map {
            TokenizationEngineOption(id: $0.engine.id, name: $0.engineName)
        }
        self.selectedEngineID = tokenizers.first?.engine.id ?? ""
    }

    public static func wordCount(in text: String) -> Int {
        text.split { $0.isWhitespace || $0.isPunctuation }.count
    }

    public func analyze() async {
        guard !isAnalyzing else { return }
        let input = text
        guard !input.isEmpty else {
            reports = []
            return
        }
        isAnalyzing = true
        defer { isAnalyzing = false }
        guard let tokenizer = tokenizers.first(where: { $0.engine.id == selectedEngineID }) else {
            reports = []
            return
        }
        reports = [await tokenizer.tokenize(input)]
    }

    public func compareExamples() async {
        guard !isAnalyzing else { return }
        isAnalyzing = true
        defer { isAnalyzing = false }
        var nextComparisons: [TokenizationComparison] = []
        for tokenizer in tokenizers {
            guard !Task.isCancelled else { return }
            let french = await tokenizer.tokenize(TokenizationExamples.french)
            guard !Task.isCancelled else { return }
            let english = await tokenizer.tokenize(TokenizationExamples.english)
            nextComparisons.append(TokenizationComparison(french: french, english: english))
        }
        comparisons = nextComparisons
    }

    public func compareTexts() async {
        guard !isAnalyzing,
              !comparisonLeftText.isEmpty,
              !comparisonRightText.isEmpty,
              let tokenizer = tokenizers.first(where: { $0.engine.id == selectedEngineID }) else {
            textComparison = nil
            return
        }
        isAnalyzing = true
        isVoteRevealed = false
        defer { isAnalyzing = false }
        let left = await tokenizer.tokenize(comparisonLeftText)
        guard !Task.isCancelled else { return }
        let right = await tokenizer.tokenize(comparisonRightText)
        guard !Task.isCancelled else { return }
        textComparison = TokenizationComparison(french: left, english: right)
    }

    public func revealVote() {
        isVoteRevealed = true
    }

    public func hideVote() {
        isVoteRevealed = false
    }
}

public enum TokenizationExamples {
    public static let french = "L’intelligence artificielle aide à explorer plusieurs façons de formuler une idée."
    public static let english = "Artificial intelligence helps explore several ways to express an idea."
}
