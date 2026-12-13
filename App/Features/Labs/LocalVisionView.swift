import AppKit
import PalierKit
import SwiftUI
import UniformTypeIdentifiers

struct LocalVisionView: View {
    @State private var store = AppEngineRegistry.makeLocalVisionStore()
    @State private var isImporterPresented = false
    @State private var isDownloadConfirmationPresented = false

    var body: some View {
        @Bindable var store = store
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 8) {
                    Label("Vision locale", systemImage: "photo.on.rectangle.angled")
                        .font(.largeTitle.bold())
                    Text("Analyse une image avec Ministral 3 3B. Local — rien ne quitte le Mac.")
                        .font(.title3)
                        .foregroundStyle(.secondary)
                }
                GroupBox("Image et consigne") {
                    VStack(alignment: .leading, spacing: 14) {
                        if store.models.isEmpty {
                            ContentUnavailableView(
                                "Aucun modèle vision installé",
                                systemImage: "internaldrive",
                                description: Text("Téléchargez un modèle multimodal depuis Diagnostic.")
                            )
                        }
                        Picker(
                            "Modèle multimodal",
                            selection: Binding(
                                get: { store.model?.id ?? "" },
                                set: { id in Task { await store.selectModel(id: id) } }
                            )
                        ) {
                            ForEach(store.models) { model in
                                Text(model.name).tag(model.id)
                            }
                        }
                        .disabled(store.models.isEmpty)
                        if let model = store.model {
                            Text(model.limitations)
                                .font(.callout)
                                .foregroundStyle(model.name.contains("Base") ? .orange : .secondary)
                        }
                        if let url = store.imageURL, let image = NSImage(contentsOf: url) {
                            Image(nsImage: image)
                                .resizable()
                                .scaledToFit()
                                .frame(maxHeight: 360)
                                .clipShape(.rect(cornerRadius: 10))
                        }
                        Button(
                            store.imageURL == nil ? "Choisir une image" : "Changer d’image",
                            systemImage: "photo.badge.plus"
                        ) {
                            isImporterPresented = true
                        }
                        TextEditor(text: $store.prompt)
                            .font(.body.monospaced())
                            .frame(minHeight: 100)
                            .padding(6)
                            .background(.background, in: .rect(cornerRadius: 8))
                        HStack {
                            Button("Analyser localement", systemImage: "sparkles", action: requestAnalysis)
                                .buttonStyle(.borderedProminent)
                                .disabled(!store.canRun)
                            if store.state.isRunning {
                                Button("Annuler", systemImage: "stop.circle", action: store.cancel)
                            }
                        }
                    }
                    .padding(.top, 8)
                }
                ProbeOutput(
                    state: store.state,
                    prompt: store.prompt,
                    source: .mlx,
                    approximateDownloadBytes: store.model?.metadata.approximateDownloadBytes
                )
                if case .success(let result) = store.state,
                   let model = store.model,
                   let execution = visionExecution(result: result, model: model) {
                    GroupBox("Détails de l’exécution") {
                        ExecutionInspector(execution: execution, descriptor: model.engineDescriptor)
                            .padding(.top, 8)
                    }
                }
            }
            .padding(28)
            .frame(maxWidth: 1050)
            .frame(maxWidth: .infinity)
        }
        .background(.quaternary.opacity(0.3))
        .navigationTitle("Vision locale")
        .fileImporter(isPresented: $isImporterPresented, allowedContentTypes: [.image]) { result in
            if case .success(let url) = result {
                store.selectImage(url)
            }
        }
        .confirmationDialog(
            "Télécharger \(store.model?.name ?? "le modèle") ?",
            isPresented: $isDownloadConfirmationPresented,
            titleVisibility: .visible
        ) {
            Button("Télécharger et analyser") { store.run() }
            Button("Annuler", role: .cancel) {}
        } message: {
            Text("Le modèle occupe environ \(downloadSize) et sera conservé dans le cache local.")
        }
    }

    private func requestAnalysis() {
        if store.requiresDownloadConfirmation {
            isDownloadConfirmationPresented = true
        } else {
            store.run()
        }
    }

    private var downloadSize: String {
        guard let bytes = store.model?.metadata.approximateDownloadBytes else { return "—" }
        return DiagnosticFormatting.downloadSize(bytes)
    }

    private func visionExecution(result: DiagnosticResult, model: MLXModelProfile) -> PromptExecution? {
        try? PromptExecution(
            promptVersionID: PromptVersionID(rawValue: UUID()),
            engine: model.engineDescriptor.reference,
            settings: GenerationSettings(temperature: 0.2, maximumOutputTokens: 256),
            diagnosticResult: result
        )
    }
}
