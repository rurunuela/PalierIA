import Darwin
import MLX
import MLXLMCommon

public struct LogitCandidate: Sendable, Equatable, Identifiable {
    public let tokenID: Int
    public let text: String
    public let rawLogit: Float
    public let rawProbability: Double

    public var id: Int { tokenID }

    public init(tokenID: Int, text: String, rawLogit: Float, rawProbability: Double) {
        self.tokenID = tokenID
        self.text = text
        self.rawLogit = rawLogit
        self.rawProbability = rawProbability
    }
}

public struct LogitObservation: Sendable, Equatable, Identifiable {
    public let step: Int
    public let candidates: [LogitCandidate]
    public let selectedTokenID: Int
    public let selectedText: String

    public var id: Int { step }

    public init(
        step: Int,
        candidates: [LogitCandidate],
        selectedTokenID: Int,
        selectedText: String
    ) {
        self.step = step
        self.candidates = candidates
        self.selectedTokenID = selectedTokenID
        self.selectedText = selectedText
    }
}

public enum RawLogitAnalyzer {
    public struct Candidate: Sendable, Equatable {
        public let tokenID: Int
        public let rawLogit: Float
        public let rawProbability: Double
    }

    public static func topCandidates(logits: [Float], limit: Int = 5) -> [Candidate] {
        guard limit > 0, let maximum = logits.max() else { return [] }
        let exponentials = logits.map { Darwin.exp(Double($0 - maximum)) }
        let total = exponentials.reduce(0, +)
        guard total.isFinite, total > 0 else { return [] }

        return logits.indices
            .sorted { logits[$0] > logits[$1] }
            .prefix(limit)
            .map { index in
                Candidate(
                    tokenID: index,
                    rawLogit: logits[index],
                    rawProbability: exponentials[index] / total
                )
            }
    }
}

/// Observe les logits réellement fournis au sampler sans modifier la génération.
/// La distribution est celle des logits bruts après pénalités, avant température et top-p.
public struct RawLogitObservationProcessor: LogitProcessor, @unchecked Sendable {
    private final class Storage: @unchecked Sendable {
        var candidates: [RawLogitAnalyzer.Candidate] = []
        var step = 0
    }

    private let storage: Storage
    private let decode: @Sendable ([Int]) -> String
    private let observation: @Sendable (LogitObservation) -> Void

    public init(
        decode: @escaping @Sendable ([Int]) -> String,
        observation: @escaping @Sendable (LogitObservation) -> Void
    ) {
        storage = Storage()
        self.decode = decode
        self.observation = observation
    }

    public mutating func prompt(_ prompt: MLXArray) {}

    public func process(logits: MLXArray) -> MLXArray {
        storage.candidates = RawLogitAnalyzer.topCandidates(
            logits: logits.asType(.float32).asArray(Float.self)
        )
        return logits
    }

    public mutating func didSample(token: MLXArray) {
        guard let selectedTokenID = token.asArray(Int.self).first else { return }
        storage.step += 1
        observation(
            LogitObservation(
                step: storage.step,
                candidates: storage.candidates.map {
                    LogitCandidate(
                        tokenID: $0.tokenID,
                        text: decode([$0.tokenID]),
                        rawLogit: $0.rawLogit,
                        rawProbability: $0.rawProbability
                    )
                },
                selectedTokenID: selectedTokenID,
                selectedText: decode([selectedTokenID])
            )
        )
    }

    public func copy() -> Self {
        Self(decode: decode, observation: observation)
    }
}

/// Surface publique vérifiée pour le spike T-046.
///
/// Le callback reçoit les logits après les `LogitProcessor` configurés, puis le token
/// choisi par le sampler officiel. Il ne reçoit pas la distribution intermédiaire
/// produite à l'intérieur de `TopPSampler` ou `CategoricalSampler`.
public struct ObservingLogitSampler: LogitSampler {
    private let wrapped: any LogitSampler
    private let observation: (MLXArray, MLXArray) -> Void

    public init(
        wrapped: any LogitSampler,
        observation: @escaping (MLXArray, MLXArray) -> Void
    ) {
        self.wrapped = wrapped
        self.observation = observation
    }

    public func sample(logits: MLXArray) -> MLXArray {
        let token = wrapped.sample(logits: logits)
        observation(logits, token)
        return token
    }
}

/// Sampler minimal prouvant qu'un candidat peut être forcé via l'API publique.
public struct ForcedTokenSampler: LogitSampler {
    public let tokenID: Int

    public init(tokenID: Int) {
        self.tokenID = tokenID
    }

    public func sample(logits: MLXArray) -> MLXArray {
        MLXArray(tokenID)
    }
}

public enum MLXLogitSpikeDecision: Sendable, Equatable {
    case exactRawLogitsAndChosenToken
    case unavailablePostSamplingDistribution

    public static let result: Set<Self> = [
        .exactRawLogitsAndChosenToken,
        .unavailablePostSamplingDistribution
    ]
}

public enum MLXSamplingSurface {
    public static func samplerName(temperature: Float, topP: Float, seed: UInt64?) -> String {
        let sampler = GenerateParameters(
            temperature: temperature,
            topP: topP,
            seed: seed
        ).sampler()
        return String(describing: type(of: sampler))
    }
}
