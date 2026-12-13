import Testing
@testable import PalierKit

@Suite("Régie des démonstrations")
struct DemoOperatorGuideTests {
    @Test("Les fiches D1 à D14 et le bonus sont disponibles hors ligne")
    func containsAllScenarios() {
        #expect(DemoOperatorGuide.scenarios.map(\.id) == ["D1", "D2", "D3", "D4", "D5", "D6", "D7", "D8", "Bonus", "D9", "D10", "D11", "D12", "D13", "D14"])
        #expect(Set(DemoOperatorGuide.scenarios.map(\.id)).count == 15)
    }

    @Test("Chaque fiche contient réglages, entrée, déroulé et repli documenté")
    func scenariosAreComplete() {
        for scenario in DemoOperatorGuide.scenarios {
            #expect(!scenario.settings.isEmpty)
            #expect(!scenario.exactInputs.isEmpty)
            #expect(!scenario.steps.isEmpty)
            #expect(!scenario.observations.isEmpty)
            #expect(!scenario.fallback.isEmpty)
            #expect(scenario.fallbackAssetLocation.contains("Replis/"))
            #expect(!scenario.palierFunctions.isEmpty || ["D9", "D10", "D11", "D12", "D13", "D14"].contains(scenario.id))
        }
    }

    @Test("La checklist couvre confidentialité, agent et secours")
    func checklistIsComplete() {
        let checklist = DemoOperatorGuide.preparationChecklist.joined(separator: " ")
        #expect(checklist.contains("entraînement"))
        #expect(checklist.contains("agent"))
        #expect(checklist.contains("captures ou vidéos"))
        #expect(checklist.contains("message réel"))
    }
}
