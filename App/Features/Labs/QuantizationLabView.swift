import PalierKit
import SwiftUI

struct QuantizationLabView: View {
    @State private var store = QuantizationLabStore()
    @State private var pendingDownload: MLXModelProfile?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                QuantizationIntroduction(cumulativeBytes: store.pair.cumulativeDownloadBytes)
                QuantizationModelGrid(
                    models: store.pair.models,
                    states: store.states,
                    download: { pendingDownload = $0 }
                )
                QuantizationControls(store: store)
                if !store.results.isEmpty {
                    QuantizationResults(results: store.results)
                }
                if let message = store.errorMessage {
                    Label(message, systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                }
            }
            .padding(28)
            .frame(maxWidth: 1150)
            .frame(maxWidth: .infinity)
        }
        .background(.quaternary.opacity(0.3))
        .navigationTitle("Quantification")
        .task { store.refresh() }
        .confirmationDialog(
            "Télécharger ce modèle ?",
            isPresented: Binding(
                get: { pendingDownload != nil },
                set: { if !$0 { pendingDownload = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("Télécharger") {
                guard let model = pendingDownload else { return }
                pendingDownload = nil
                Task { await store.download(model) }
            }
            Button("Annuler", role: .cancel) { pendingDownload = nil }
        } message: {
            if let model = pendingDownload {
                Text(downloadConfirmation(for: model))
            }
        }
    }

    private func downloadConfirmation(for model: MLXModelProfile) -> String {
        let modelSize = DiagnosticFormatting.downloadSize(model.metadata.approximateDownloadBytes)
        let cumulative = DiagnosticFormatting.downloadSize(store.pair.cumulativeDownloadBytes)
        return "Taille annoncée : \(modelSize). Les deux quantifications occupent environ \(cumulative) au total. Le téléchargement et sa vérification sont explicites."
    }
}

private struct QuantizationIntroduction: View {
    let cumulativeBytes: Int64

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("4 bits contre 8 bits", systemImage: "square.stack.3d.up")
                .font(.largeTitle.bold())
            Text("Même architecture, même prompt et mêmes réglages : observez le compromis entre taille, mémoire et vitesse.")
                .font(.title3)
                .foregroundStyle(.secondary)
            Label("Local — rien ne quitte le Mac", systemImage: "lock.shield")
                .foregroundStyle(.teal)
            Label(
                "Espace annoncé pour les deux modèles : \(DiagnosticFormatting.downloadSize(cumulativeBytes)). Les exécutions sont séquentielles et chaque modèle est déchargé avant le suivant.",
                systemImage: "internaldrive"
            )
            .font(.callout)
            .foregroundStyle(.secondary)
        }
    }
}

private struct QuantizationModelGrid: View {
    let models: [MLXModelProfile]
    let states: [String: QuantizationLabStore.ModelState]
    let download: (MLXModelProfile) -> Void

    var body: some View {
        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 16) {
            ForEach(models) { model in
                QuantizationModelCard(
                    model: model,
                    state: states[model.id] ?? .missing,
                    download: { download(model) }
                )
            }
        }
    }
}

