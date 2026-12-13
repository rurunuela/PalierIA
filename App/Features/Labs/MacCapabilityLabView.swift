import PalierKit
import SwiftUI

struct MacCapabilityLabView: View {
    @State private var store = MacCapabilityLabStore()
    @State private var confirmsHistoryDeletion = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                MacCapabilityIntroduction(machine: store.machine)
                MacCapabilityProtocolCard(protocolDefinition: store.protocolDefinition)
                ModelFitAssessmentGrid(assessments: store.assessments)
                InstalledBenchmarkCard(
                    installedModels: store.installedModels,
                    currentModelID: store.currentModelID,
                    canRun: store.canRun,
                    run: { Task { await store.runInstalledModels() } }
                )
                if let errorMessage = store.errorMessage {
                    Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                }
                BenchmarkHistoryCard(
                    history: store.history,
                    requestClear: { confirmsHistoryDeletion = true }
                )
            }
            .padding(28)
            .frame(maxWidth: 1150)
            .frame(maxWidth: .infinity)
        }
        .background(.quaternary.opacity(0.3))
        .navigationTitle("Mon Mac peut-il ?")
        .confirmationDialog(
            "Effacer tout l’historique local ?",
            isPresented: $confirmsHistoryDeletion,
            titleVisibility: .visible
        ) {
            Button("Tout effacer", role: .destructive, action: store.clearHistory)
            Button("Annuler", role: .cancel) {}
        } message: {
            Text("Cette suppression est définitive. Aucun modèle ni réglage ne sera supprimé.")
        }
    }
}

private struct MacCapabilityIntroduction: View {
    let machine: MachineDiagnostic

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("Mon Mac peut-il faire tourner ce modèle ?", systemImage: "laptopcomputer.and.arrow.down")
                .font(.largeTitle.bold())
            Text("Une estimation pour tout le catalogue, puis un banc d’essai local pour les modèles déjà installés.")
                .font(.title3)
                .foregroundStyle(.secondary)
            HStack(spacing: 18) {
                Label(machine.chip, systemImage: "cpu")
                Label("\(machine.memoryGB) Go de mémoire", systemImage: "memorychip")
                Label("macOS \(machine.macOSVersion)", systemImage: "apple.logo")
            }
            .font(.callout)
            Label("Local — aucun téléchargement et rien ne quitte le Mac", systemImage: "lock.shield")
                .foregroundStyle(.teal)
        }
    }
}

private struct MacCapabilityProtocolCard: View {
    let protocolDefinition: LocalBenchmarkProtocol

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Protocole reproductible").font(.title2.bold())
            Text(protocolDefinition.prompt)
                .font(.body.monospaced())
                .textSelection(.enabled)
                .padding()
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(.secondary.opacity(0.06), in: RoundedRectangle(cornerRadius: 10))
            HStack(spacing: 18) {
                Label("\(protocolDefinition.maximumOutputTokens) tokens maximum", systemImage: "text.word.spacing")
                Label("Température \(protocolDefinition.temperature.formatted(.number.precision(.fractionLength(1))))", systemImage: "thermometer.medium")
                Label("Graine \(protocolDefinition.seed)", systemImage: "dice")
            }
            .font(.callout)
            .foregroundStyle(.secondary)
            Text("Les résultats constituent un indice comparatif sur ce Mac, pas un benchmark universel.")
                .font(.callout)
                .foregroundStyle(.secondary)
        }
        .padding(20)
        .background(.background, in: RoundedRectangle(cornerRadius: 16))
    }
}

private struct ModelFitAssessmentGrid: View {
    let assessments: [ModelFitAssessment]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Estimation du catalogue").font(.title2.bold())
                Text("estimée").font(.caption).foregroundStyle(.secondary)
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 310), spacing: 12)], spacing: 12) {
                ForEach(assessments) { assessment in
                    ModelFitAssessmentCard(assessment: assessment)
                }
            }
        }
    }
}

private struct ModelFitAssessmentCard: View {
    let assessment: ModelFitAssessment

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text(assessment.model.name).font(.headline)
                Spacer()
                Label(verdictTitle, systemImage: verdictSymbol)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(verdictColor)
            }
            Text(assessment.model.id).font(.caption2.monospaced()).foregroundStyle(.secondary)
            LabeledContent("Mémoire nécessaire") {
                HStack(spacing: 5) {
                    Text(DiagnosticFormatting.downloadSize(assessment.estimatedMemoryBytes))
                    Text("estimée").font(.caption).foregroundStyle(.secondary)
                }
            }
            LabeledContent("Mémoire du Mac", value: DiagnosticFormatting.downloadSize(Int64(assessment.physicalMemoryBytes)))
            Text(verdictExplanation).font(.caption).foregroundStyle(.secondary)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.background, in: RoundedRectangle(cornerRadius: 14))
    }

    private var verdictTitle: LocalizedStringResource {
        switch assessment.verdict {
        case .shouldFit: "Devrait tenir"
        case .tight: "Juste"
        case .unlikely: "Déconseillé"
        }
    }

    private var verdictSymbol: String {
        switch assessment.verdict {
        case .shouldFit: "checkmark.circle.fill"
        case .tight: "exclamationmark.circle.fill"
        case .unlikely: "xmark.octagon.fill"
        }
    }

    private var verdictColor: Color {
        switch assessment.verdict {
        case .shouldFit: .teal
        case .tight, .unlikely: .orange
        }
    }

    private var verdictExplanation: LocalizedStringResource {
        switch assessment.verdict {
        case .shouldFit: "Estimation inférieure ou égale à 55 % de la mémoire physique."
        case .tight: "Entre 55 % et 75 % : fermez les applications gourmandes."
        case .unlikely: "Au-delà de 75 % : risque important de pression mémoire et de ralentissement."
        }
    }
}

