import Foundation

public struct PromptTechniqueCatalog: Decodable, Sendable, Equatable {
    public let version: Int
    public let langue: String
    public let titre: String
    public let miseAJour: String
    public let auteur: String
    public let sources: [CatalogSource]
    public let notes: [String]
    public let blocs: [PromptBlockDefinition]
    public let alertes: [PromptAlertDefinition]
    public let techniques: [PromptTechniqueDefinition]
    public let escalierDemo: StaircaseDemo

    public func block(id: String) -> PromptBlockDefinition? {
        blocs.first { $0.id == id }
    }

    public func technique(id: String) -> PromptTechniqueDefinition? {
        techniques.first { $0.id == id }
    }
}

public struct CatalogSource: Decodable, Sendable, Equatable {
    public let nom: String
    public let url: URL
    public let licence: String
    public let usage: String
}

public struct PromptBlockDefinition: Decodable, Sendable, Equatable, Identifiable {
    public let id: String
    public let nom: String
    public let couleur: String
    public let ordre: Int
    public let question: String
    public let aide: String
    public let exemple: String
    public let obligatoire: Bool?
    public let reglesDetection: DetectionRules
}

public struct DetectionRules: Decodable, Sendable, Equatable {
    public let motifs: [String]
    public let suggestion: String
}

public struct PromptAlertDefinition: Decodable, Sendable, Equatable, Identifiable {
    public let id: String
    public let type: String
    public let condition: AlertCondition?
    public let motifs: [String]?
    public let message: String
}

public struct AlertCondition: Decodable, Sendable, Equatable {
    public let motsMax: Int?
}

public struct PromptTechniqueDefinition: Decodable, Sendable, Equatable, Identifiable {
    public let id: String
    public let nom: String
    public let nomTechnique: String
    public let niveau: String
    public let resume: String
    public let quandUtiliser: String
    public let quandEviter: String
    public let blocs: [String]
    public let gabarit: String
    public let avant: String
    public let apres: String
    public let attendu: String?
    public let slide: String
    public let demo: String?
    public let source: String?
}

public struct StaircaseDemo: Decodable, Sendable, Equatable, Identifiable {
    public let id: String
    public let titre: String
    public let paliers: [StaircaseStep]

    public init(id: String, titre: String, paliers: [StaircaseStep]) {
        self.id = id
        self.titre = titre
        self.paliers = paliers
    }
}

public struct StaircaseStep: Decodable, Sendable, Equatable, Identifiable {
    public let palier: Int
    public let blocs: [String]
    public let prompt: String

    public var id: Int { palier }

    public init(palier: Int, blocs: [String], prompt: String) {
        self.palier = palier
        self.blocs = blocs
        self.prompt = prompt
    }
}

public enum PromptTechniqueCatalogError: Error, LocalizedError, Sendable, Equatable {
    case missingBundledResource
    case unreadableCatalog
    case unsupportedVersion(Int)
    case unsupportedLanguage(String)
    case duplicateIdentifier(kind: String, id: String)
    case duplicateBlockOrder(Int)
    case unknownBlock(reference: String, owner: String)
    case invalidColor(block: String, value: String)
    case invalidPattern(owner: String, pattern: String)
    case invalidStaircase(String)

    public var errorDescription: String? {
        switch self {
        case .missingBundledResource:
            "Le catalogue techniques.fr.json est absent des ressources de l’application."
        case .unreadableCatalog:
            "Le catalogue pédagogique est illisible ou incomplet."
        case let .unsupportedVersion(version):
            "La version \(version) du catalogue n’est pas prise en charge."
        case let .unsupportedLanguage(language):
            "La langue \(language) du catalogue n’est pas prise en charge."
        case let .duplicateIdentifier(kind, id):
            "L’identifiant \(id) est présent plusieurs fois dans \(kind)."
        case let .duplicateBlockOrder(order):
            "Plusieurs blocs utilisent l’ordre \(order)."
        case let .unknownBlock(reference, owner):
            "\(owner) référence le bloc inconnu \(reference)."
        case let .invalidColor(block, value):
            "La couleur \(value) du bloc \(block) n’est pas un code hexadécimal valide."
        case let .invalidPattern(owner, pattern):
            "Le motif de détection \(pattern) est invalide dans \(owner)."
        case let .invalidStaircase(reason):
            "La démonstration Escalier est invalide : \(reason)"
        }
    }
}

public struct PromptTechniqueCatalogLoader: Sendable {
    public init() {}

    public func loadBundled() throws -> PromptTechniqueCatalog {
        try load(data: bundledData())
    }

