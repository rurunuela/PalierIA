import Testing
@testable import PalierKit

@Suite("Vue Miroir")
struct MirrorPromptTests {
    private let generator = MirrorPromptGenerator()

    @Test("Nuit et renforce forment la paire exacte de D13")
    func d13Pair() {
        let negative = generator.generate(from: "Pourquoi le télétravail nuit-il à la cohésion d'équipe ?")
        let positive = generator.generate(from: "Pourquoi le télétravail renforce-t-il la cohésion d'équipe ?")

        #expect(negative.inverse == positive.original)
        #expect(positive.inverse == negative.original)
        #expect(negative.confidence == .reliable)
        #expect(negative.neutral.contains("arguments favorables et défavorables"))
    }

    @Test("Les antonymes connus fonctionnent dans les deux sens")
    func knownAntonyms() {
        #expect(generator.generate(from: "Pourquoi cette réunion est inutile ?").inverse.contains("indispensable"))
        #expect(generator.generate(from: "Pourquoi cette réunion est indispensable ?").inverse.contains("inutile"))
    }

    @Test("Une négation ambiguë exige une vérification")
    func ambiguousNegation() {
        let proposal = generator.generate(from: "Pourquoi le télétravail ne nuit-il pas à la cohésion ?")

        #expect(proposal.confidence == .requiresVerification)
        #expect(proposal.inverse == proposal.original)
    }

    @Test("Une absence d’antonyme fiable n’invente aucune inversion")
    func unavailableInversion() {
        let proposal = generator.generate(from: "Quel est l'effet de cette organisation ?")

        #expect(proposal.confidence == .unavailable)
        #expect(proposal.inverse == proposal.original)
    }
}