private struct InstalledBenchmarkCard: View {
    let installedModels: [MLXModelProfile]
    let currentModelID: String?
    let canRun: Bool
    let run: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Banc d’essai des modèles installés").font(.title2.bold())
                    Text("Les modèles sont exécutés et déchargés l’un après l’autre. Aucun téléchargement automatique.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button(action: run) {
                    Label("Lancer le banc d’essai", systemImage: "play.fill")
                }
                .buttonStyle(.borderedProminent)
                .disabled(!canRun)
            }
            if installedModels.isEmpty {
                ContentUnavailableView(
                    "Aucun modèle MLX installé",
                    systemImage: "externaldrive.badge.xmark",
                    description: Text("Téléchargez d’abord un modèle depuis Diagnostic.")
                )
            } else {
                ForEach(installedModels) { model in
                    HStack {
                        Image(systemName: currentModelID == model.id ? "hourglass" : "checkmark.circle")
                            .foregroundStyle(currentModelID == model.id ? .teal : .secondary)
                        Text(model.name)
                        Spacer()
                        Text(model.metadata.revision.prefix(8)).font(.caption.monospaced()).foregroundStyle(.secondary)
                    }
                }
            }
        }
        .padding(20)
        .background(.background, in: RoundedRectangle(cornerRadius: 16))
    }
}

private struct BenchmarkHistoryCard: View {
    let history: LocalBenchmarkHistory
    let requestClear: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Historique local").font(.title2.bold())
                Text("schéma v\(history.schemaVersion)").font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("Tout effacer", systemImage: "trash", role: .destructive, action: requestClear)
                    .disabled(history.records.isEmpty)
            }
            if history.records.isEmpty {
                Text("Aucune mesure enregistrée.").foregroundStyle(.secondary)
            } else {
                ForEach(history.records) { record in
                    BenchmarkHistoryRow(record: record)
                }
            }
        }
        .padding(20)
        .background(.background, in: RoundedRectangle(cornerRadius: 16))
    }
}

private struct BenchmarkHistoryRow: View {
    let record: LocalBenchmarkRecord

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(record.modelID).font(.headline)
                Spacer()
                Text(record.date, format: .dateTime.day().month().year().hour().minute())
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Grid(alignment: .leading, horizontalSpacing: 24, verticalSpacing: 6) {
                GridRow {
                    metric("Premier token", seconds(record.timeToFirstTokenSeconds), "mesurée")
                    metric("Débit", throughput, "mesurée")
                    metric("Pic mémoire", peakMemory, record.peakMemoryBytes == nil ? "non fournie" : "mesurée")
                }
                GridRow {
                    metric("Tokens", "\(record.inputTokens) → \(record.outputTokens)", "exacts")
                    metric("Thermique", "\(thermal(record.initialThermalLevel)) → \(thermal(record.finalThermalLevel))", "mesurée")
                    metric("Révision", String(record.modelRevision.prefix(12)), "exacte")
                }
            }
            Text("Comparable uniquement avec une mesure du même protocole, du même modèle et de la même révision.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(14)
        .background(.secondary.opacity(0.05), in: RoundedRectangle(cornerRadius: 10))
    }

    private func metric(_ title: LocalizedStringResource, _ value: String, _ qualification: LocalizedStringResource) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            HStack(spacing: 4) {
                Text(value).monospacedDigit()
                Text(qualification).font(.caption2).foregroundStyle(.secondary)
            }
        }
    }

    private func seconds(_ value: Double?) -> String {
        guard let value else { return "Non fourni" }
        return value.formatted(.number.precision(.fractionLength(2))) + " s"
    }

    private var throughput: String {
        guard let value = record.tokensPerSecond else { return "Non fourni" }
        return value.formatted(.number.precision(.fractionLength(1))) + " tokens/s"
    }

    private var peakMemory: String {
        guard let value = record.peakMemoryBytes else { return "Non fourni" }
        return ByteCountFormatter.string(fromByteCount: Int64(value), countStyle: .memory)
    }

    private func thermal(_ level: ThermalLevel) -> String {
        switch level {
        case .nominal: "Nominal"
        case .fair: "Élevé"
        case .serious: "Sérieux"
        case .critical: "Critique"
        }
    }
}
