import Foundation
import PalierKit
import SwiftUI

struct ExecutionInspectorReport {
    struct Item: Identifiable {
        let id: String
        let title: String
        let value: String
        let qualification: MetricQualification
        let help: String
    }

    let identity: [Item]
    let tokens: [Item]
    let performance: [Item]
    let settings: [Item]
    let resources: [Item]

    init(execution: PromptExecution, descriptor: EngineDescriptor) {
        identity = [
            Item(id: "engine", title: "Moteur", value: descriptor.name, qualification: .exact, help: "Moteur et révision ayant réellement produit cette réponse."),
            Item(id: "revision", title: "Révision", value: execution.engine.revision ?? "Système", qualification: execution.engine.revision == nil ? .notProvided : .exact, help: "Révision figée du modèle lorsqu’elle est publiée."),
            Item(id: "destination", title: "Destination", value: Self.destination(descriptor), qualification: .exact, help: "Lieu où le prompt a été traité.")
        ]
        tokens = [
            Self.tokenItem("input", "Entrée", execution.tokens.input),
            Self.optionalTokenItem("output", "Sortie", execution.tokens.output),
            Self.optionalTokenItem("reasoning", "Raisonnement", execution.tokens.reasoning),
            Self.optionalTokenItem("cache", "Entrée en cache", execution.tokens.cachedInput)
        ]
        performance = [
            Item(id: "first-token", title: "Premier token", value: execution.timing.timeToFirstToken.map(DiagnosticFormatting.duration) ?? "Non fourni", qualification: execution.timing.timeToFirstToken == nil ? .notProvided : .measured, help: "Temps écoulé avant le début visible de la réponse."),
            Item(id: "duration", title: "Durée totale", value: DiagnosticFormatting.duration(execution.timing.total), qualification: .measured, help: "Chargement éventuel et génération. Le réseau est inclus pour un moteur cloud."),
            Item(id: "throughput", title: "Débit", value: Self.throughput(execution), qualification: execution.tokens.output == nil ? .notProvided : .measured, help: "Nombre de tokens de sortie divisé par le temps de génération."),
            Item(id: "context", title: "Fenêtre de contexte", value: descriptor.contextWindow.count > 0 ? "\(descriptor.contextWindow.count) tokens" : "Non fournie", qualification: descriptor.contextWindow.count == 0 ? .notProvided : (descriptor.contextWindow.accuracy == .exact ? .exact : .estimated), help: "Capacité maximale annoncée pour l’entrée et la sortie réunies."),
            Self.costItem(execution, descriptor: descriptor)
        ]
        settings = Self.settings(execution.settings)
        resources = Self.resources(execution, descriptor: descriptor)
    }

    private static func tokenItem(_ id: String, _ title: String, _ value: TokenMeasurement) -> Item {
        Item(id: id, title: title, value: "\(value.count) tokens", qualification: value.accuracy == .exact ? .exact : .estimated, help: "Comptage fourni ou calculé pour cette exécution.")
    }

    private static func optionalTokenItem(_ id: String, _ title: String, _ value: TokenMeasurement?) -> Item {
        guard let value else { return Item(id: id, title: title, value: "Non fourni", qualification: .notProvided, help: "Ce moteur ne fournit pas cette mesure.") }
        return tokenItem(id, title, value)
    }

    private static func settings(_ value: GenerationSettings) -> [Item] {
        [
            Item(id: "temperature", title: "Température", value: value.temperature?.formatted(.number.precision(.fractionLength(2))) ?? "Non fournie", qualification: value.temperature == nil ? .notProvided : .exact, help: "Valeur effectivement enregistrée pour cette exécution."),
            Item(id: "top-p", title: "Top-p", value: value.topP?.formatted(.number.precision(.fractionLength(2))) ?? "Non fourni", qualification: value.topP == nil ? .notProvided : .exact, help: "Seuil de masse de probabilité demandé."),
            Item(id: "seed", title: "Graine", value: value.seed?.formatted() ?? "Non fournie", qualification: value.seed == nil ? .notProvided : .exact, help: "Graine demandée pour rendre le tirage reproductible."),
            Item(id: "output-budget", title: "Sortie maximale appliquée", value: value.maximumOutputTokens.map { "\($0) tokens" } ?? "Non fournie", qualification: value.maximumOutputTokens == nil ? .notProvided : .exact, help: "Budget effectivement appliqué. Il peut être inférieur à la valeur demandée si la fenêtre de contexte l’impose.")
        ]
    }

