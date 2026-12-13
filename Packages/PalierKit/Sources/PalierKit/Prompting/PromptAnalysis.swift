import Foundation
import Observation

public enum PromptBlockPresence: String, Sendable, Equatable {
    case present
    case absent
}

public struct PromptBlockAnalysis: Identifiable, Sendable, Equatable {
    public let id: String
    public let name: String
    public let colorHex: String
    public let presence: PromptBlockPresence
    public let explanation: String
    public let suggestion: String?
    public let techniqueID: String?
    public let techniqueName: String?
}

public struct PromptAlertAnalysis: Identifiable, Sendable, Equatable {
    public let id: String
    public let message: String
    public let explanation: String
    public let techniqueID: String?
    public let techniqueName: String?
}

public struct PromptAnalysisReport: Sendable, Equatable {
    public let prompt: String
    public let wordCount: Int
    public let blocks: [PromptBlockAnalysis]
    public let alerts: [PromptAlertAnalysis]

    public var presentBlocks: [PromptBlockAnalysis] { blocks.filter { $0.presence == .present } }
    public var absentBlocks: [PromptBlockAnalysis] { blocks.filter { $0.presence == .absent } }
}

public struct PromptComposerPrefill: Sendable, Equatable, Identifiable {
    public let sourcePrompt: String
    public let blockID: String
    public let suggestion: String
    public var id: String { "\(blockID)-\(sourcePrompt)-\(suggestion)" }

    public init(sourcePrompt: String, blockID: String, suggestion: String) {
        self.sourcePrompt = sourcePrompt
        self.blockID = blockID
        self.suggestion = suggestion
    }
}

public struct PromptRuleAnalyzer: Sendable {
    private let catalog: PromptTechniqueCatalog

    public init(catalog: PromptTechniqueCatalog) {
        self.catalog = catalog
    }

    public func analyze(_ prompt: String) -> PromptAnalysisReport {
        let blocks = catalog.blocs.sorted { $0.ordre < $1.ordre }.map { analyze($0, in: prompt) }
        let alerts = catalog.alertes.compactMap { analyze($0, in: prompt) }
        return PromptAnalysisReport(
            prompt: prompt,
            wordCount: Self.words(in: prompt).count,
            blocks: blocks,
            alerts: alerts
        )
    }

    private func analyze(_ block: PromptBlockDefinition, in prompt: String) -> PromptBlockAnalysis {
        let match = block.reglesDetection.motifs.lazy.compactMap { pattern -> (String, String)? in
            guard let range = firstNonNegatedMatch(pattern: pattern, in: prompt) else { return nil }
            return (String(prompt[range]), pattern)
        }.first

        if let match {
            return PromptBlockAnalysis(
                id: block.id,
                name: block.nom,
                colorHex: block.couleur,
                presence: .present,
                explanation: "Repéré grâce à « \(match.0) ».",
                suggestion: nil,
                techniqueID: nil,
                techniqueName: nil
            )
        }

        let technique = suggestedTechnique(for: block.id)
        return PromptBlockAnalysis(
            id: block.id,
            name: block.nom,
            colorHex: block.couleur,
            presence: .absent,
            explanation: "Aucun indice explicite de ce bloc n’a été repéré.",
            suggestion: block.reglesDetection.suggestion,
            techniqueID: technique?.id,
            techniqueName: technique?.nom
        )
    }

    private func analyze(_ alert: PromptAlertDefinition, in prompt: String) -> PromptAlertAnalysis? {
        if alert.type == "longueur", let maximum = alert.condition?.motsMax {
            let count = Self.words(in: prompt).count
            guard count > 0, count <= maximum else { return nil }
            return PromptAlertAnalysis(
                id: alert.id,
                message: alert.message,
                explanation: "Le prompt contient \(count) mot(s), pour un seuil de \(maximum).",
                techniqueID: "meta-prompt",
                techniqueName: catalog.technique(id: "meta-prompt")?.nom
            )
        }

        guard let matchedText = (alert.motifs ?? []).lazy.compactMap({ firstMatch(pattern: $0, in: prompt) }).first else {
            return nil
        }
        let techniqueID = alert.id == "question-fermee" || alert.id == "question-orientee"
            ? "question-ouverte" : nil
        return PromptAlertAnalysis(
            id: alert.id,
            message: alert.message,
            explanation: "Indice repéré : « \(String(prompt[matchedText])) ».",
            techniqueID: techniqueID,
            techniqueName: techniqueID.flatMap { catalog.technique(id: $0)?.nom }
        )
    }

    private func suggestedTechnique(for blockID: String) -> PromptTechniqueDefinition? {
        if let direct = catalog.techniques.first(where: { $0.blocs.contains(blockID) }) { return direct }
        // Le méta-prompt demande explicitement rôle et contexte, même si sa fiche catalogue
        // ne les déclare pas comme blocs requis pour sa propre formulation.
        if blockID == "role" || blockID == "contexte" { return catalog.technique(id: "meta-prompt") }
        return nil
    }

    private func firstMatch(pattern: String, in text: String) -> Range<String.Index>? {
        text.range(of: pattern, options: [.regularExpression, .caseInsensitive, .diacriticInsensitive])
    }

    private func firstNonNegatedMatch(pattern: String, in text: String) -> Range<String.Index>? {
        guard let expression = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return nil }
        let fullRange = NSRange(text.startIndex..., in: text)
        for result in expression.matches(in: text, range: fullRange) {
            guard let range = Range(result.range, in: text) else { continue }
            let prefixStart = text.index(range.lowerBound, offsetBy: -min(16, text.distance(from: text.startIndex, to: range.lowerBound)))
            let suffixEnd = text.index(range.upperBound, offsetBy: min(12, text.distance(from: range.upperBound, to: text.endIndex)))
            let prefix = String(text[prefixStart..<range.lowerBound])
            let suffix = String(text[range.upperBound..<suffixEnd])
            let explicitlyNegated = prefix.range(of: #"\bne\s+$"#, options: [.regularExpression, .caseInsensitive]) != nil
                && suffix.range(of: #"^\s*(pas|jamais)\b"#, options: [.regularExpression, .caseInsensitive]) != nil
            if !explicitlyNegated { return range }
        }
        return nil
    }

    private static func words(in text: String) -> [Substring] {
        text.split { !$0.isLetter && !$0.isNumber && $0 != "'" && $0 != "’" }
    }
}

@MainActor
@Observable
public final class PromptAnalysisStore {
    public var prompt: String {
        didSet { report = analyzer.analyze(prompt) }
    }
    public private(set) var report: PromptAnalysisReport

    @ObservationIgnored private let analyzer: PromptRuleAnalyzer

    public static func live() -> PromptAnalysisStore {
        guard let catalog = try? PromptTechniqueCatalogLoader().loadBundled() else {
            preconditionFailure("Le catalogue pédagogique embarqué doit être valide.")
        }
        return PromptAnalysisStore(catalog: catalog)
    }

    public init(
        catalog: PromptTechniqueCatalog,
        prompt: String = "Fais un courrier pour un usager en retard."
    ) {
        analyzer = PromptRuleAnalyzer(catalog: catalog)
        self.prompt = prompt
        report = analyzer.analyze(prompt)
    }

    public func prefill(for block: PromptBlockAnalysis) -> PromptComposerPrefill? {
        guard block.presence == .absent, let suggestion = block.suggestion else { return nil }
        return PromptComposerPrefill(sourcePrompt: prompt, blockID: block.id, suggestion: suggestion)
    }
}