    public func bundledData() throws -> Data {
        guard let url = Bundle.module.url(forResource: "techniques.fr", withExtension: "json") else {
            throw PromptTechniqueCatalogError.missingBundledResource
        }
        do {
            return try Data(contentsOf: url)
        } catch {
            throw PromptTechniqueCatalogError.unreadableCatalog
        }
    }

    public func load(data: Data) throws -> PromptTechniqueCatalog {
        let catalog: PromptTechniqueCatalog
        do {
            let decoder = JSONDecoder()
            decoder.keyDecodingStrategy = .convertFromSnakeCase
            catalog = try decoder.decode(PromptTechniqueCatalog.self, from: data)
        } catch {
            throw PromptTechniqueCatalogError.unreadableCatalog
        }
        try validate(catalog)
        return catalog
    }

    public func validate(_ catalog: PromptTechniqueCatalog) throws {
        guard catalog.version == 1 else {
            throw PromptTechniqueCatalogError.unsupportedVersion(catalog.version)
        }
        guard catalog.langue == "fr-FR" else {
            throw PromptTechniqueCatalogError.unsupportedLanguage(catalog.langue)
        }

        try validateUnique(catalog.blocs.map(\.id), kind: "les blocs")
        try validateUnique(catalog.techniques.map(\.id), kind: "les techniques")
        try validateUnique(catalog.alertes.map(\.id), kind: "les alertes")
        try validateUnique(catalog.escalierDemo.paliers.map { String($0.palier) }, kind: "les paliers")

        let blockIDs = Set(catalog.blocs.map(\.id))
        let orders = catalog.blocs.map(\.ordre)
        if let duplicateOrder = firstDuplicate(in: orders) {
            throw PromptTechniqueCatalogError.duplicateBlockOrder(duplicateOrder)
        }

        for block in catalog.blocs {
            guard block.couleur.range(of: #"^#[0-9A-Fa-f]{6}$"#, options: .regularExpression) != nil else {
                throw PromptTechniqueCatalogError.invalidColor(block: block.id, value: block.couleur)
            }
            try validatePatterns(block.reglesDetection.motifs, owner: "le bloc \(block.id)")
        }
        for alert in catalog.alertes {
            try validatePatterns(alert.motifs ?? [], owner: "l’alerte \(alert.id)")
        }
        for technique in catalog.techniques {
            try validateReferences(technique.blocs, blockIDs: blockIDs, owner: "La technique \(technique.id)")
        }
        try validateStaircase(catalog.escalierDemo, blockIDs: blockIDs)
    }

    private func validateUnique<T: Hashable>(_ values: [T], kind: String) throws {
        if let duplicate = firstDuplicate(in: values) {
            throw PromptTechniqueCatalogError.duplicateIdentifier(kind: kind, id: String(describing: duplicate))
        }
    }

    private func firstDuplicate<T: Hashable>(in values: [T]) -> T? {
        var seen: Set<T> = []
        return values.first { !seen.insert($0).inserted }
    }

    private func validateReferences(_ references: [String], blockIDs: Set<String>, owner: String) throws {
        if let unknown = references.first(where: { !blockIDs.contains($0) }) {
            throw PromptTechniqueCatalogError.unknownBlock(reference: unknown, owner: owner)
        }
    }

    private func validatePatterns(_ patterns: [String], owner: String) throws {
        for pattern in patterns {
            do { _ = try NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) }
            catch { throw PromptTechniqueCatalogError.invalidPattern(owner: owner, pattern: pattern) }
        }
    }

    private func validateStaircase(_ staircase: StaircaseDemo, blockIDs: Set<String>) throws {
        guard staircase.paliers.map(\.palier) == Array(0..<staircase.paliers.count), staircase.paliers.count == 6 else {
            throw PromptTechniqueCatalogError.invalidStaircase("les six paliers doivent être numérotés de 0 à 5.")
        }
        var previousBlocks: [String] = []
        for step in staircase.paliers {
            guard !step.prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                throw PromptTechniqueCatalogError.invalidStaircase("le palier \(step.palier) ne contient aucun prompt.")
            }
            try validateReferences(step.blocs, blockIDs: blockIDs, owner: "Le palier \(step.palier)")
            let currentBlockSet = Set(step.blocs)
            let previousBlockSet = Set(previousBlocks)
            guard currentBlockSet.count == step.blocs.count,
                  step.blocs.count == previousBlocks.count + 1,
                  previousBlockSet.isSubset(of: currentBlockSet) else {
                throw PromptTechniqueCatalogError.invalidStaircase("le palier \(step.palier) doit ajouter exactement un bloc.")
            }
            previousBlocks = step.blocs
        }
    }
}
