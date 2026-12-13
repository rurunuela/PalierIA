import PalierKit
import SwiftUI

struct StaircaseDemoView: View {
    @State private var store = StaircaseDemoStore.live()

    var body: some View {
        @Bindable var store = store
        VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .top, spacing: 14) {
                Image(systemName: "stairs").font(.largeTitle).foregroundStyle(.teal)
                VStack(alignment: .leading, spacing: 4) {
                    Text("L’escalier du prompt").font(.largeTitle.bold())
                    Text("Ajoutez un seul ingrédient à chaque palier et observez ce qu’il change dans la réponse.")
                        .foregroundStyle(.secondary)
                }
            }
            controls(store: store)
            ScrollView(.horizontal) {
                LazyHStack(alignment: .top, spacing: 14) {
                    ForEach(store.results) { result in
                        StaircaseStepCard(result: result)
                            .frame(width: 340)
                    }
                }
                .padding(.vertical, 4)
            }
        }
        .padding(28)
        .background(.quaternary.opacity(0.3))
        .navigationTitle("Escalier")
    }

    private func controls(store: StaircaseDemoStore) -> some View {
        GroupBox("Réglages communs aux six paliers") {
            VStack(alignment: .leading, spacing: 12) {
                Picker("Moteur", selection: Binding(get: { store.selectedEngineID }, set: { store.selectedEngineID = $0 })) {
                    ForEach(store.engines) { Text($0.name).tag($0.id) }
                }
                HStack {
                    Text("Température \(store.temperature, format: .number.precision(.fractionLength(1)))")
                    Slider(value: Binding(get: { store.temperature }, set: { store.temperature = $0 }), in: 0...1, step: 0.1)
                    Stepper("Sortie : \(store.maximumOutputTokens) tokens", value: Binding(get: { store.maximumOutputTokens }, set: { store.maximumOutputTokens = $0 }), in: 32...2_048, step: 32)
                }
                HStack {
                    Button("Jouer les six paliers", systemImage: "play.fill", action: store.start)
                        .buttonStyle(.borderedProminent)
                        .disabled(!store.canRun)
                    if store.isRunning {
                        Button("Annuler", systemImage: "stop.circle", action: store.cancel)
                    }
                    Text(store.title).font(.caption).foregroundStyle(.secondary)
                }
            }
            .padding(.top, 8)
        }
    }
}

private struct StaircaseStepCard: View {
    let result: StaircaseStepResult

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Palier \(result.step.palier)").font(.title2.bold())
                Spacer()
                stateBadge
            }
            if let block = result.addedBlock {
                Label("+ \(block.nom)", systemImage: "plus.circle.fill")
                    .font(.headline)
                    .foregroundStyle(Color(staircaseHex: block.couleur))
                    .padding(8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color(staircaseHex: block.couleur).opacity(0.12), in: .rect(cornerRadius: 8))
            } else {
                Label("Prompt nu", systemImage: "0.circle.fill")
                    .font(.headline).foregroundStyle(.secondary)
            }
            HStack(spacing: 16) {
                metric("Prompt", value: result.promptTokenCount.map { "\($0) tokens" } ?? "—")
                metric("Ajout", value: result.addedTokenCount.map { signed($0) } ?? "—")
            }
            DisclosureGroup("Prompt exact") {
                Text(result.step.prompt).font(.caption.monospaced()).textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(.top, 6)
            }
            Divider()
            response
            Spacer(minLength: 0)
        }
        .padding(16)
        .frame(minHeight: 430, alignment: .top)
        .background(.background, in: .rect(cornerRadius: 14))
    }

    @ViewBuilder private var response: some View {
        switch result.outcome {
        case .idle:
            Text("Prêt à être exécuté.").foregroundStyle(.secondary)
        case .running:
            if result.streamingResponse.isEmpty { ProgressView("Génération…") }
            else { Text(result.streamingResponse).textSelection(.enabled) }
        case .success(let execution):
            Text(execution.response).textSelection(.enabled)
            Divider()
            HStack {
                Text("\(execution.tokens.input.count) tokens d’entrée")
                Spacer()
                Text(duration(execution.timing.generation))
            }.font(.caption).foregroundStyle(.secondary)
        case .failure(let message):
            Label(message, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange)
        case .cancelled:
            Label("Annulé", systemImage: "stop.circle").foregroundStyle(.secondary)
        }
    }

    @ViewBuilder private var stateBadge: some View {
        switch result.outcome {
        case .idle: Text("Prêt").foregroundStyle(.secondary)
        case .running: ProgressView().controlSize(.small)
        case .success: Label("Terminé", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
        case .failure: Label("Erreur", systemImage: "xmark.circle.fill").foregroundStyle(.orange)
        case .cancelled: Text("Annulé").foregroundStyle(.secondary)
        }
    }

    private func metric(_ title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text(value).font(.callout.bold())
        }
    }

    private func signed(_ value: Int) -> String { value >= 0 ? "+\(value) tokens" : "\(value) tokens" }

    private func duration(_ value: Duration) -> String {
        let components = value.components
        return String(format: "%.2f s", Double(components.seconds) + Double(components.attoseconds) / 1e18)
    }
}

private extension Color {
    init(staircaseHex hex: String) {
        let value = UInt64(hex.trimmingCharacters(in: CharacterSet(charactersIn: "#")), radix: 16) ?? 0
        self.init(red: Double((value >> 16) & 255) / 255, green: Double((value >> 8) & 255) / 255, blue: Double(value & 255) / 255)
    }
}