private struct QuantizationModelCard: View {
    let model: MLXModelProfile
    let state: QuantizationLabStore.ModelState
    let download: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(model.name).font(.title2.bold())
                Spacer()
                status
            }
            Text(model.id).font(.caption.monospaced()).foregroundStyle(.secondary)
            LabeledContent("Poids annoncés", value: DiagnosticFormatting.downloadSize(model.metadata.weightFileSize ?? model.metadata.approximateDownloadBytes))
            if let metadata = installedMetadata {
                LabeledContent("Quantification", value: "\(metadata.quantizationBits) bits · groupe \(metadata.quantizationGroupSize)")
                Text("Valeurs exactes lues dans le config.json local vérifié.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                Text("Les bits et la taille de groupe seront lus dans config.json après vérification du téléchargement.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if canDownload {
                Button(action: download) {
                    Label("Télécharger explicitement", systemImage: "arrow.down.circle")
                }
                .buttonStyle(.borderedProminent)
            }
            if case .downloading(let progress) = state {
                ProgressView(value: progress) {
                    Text("Téléchargement et vérification")
                } currentValueLabel: {
                    Text(progress, format: .percent.precision(.fractionLength(0)))
                }
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.background, in: RoundedRectangle(cornerRadius: 16))
    }

    @ViewBuilder private var status: some View {
        switch state {
        case .installed:
            Label("Installé", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
        case .downloading:
            Label("En cours", systemImage: "arrow.down.circle").foregroundStyle(.teal)
        case .failed:
            Label("Échec", systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange)
        case .missing:
            Label("Absent", systemImage: "externaldrive.badge.xmark").foregroundStyle(.secondary)
        }
    }

    private var installedMetadata: MLXLocalModelMetadata? {
        if case .installed(let metadata) = state { return metadata }
        return nil
    }

    private var canDownload: Bool {
        switch state {
        case .missing, .failed: true
        case .installed, .downloading: false
        }
    }
}

private struct QuantizationControls: View {
    @Bindable var store: QuantizationLabStore

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Protocole identique").font(.title2.bold())
            TextField("Prompt commun", text: $store.prompt, axis: .vertical)
                .textFieldStyle(.roundedBorder)
                .lineLimit(3...8)
            HStack {
                Stepper("\(store.maximumOutputTokens) tokens maximum", value: $store.maximumOutputTokens, in: 16...512, step: 16)
                Spacer()
                if let currentID = store.currentModelID,
                   let model = store.pair.models.first(where: { $0.id == currentID }) {
                    ProgressView().controlSize(.small)
                    Text("Exécution de \(model.name)…")
                }
                Button {
                    Task { await store.run() }
                } label: {
                    Label("Comparer séquentiellement", systemImage: "play.fill")
                }
                .buttonStyle(.borderedProminent)
                .disabled(!store.canRun)
            }
            Text("Température 0 · graine 42 · chat template actif. Les réponses restent des observations, pas une note générale de qualité.")
                .font(.callout)
                .foregroundStyle(.secondary)
        }
        .padding(20)
        .background(.background, in: RoundedRectangle(cornerRadius: 16))
    }
}

private struct QuantizationResults: View {
    let results: [QuantizationBenchmarkResult]

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Résultats").font(.title2.bold())
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 16) {
                ForEach(results) { result in
                    QuantizationResultCard(result: result)
                }
            }
        }
    }
}

private struct QuantizationResultCard: View {
    let result: QuantizationBenchmarkResult

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("\(result.localMetadata.quantizationBits) bits").font(.title.bold())
            Text(result.execution.response)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding()
                .background(.teal.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
            metric("Poids", DiagnosticFormatting.downloadSize(result.profile.metadata.weightFileSize ?? 0), "exacte")
            metric("Groupe", "\(result.localMetadata.quantizationGroupSize) poids", "exacte")
            metric("Pic mémoire", peakMemory, peakMemory == "Non fourni" ? "non fournie" : "mesurée")
            metric("Premier token", result.execution.timing.timeToFirstToken.map(DiagnosticFormatting.duration) ?? "Non fourni", "mesurée")
            metric("Débit", throughput, "mesurée")
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.background, in: RoundedRectangle(cornerRadius: 16))
    }

    private func metric(_ title: String, _ value: String, _ qualification: String) -> some View {
        HStack {
            Text(title).foregroundStyle(.secondary)
            Spacer()
            Text(value).monospacedDigit()
            Text(qualification).font(.caption).foregroundStyle(.secondary)
        }
    }

    private var peakMemory: String {
        guard let bytes = result.execution.resourceMetrics?.peakMemoryBytes else { return "Non fourni" }
        return ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .memory)
    }

    private var throughput: String {
        guard let count = result.execution.tokens.output?.count else { return "Non fourni" }
        let parts = result.execution.timing.generation.components
        let seconds = Double(parts.seconds) + Double(parts.attoseconds) / 1e18
        guard seconds > 0 else { return "Non fourni" }
        return (Double(count) / seconds).formatted(.number.precision(.fractionLength(1))) + " tokens/s"
    }
}
