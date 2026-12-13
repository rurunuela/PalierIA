import PalierKit
import SwiftUI
import UniformTypeIdentifiers

struct DocumentModeView: View {
    @State private var store = AppEngineRegistry.makeDocumentStore()
    @State private var showsImporter = false
    @State private var confirmsCloudSend = false
    @State private var showsPrompt = false

    var body: some View {
        @Bindable var store = store
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                header
                documentSection
                questionSection
                contextSection
                executionSection
            }
            .padding(28)
            .frame(maxWidth: 1050)
            .frame(maxWidth: .infinity)
        }
        .background(.quaternary.opacity(0.3))
        .navigationTitle("Document")
        .fileImporter(
            isPresented: $showsImporter,
            allowedContentTypes: [.plainText, .pdf],
            allowsMultipleSelection: false
        ) { result in
            switch result {
            case .success(let urls):
                guard let url = urls.first else { return }
                Task { await store.importDocument(from: url) }
            case .failure(let error):
                // Le sélecteur fournit déjà une erreur localisée exploitable.
                store.setImportError(error.localizedDescription)
            }
        }
        .confirmationDialog(
            "Envoyer ce document vers le cloud ?",
            isPresented: $confirmsCloudSend,
            titleVisibility: .visible
        ) {
            Button("Envoyer le document") { store.start(cloudConfirmed: true) }
            Button("Annuler", role: .cancel) {}
        } message: {
            Text("Le document et la question seront transmis à \(store.selectedEngine?.name ?? "ce moteur cloud"). Vérifiez qu’ils ne contiennent aucune donnée confidentielle.")
        }
        .task(id: analysisKey) {
            guard store.document != nil else { return }
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled else { return }
            await store.analyzeContext()
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("Interroger un document", systemImage: "doc.text.magnifyingglass")
                .font(.largeTitle.bold())
            Text("Comparez une réponse libre à une réponse explicitement limitée au texte fourni.")
                .foregroundStyle(.secondary)
            Label("L’import et l’extraction restent locaux. Un envoi cloud demande une confirmation séparée.", systemImage: "lock.shield")
                .font(.callout).foregroundStyle(.secondary)
        }
    }

    private var documentSection: some View {
        GroupBox("1. Document source") {
            VStack(alignment: .leading, spacing: 12) {
                Button("Choisir un TXT ou un PDF", systemImage: "doc.badge.plus") { showsImporter = true }
                    .buttonStyle(.borderedProminent)
                if let document = store.document {
                    HStack {
                        Label(document.name, systemImage: document.kind == .pdf ? "doc.richtext" : "doc.plaintext")
                            .font(.headline)
                        Spacer()
                        Text("\(document.kind.rawValue) · \(ByteCountFormatter.string(fromByteCount: Int64(document.byteCount), countStyle: .file))")
                            .foregroundStyle(.secondary)
                    }
                    DisclosureGroup("Voir le texte extrait") {
                        Text(document.text)
                            .font(.body.monospaced())
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.top, 8)
                    }
                    Text("Provenance : \(document.sourceURL.path)")
                        .font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
                }
                if let error = store.importError {
                    Label(error, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                }
            }
            .padding(.top, 8)
        }
    }

    private var questionSection: some View {
        GroupBox("2. Question et ancrage") {
            VStack(alignment: .leading, spacing: 12) {
                TextEditor(text: Binding(get: { store.question }, set: { store.question = $0 }))
                    .font(.body.monospaced())
                    .frame(minHeight: 90)
                    .padding(6)
                    .background(.background, in: RoundedRectangle(cornerRadius: 8))
                Toggle(isOn: Binding(get: { store.usesAnchoring }, set: { store.usesAnchoring = $0 })) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Appliquer « S’appuyer sur un document »").font(.headline)
                        Text("Répondre uniquement avec le document, signaler les absences et citer le passage utilisé.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                if let technique = store.anchoringTechnique, store.usesAnchoring {
                    Text("Technique du catalogue : \(technique.nomTechnique) · \(technique.id)")
                        .font(.caption).foregroundStyle(.teal)
                }
                DisclosureGroup("Voir exactement le prompt qui sera envoyé", isExpanded: $showsPrompt) {
                    Text(store.assembledPrompt.isEmpty ? "Importez d’abord un document." : store.assembledPrompt)
                        .font(.body.monospaced()).textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading).padding(.top, 8)
                }
            }
            .padding(.top, 8)
        }
    }

    @ViewBuilder private var contextSection: some View {
        GroupBox("3. Fenêtre de contexte") {
            VStack(alignment: .leading, spacing: 12) {
                Picker("Moteur", selection: Binding(get: { store.selectedEngineID }, set: { store.selectedEngineID = $0 })) {
                    ForEach(store.engines) { Text($0.name).tag($0.id) }
                }
                Stepper(
                    "Réserve de sortie : \(store.maximumOutputTokens) tokens",
                    value: Binding(get: { store.maximumOutputTokens }, set: { store.maximumOutputTokens = $0 }),
                    in: 32...4_096,
                    step: 32
                )
                if store.isAnalyzing {
                    ProgressView("Comptage des tokens…")
                } else if let budget = store.breakdown {
                    ProgressView(value: min(1, budget.usageFraction))
                        .tint(budget.overflow > 0 ? .red : .teal)
                    HStack(spacing: 24) {
                        metric("Document", budget.document)
                        metric("Question", budget.question)
                        metric("Gabarit", budget.template)
                        VStack(alignment: .leading) {
                            Text("Sortie réservée").font(.caption).foregroundStyle(.secondary)
                            Text("\(budget.outputReserve) tokens").font(.headline)
                        }
                    }
                    Text("Prompt complet : \(budget.completePrompt.count) tokens \(accuracy(budget.completePrompt.accuracy)) · fenêtre : \(budget.contextWindow.count) tokens")
                        .font(.callout)
                    if budget.overflow > 0 {
                        Label(
                            "Dépassement de \(budget.overflow) tokens. Réduisez le document, la question ou la réserve ; rien ne sera tronqué automatiquement.",
                            systemImage: "exclamationmark.octagon.fill"
                        )
                        .foregroundStyle(.red)
                    } else {
                        Label("\(budget.remaining) tokens restent disponibles.", systemImage: "checkmark.circle")
                            .foregroundStyle(.secondary)
                    }
                }
                if let error = store.analysisError {
                    Label(error, systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
                }
            }
            .padding(.top, 8)
        }
    }

    @ViewBuilder private var executionSection: some View {
        GroupBox("4. Réponse") {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Button("Interroger le document", systemImage: "play.fill") {
                        if store.sendsToThirdPartyCloud { confirmsCloudSend = true }
                        else { store.start() }
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(!store.canRun)
                    if store.isRunning {
                        Button("Annuler", systemImage: "stop.circle", action: store.cancel)
                    }
                }
                if store.isRunning || !store.streamingResponse.isEmpty {
                    Text(store.streamingResponse.isEmpty ? "En attente du premier token…" : store.streamingResponse)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(12)
                        .background(.background, in: RoundedRectangle(cornerRadius: 10))
                }
                if let execution = store.execution {
                    if let descriptor = store.selectedEngine {
                        ExecutionInspector(execution: execution, descriptor: descriptor)
                    }
                }
            }
            .padding(.top, 8)
        }
    }

    private var analysisKey: String {
        "\(store.document?.name ?? "")|\(store.question)|\(store.usesAnchoring)|\(store.selectedEngineID)|\(store.maximumOutputTokens)"
    }

    private func metric(_ title: String, _ measurement: TokenMeasurement) -> some View {
        VStack(alignment: .leading) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text("\(measurement.count) \(accuracy(measurement.accuracy))").font(.headline)
        }
    }

    private func accuracy(_ accuracy: MeasurementAccuracy) -> String {
        switch accuracy {
        case .exact: "exacts"
        case .estimated: "estimés"
        }
    }
}
