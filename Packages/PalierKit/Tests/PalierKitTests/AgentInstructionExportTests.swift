import Testing
@testable import PalierKit

@Suite("Export des instructions d’agent")
struct AgentInstructionExportTests {
    @Test("D14 sépare la tâche variable des cinq blocs stables")
    func separatesStableBlocks() throws {
        let catalog = try PromptTechniqueCatalogLoader().loadBundled()
        let blocks = catalog.blocs.sorted { $0.ordre < $1.ordre }.map(PromptComposerBlock.init)
        let value = AgentInstructionExporter().export(blocks: blocks)

        #expect(value.stableSections.map(\.id) == ["role", "contexte", "contraintes", "format", "exemples"])
        #expect(value.userMessage == blocks.first { $0.id == "tache" }?.text)
        #expect(!value.instructionsMarkdown.contains(value.userMessage))
    }

    @Test("Ordre et titres Markdown sont déterministes")
    func deterministicOrder() throws {
        let catalog = try PromptTechniqueCatalogLoader().loadBundled()
        let blocks = catalog.blocs.reversed().map(PromptComposerBlock.init)
        let value = AgentInstructionExporter().export(blocks: blocks)

        let role = try #require(value.instructionsMarkdown.range(of: "## Rôle"))
        let context = try #require(value.instructionsMarkdown.range(of: "## Contexte"))
        let constraints = try #require(value.instructionsMarkdown.range(of: "## Contraintes"))
        #expect(role.lowerBound < context.lowerBound)
        #expect(context.lowerBound < constraints.lowerBound)
    }

    @Test("L’échappement Markdown fait un aller-retour sans perte")
    func markdownRoundTrip() {
        let original = #"# Titre *important* — [lien] C:\temp\fichier `code` | valeur"#
        let escaped = AgentInstructionExporter.escapeMarkdown(original)

        #expect(escaped != original)
        #expect(AgentInstructionExporter.unescapeMarkdown(escaped) == original)
    }

    @Test("Un prompt non structuré reste exportable avec une explication")
    func unstructuredPrompt() {
        let value = AgentInstructionExporter().exportUnstructured("Réponds à ce message.")

        #expect(value.stableSections.isEmpty)
        #expect(value.userMessage == "Réponds à ce message.")
        #expect(value.notice != nil)
        #expect(value.fullMarkdown.contains("Réponds à ce message."))
    }
}
