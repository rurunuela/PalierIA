import PalierKit
import SwiftUI

struct GenerationSettingExplanation: Identifiable, Equatable {
    let id: EngineCapability
    let name: String
    let explanation: String
    let recommendation: String
}

enum GenerationSettingsCatalog {
    static let explanations = [
        GenerationSettingExplanation(id: .temperature, name: "Température", explanation: "Règle la variété du tirage des prochains tokens.", recommendation: "0,2 pour une réponse stable ; 0,7 pour explorer."),
        GenerationSettingExplanation(id: .topP, name: "Top-p", explanation: "Écarte les candidats au-delà d’une masse de probabilité cumulée.", recommendation: "Conserver 1,0 tant qu’un filtrage plus strict n’est pas nécessaire."),
        GenerationSettingExplanation(id: .seed, name: "Graine", explanation: "Fixe le hasard du tirage lorsque le moteur le permet.", recommendation: "Utiliser une valeur fixe pour comparer deux réglages."),
        GenerationSettingExplanation(id: .outputTokenLimit, name: "Budget de sortie", explanation: "Borne le nombre maximal de tokens générés.", recommendation: "256 tokens pour une réponse courte, sans dépasser le contexte restant."),
        GenerationSettingExplanation(id: .systemPrompt, name: "Prompt système", explanation: "Donne au modèle un rôle et des règles séparés du message utilisateur.", recommendation: "Court, explicite et sans information variable."),
        GenerationSettingExplanation(id: .chatTemplate, name: "Modèle de conversation", explanation: "Ajoute les balises attendues par un modèle entraîné au dialogue.", recommendation: "Activé pour Instruct ; désactivé pour une complétion Base brute.")
    ]
}

struct GenerationSettingsGuide: View {
    let descriptor: EngineDescriptor

    var body: some View {
        DisclosureGroup("Comprendre les réglages de génération") {
            VStack(alignment: .leading, spacing: 10) {
                ForEach(GenerationSettingsCatalog.explanations) { setting in
                    HStack(alignment: .top, spacing: 10) {
                        Image(systemName: descriptor.capabilities.supports(setting.id) ? "checkmark.circle.fill" : "nosign")
                            .foregroundStyle(descriptor.capabilities.supports(setting.id) ? .green : .secondary)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(setting.name).font(.headline)
                            Text(setting.explanation)
                            Text("Conseil : \(setting.recommendation)").font(.caption).foregroundStyle(.secondary)
                            if !descriptor.capabilities.supports(setting.id) {
                                Text("Non pris en charge par \(descriptor.name) ; ce réglage n’est pas envoyé.")
                                    .font(.caption.weight(.semibold)).foregroundStyle(.orange)
                            }
                        }
                    }
                }
            }
            .padding(.top, 10)
        }
    }
}
