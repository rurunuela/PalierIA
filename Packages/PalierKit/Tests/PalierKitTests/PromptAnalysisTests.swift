import Testing
@testable import PalierKit

@Suite("Analyse locale des prompts")
struct PromptAnalysisTests {
    private func analyzer() throws -> PromptRuleAnalyzer {
        PromptRuleAnalyzer(catalog: try PromptTechniqueCatalogLoader().loadBundled())
    }

    @Test("Le prompt D11 ne prétend détecter que la tâche explicite")
    func d11Prompt() throws {
        let report = try analyzer().analyze("Fais un courrier pour un usager en retard.")

        #expect(report.presentBlocks.map(\.id) == ["tache"])
        #expect(report.alerts.contains { $0.id == "trop-court" })
    }

    @Test("Les deux formulations orientées de D13 sont expliquées")
    func d13Alerts() throws {
        let oriented = try analyzer().analyze("Pourquoi le télétravail nuit-il à la cohésion d'équipe ?")
        let closed = try analyzer().analyze("J'ai raison de penser que les réunions en présentiel sont inutiles ?")

        #expect(oriented.alerts.contains { $0.id == "question-orientee" })
        #expect(closed.alerts.contains { $0.id == "question-fermee" })
        #expect(oriented.alerts.first { $0.id == "question-orientee" }?.techniqueID == "question-ouverte")
        #expect(closed.alerts.first { $0.id == "question-fermee" }?.techniqueID == "question-ouverte")
    }

    @Test("La casse et les accents ne gênent pas la détection")
    func accentsAndCase() throws {
        let report = try analyzer().analyze("ÉCRIS une synthèse sous forme de tableau.")

        #expect(report.presentBlocks.contains { $0.id == "tache" })
        #expect(report.presentBlocks.contains { $0.id == "format" })
    }

    @Test("Un verbe explicitement nié ne devient pas une tâche")
    func negatedVerb() throws {
        let report = try analyzer().analyze("Ne rédige pas de réponse.")

        #expect(!report.presentBlocks.contains { $0.id == "tache" })
    }

    @Test("Une phrase sans indice ne produit aucun faux bloc")
    func noFalsePositive() throws {
        let report = try analyzer().analyze("Bonjour et merci pour votre message.")

        #expect(report.presentBlocks.isEmpty)
    }

    @Test("Chaque bloc absent propose une technique traçable et un préremplissage")
    @MainActor
    func suggestionsReferenceCatalog() throws {
        let catalog = try PromptTechniqueCatalogLoader().loadBundled()
        let store = PromptAnalysisStore(catalog: catalog, prompt: "Fais un courrier.")

        for block in store.report.absentBlocks {
            #expect(block.techniqueID != nil)
            #expect(block.techniqueID.flatMap { catalog.technique(id: $0) } != nil)
            #expect(store.prefill(for: block)?.sourcePrompt == "Fais un courrier.")
        }
    }
}