    private static func resources(_ execution: PromptExecution, descriptor: EngineDescriptor) -> [Item] {
        guard descriptor.dataDestination == .device else {
            return [Item(id: "resources", title: "Ressources locales", value: "Non applicable", qualification: .notApplicable, help: "La mémoire et l’état thermique ne sont observables que pour une exécution locale.")]
        }
        guard let value = execution.resourceMetrics else {
            return [Item(id: "resources", title: "Ressources locales", value: "Non fournies", qualification: .notProvided, help: "Aucun échantillon mémoire ou thermique n’a été enregistré.")]
        }
        let before = ByteCountFormatter.string(fromByteCount: Int64(value.memoryBeforeBytes), countStyle: .memory)
        let after = ByteCountFormatter.string(fromByteCount: Int64(value.memoryAfterBytes), countStyle: .memory)
        let delta = Int64(value.memoryAfterBytes) - Int64(value.memoryBeforeBytes)
        let deltaText = ByteCountFormatter.string(fromByteCount: delta, countStyle: .memory)
        var items = [
            Item(id: "memory", title: "Mémoire avant → après", value: "\(before) → \(after) (delta \(deltaText))", qualification: .measured, help: "Deux échantillons et leur delta ; ce delta n’est pas un pic mémoire."),
            Item(id: "thermal", title: "État thermique", value: "\(value.thermalBefore.label) → \(value.thermalAfter.label)", qualification: .measured, help: "État thermique macOS avant et après l’exécution.")
        ]
        if let peak = value.peakMemoryBytes {
            items.insert(
                Item(
                    id: "memory-peak",
                    title: "Pic mémoire observé",
                    value: ByteCountFormatter.string(fromByteCount: Int64(peak), countStyle: .memory),
                    qualification: .measured,
                    help: "Plus haute mémoire résidente observée pendant l’exécution, échantillonnée toutes les 100 ms."
                ),
                at: 1
            )
        }
        return items
    }

    private static func costItem(_ execution: PromptExecution, descriptor: EngineDescriptor) -> Item {
        if descriptor.dataDestination == .device {
            return Item(id: "cost", title: "Coût", value: "Non applicable", qualification: .notApplicable, help: "Palier IA n’attribue aucun coût par requête à une exécution locale.")
        }
        guard let metrics = execution.cloudMetrics, let cost = metrics.estimatedCost else {
            return Item(id: "cost", title: "Coût", value: "Non fourni", qualification: .notProvided, help: "Le fournisseur n’a pas fourni de coût et aucun tarif exploitable n’est configuré.")
        }
        let value = cost.formatted(.number.precision(.fractionLength(6))) + " " + (metrics.currencyCode ?? "")
        return Item(id: "cost", title: "Coût", value: value, qualification: .estimated, help: "Estimation calculée à partir des tokens et du tarif configuré.")
    }

    private static func destination(_ descriptor: EngineDescriptor) -> String {
        switch descriptor.dataDestination {
        case .device: "Local — rien ne quitte le Mac"
        case .applePrivateCloud: "Cloud privé Apple"
        case .thirdPartyCloud(let provider): "Cloud — envoyé à \(provider)"
        }
    }

    private static func throughput(_ execution: PromptExecution) -> String {
        guard let count = execution.tokens.output?.count else { return "Non fourni" }
        let parts = execution.timing.generation.components
        let seconds = Double(parts.seconds) + Double(parts.attoseconds) / 1e18
        guard seconds > 0 else { return "Non fourni" }
        return (Double(count) / seconds).formatted(.number.precision(.fractionLength(1))) + " tokens/s"
    }
}

struct ExecutionInspector: View {
    let report: ExecutionInspectorReport

    init(execution: PromptExecution, descriptor: EngineDescriptor) {
        report = ExecutionInspectorReport(execution: execution, descriptor: descriptor)
    }

    var body: some View {
        DisclosureGroup("Inspecter cette exécution") {
            VStack(alignment: .leading, spacing: 14) {
                section("Moteur", report.identity)
                section("Tokens", report.tokens)
                section("Performances", report.performance)
                section("Réglages appliqués", report.settings)
                section("Ressources", report.resources)
            }
            .padding(.top, 10)
        }
    }

    private func section(_ title: String, _ items: [ExecutionInspectorReport.Item]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.headline)
            ForEach(items) { item in
                HStack(alignment: .firstTextBaseline) {
                    Text(item.title).foregroundStyle(.secondary)
                    Button("Aide sur \(item.title)", systemImage: "questionmark.circle") {}
                        .labelStyle(.iconOnly).buttonStyle(.plain).help(item.help)
                    Spacer()
                    Text(item.value).monospacedDigit()
                    Text(item.qualification.rawValue).font(.caption).foregroundStyle(.secondary)
                }
            }
        }
    }
}
