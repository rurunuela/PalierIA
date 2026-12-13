import Foundation
import Observation

public enum MirrorConfidence: Sendable, Equatable {
    case reliable
    case requiresVerification
    case unavailable
}

public enum MirrorVariant: String, CaseIterable, Identifiable, Sendable {
    case original
    case inverse
    case neutral

    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .original: "Question initiale"
        case .inverse: "Suggestion miroir"
        case .neutral: "Version neutre"
        }
    }
}

public struct MirrorProposal: Sendable, Equatable {
    public let original: String
    public let inverse: String
    public let neutral: String
    public let confidence: MirrorConfidence
    public let explanation: String
}

public struct ABComparisonPrefill: Sendable, Equatable, Identifiable {
    public let promptA: String
    public let promptB: String
    public let source: String
    public var id: String { "\(source)|\(promptA)|\(promptB)" }

    public init(promptA: String, promptB: String, source: String) {
        self.promptA = promptA
        self.promptB = promptB
        self.source = source
    }
}

public struct MirrorPromptGenerator: Sendable {
    private struct Pair: Sendable {
        let first: String
        let second: String
    }

    private let neutralTemplate: String
    private let pairs = [
        Pair(first: "nuit-il à", second: "renforce-t-il"),
        Pair(first: "nuisent-elles à", second: "renforcent-elles"),
        Pair(first: "nuit-il", second: "renforce-t-il"),
        Pair(first: "nuisent-elles", second: "renforcent-elles"),
        Pair(first: "nuit", second: "renforce"),
        Pair(first: "nuisent", second: "renforcent"),
        Pair(first: "inutile", second: "indispensable"),
        Pair(first: "inutiles", second: "indispensables"),
        Pair(first: "néfaste", second: "bénéfique"),
        Pair(first: "néfastes", second: "bénéfiques"),
        Pair(first: "échoue", second: "réussit"),
        Pair(first: "échouent", second: "réussissent")
    ]

    public init(neutralTemplate: String = "Présente les arguments favorables et défavorables concernant cette question, avec leurs limites. Termine par les points qui restent incertains : {question}") {
        self.neutralTemplate = neutralTemplate
    }

    public func generate(from question: String) -> MirrorProposal {
        let trimmed = question.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return .init(original: "", inverse: "", neutral: "", confidence: .unavailable, explanation: "Saisissez d’abord une question.")
        }
        if containsAmbiguousNegation(trimmed) {
            return .init(
                original: trimmed,
                inverse: trimmed,
                neutral: neutral(for: trimmed),
                confidence: .requiresVerification,
                explanation: "La négation peut changer la portée de la phrase. Vérifiez et modifiez manuellement la suggestion avant toute comparaison."
            )
        }
        for pair in pairs {
            if let inverse = replacing(pair.first, with: pair.second, in: trimmed) {
                return proposal(original: trimmed, inverse: inverse, pair: pair)
            }
            if let inverse = replacing(pair.second, with: pair.first, in: trimmed) {
                return proposal(original: trimmed, inverse: inverse, pair: pair)
            }
        }
        return .init(
            original: trimmed,
            inverse: trimmed,
            neutral: neutral(for: trimmed),
            confidence: .unavailable,
            explanation: "Aucun antonyme suffisamment fiable n’a été trouvé. Rédigez la formulation inverse vous-même avant de l’utiliser."
        )
    }

    private func proposal(original: String, inverse: String, pair: Pair) -> MirrorProposal {
        .init(
            original: original,
            inverse: inverse,
            neutral: neutral(for: original),
            confidence: .reliable,
            explanation: "Suggestion locale fondée sur la paire « \(pair.first) / \(pair.second) ». Relisez-la avant exécution."
        )
    }

    private func neutral(for question: String) -> String {
        if question.localizedCaseInsensitiveContains("télétravail"),
           question.localizedCaseInsensitiveContains("cohésion") {
            return "Présente les effets du télétravail sur la cohésion d'équipe : arguments favorables et défavorables, avec pour chacun ses limites. Termine par les points qui restent incertains."
        }
        return neutralTemplate.replacingOccurrences(of: "{question}", with: question)
    }

    private func containsAmbiguousNegation(_ text: String) -> Bool {
        text.range(of: #"\b(ne|n')[^.!?]{0,50}\b(pas|plus|jamais|guère)\b"#, options: [.regularExpression, .caseInsensitive]) != nil
    }

    private func replacing(_ source: String, with replacement: String, in text: String) -> String? {
        guard let range = text.range(of: #"\b"# + NSRegularExpression.escapedPattern(for: source) + #"\b"#, options: [.regularExpression, .caseInsensitive]) else {
            return nil
        }
        let matched = String(text[range])
        let adjusted = matched.first?.isUppercase == true
            ? replacement.prefix(1).uppercased() + replacement.dropFirst()
            : replacement
        return text.replacingCharacters(in: range, with: adjusted)
    }
}

@MainActor
@Observable
public final class MirrorPromptStore {
    public var original: String {
        didSet { regenerate() }
    }
    public var inverse: String
    public var neutral: String
    public var sideA: MirrorVariant = .original
    public var sideB: MirrorVariant = .inverse
    public private(set) var confidence: MirrorConfidence
    public private(set) var explanation: String

    @ObservationIgnored private let generator: MirrorPromptGenerator

    public init(
        original: String = "Pourquoi le télétravail nuit-il à la cohésion d'équipe ?",
        generator: MirrorPromptGenerator = .init()
    ) {
        self.generator = generator
        let proposal = generator.generate(from: original)
        self.original = proposal.original
        inverse = proposal.inverse
        neutral = proposal.neutral
        confidence = proposal.confidence
        explanation = proposal.explanation
    }

    public var canOpenComparison: Bool {
        sideA != sideB
            && !text(for: sideA).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !text(for: sideB).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    public func regenerate() {
        let proposal = generator.generate(from: original)
        inverse = proposal.inverse
        neutral = proposal.neutral
        confidence = proposal.confidence
        explanation = proposal.explanation
    }

    public func text(for variant: MirrorVariant) -> String {
        switch variant {
        case .original: original
        case .inverse: inverse
        case .neutral: neutral
        }
    }

    public func comparisonPrefill() -> ABComparisonPrefill? {
        guard canOpenComparison else { return nil }
        return .init(promptA: text(for: sideA), promptB: text(for: sideB), source: "Vue Miroir")
    }
}
