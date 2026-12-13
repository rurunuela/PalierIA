import Observation
import SwiftUI

struct DiagnosticHelpSection: Equatable, Identifiable {
    let title: String
    let body: String

    var id: String { title }
}

enum DiagnosticHelpTopic: String, CaseIterable, Identifiable {
    case machine
    case apple
    case privateCloudCompute
    case mlx
    case measurements
    case resources

    var id: String { rawValue }

    var title: String {
        switch self {
        case .machine: "Diagnostic du Mac"
        case .apple: "Apple Intelligence sur l’appareil"
        case .privateCloudCompute: "Apple Intelligence cloud"
        case .mlx: "MLX et modèles locaux"
        case .measurements: "Tokens et mesures"
        case .resources: "Ressources et performances"
        }
    }

    var sections: [DiagnosticHelpSection] {
        switch self {
        case .machine:
            [
                .init(title: "Pourquoi ces informations ?", body: "La version de macOS détermine les API disponibles. La puce Apple Silicon permet MLX et la mémoire limite la taille des modèles utilisables."),
                .init(title: "Compatibilité et disponibilité", body: "Un Mac compatible ne garantit pas qu’un modèle soit prêt : Apple Intelligence peut être désactivé et un modèle MLX peut ne pas être téléchargé.")
            ]
        case .apple:
            [
                .init(title: "Apple Intelligence", body: "Foundation Models donne accès au modèle de langage fourni par macOS. Le test est exécuté localement et peut fonctionner hors ligne lorsque le modèle est prêt."),
                .init(title: "Contexte et langues", body: "La fenêtre de contexte est la quantité maximale de tokens traitée. La disponibilité dépend du Mac, des réglages Apple Intelligence et du téléchargement système du modèle."),
                .init(title: "Confidentialité", body: "Le prompt de ce test reste sur le Mac et n’est pas transmis à un service tiers.")
            ]
        case .privateCloudCompute:
            [
                .init(title: "Private Cloud Compute", body: "PCC exécute certaines requêtes Apple Intelligence sur des serveurs Apple conçus pour protéger les données. Contrairement au modèle local, il nécessite le réseau."),
                .init(title: "Capacités et limites", body: "Le contexte, le raisonnement et les quotas peuvent différer du modèle local. L’utilisation applicative nécessite macOS 27 et un entitlement accordé par Apple."),
                .init(title: "Ce diagnostic", body: "La carte vérifie uniquement la disponibilité déclarée par le système. Elle ne crée aucune session et n’envoie aucune donnée.")
            ]
        case .mlx:
            [
                .init(title: "Framework et modèle", body: "MLX est le framework de calcul optimisé pour Apple Silicon. Le modèle contient les poids ; le tokenizer transforme le texte en tokens et applique le gabarit de conversation."),
                .init(title: "Téléchargement et cache", body: "Le modèle est téléchargé uniquement après une action explicite, puis conservé dans le cache local. Plusieurs modèles peuvent être installés, mais un seul est chargé en mémoire."),
                .init(title: "SmolLM de diagnostic", body: "Ce petit modèle quantifié vérifie rapidement la chaîne MLX. Sa taille réduit la mémoire utilisée, au prix de capacités et de performances linguistiques limitées, surtout en français.")
            ]
        case .measurements:
            [
                .init(title: "Token et contexte", body: "Un token est une unité de texte. La fenêtre de contexte inclut le prompt, le gabarit de conversation et la réponse en cours."),
                .init(title: "Mesure exacte ou estimation", body: "Une mesure exacte vient du tokenizer ou du moteur. Une estimation est calculée sans tokenizer identique et doit être interprétée comme un ordre de grandeur."),
                .init(title: "Latence et débit", body: "La latence mesure une durée. Le débit MLX divise les tokens générés par la durée de génération ; le chargement du modèle est mesuré séparément.")
            ]
        case .resources:
            [
                .init(title: "Signaux observés", body: "La carte utilise l’état thermique public de macOS, le mode économie d’énergie, les cœurs actifs, la mémoire du processus et une charge CPU échantillonnée."),
                .init(title: "Indice, pas preuve", body: "Un état thermique sérieux associé à une baisse du débit peut indiquer une limitation, mais l’application ne mesure ni la fréquence CPU/GPU ni une causalité directe."),
                .init(title: "Réagir", body: "Laissez refroidir le Mac, fermez les applications gourmandes, désactivez le mode économie d’énergie ou choisissez un modèle MLX plus léger.")
            ]
        }
    }
}

@MainActor
@Observable
final class DiagnosticHelpRouter {
    private(set) var presentedTopic: DiagnosticHelpTopic?

    func present(_ topic: DiagnosticHelpTopic) {
        presentedTopic = topic
    }

    func dismiss() {
        presentedTopic = nil
    }
}

struct DiagnosticHelpButton: View {
    let topic: DiagnosticHelpTopic
    let router: DiagnosticHelpRouter

    var body: some View {
        Button {
            router.present(topic)
        } label: {
            Image(systemName: "info.circle")
        }
        .buttonStyle(.plain)
        .font(.title3)
        .foregroundStyle(.secondary)
        .help("En savoir plus sur \(topic.title)")
        .accessibilityLabel("Aide : \(topic.title)")
        .accessibilityHint("Ouvre une documentation contextuelle sans quitter le diagnostic.")
        .popover(isPresented: isPresented) {
            DiagnosticHelpPopover(topic: topic)
        }
    }

    private var isPresented: Binding<Bool> {
        Binding(
            get: { router.presentedTopic == topic },
            set: { value in if !value { router.dismiss() } }
        )
    }
}

private struct DiagnosticHelpPopover: View {
    let topic: DiagnosticHelpTopic

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Label(topic.title, systemImage: "info.circle.fill")
                    .font(.title2.weight(.semibold)).foregroundStyle(.teal)
                ForEach(topic.sections) { section in
                    VStack(alignment: .leading, spacing: 5) {
                        Text(section.title).font(.headline)
                        Text(section.body).font(.body).foregroundStyle(.secondary)
                            .textSelection(.enabled)
                    }
                }
            }
            .padding(22)
        }
        .frame(width: 440, height: 360)
    }
}
