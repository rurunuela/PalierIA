import PalierKit
import SwiftUI

struct ABComparisonView: View {
    @State private var store = AppEngineRegistry.makeABComparisonStore()
    @State private var importedSource: String?
    let prefill: ABComparisonPrefill?
    let consumePrefill: () -> Void

    init(prefill: ABComparisonPrefill? = nil, consumePrefill: @escaping () -> Void = {}) {
        self.prefill = prefill
        self.consumePrefill = consumePrefill
        _importedSource = State(initialValue: prefill?.source)
    }

    var body: some View {
        @Bindable var store = store
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Label("Comparaison A/B", systemImage: "rectangle.split.2x1").font(.largeTitle.bold())
                Text("Deux formulations, un même moteur et des réglages identiques. Les tirages sont exécutés en séquence.").foregroundStyle(.secondary)
                if let importedSource {
                    Label("Prompts importés depuis : \(importedSource). Aucun courriel D10 ne sera ajouté.", systemImage: "arrow.down.doc")
                        .font(.callout).foregroundStyle(.secondary)
                }
                controls(store)
                prompts(store)
                results
            }
            .padding(28).frame(maxWidth: 1100).frame(maxWidth: .infinity)
        }
        .background(.quaternary.opacity(0.3)).navigationTitle("Comparaison A/B")
        .task(id: prefill?.id) {
            guard let prefill else { return }
            store.apply(prefill)
            importedSource = prefill.source
            consumePrefill()
        }
    }

    private func controls(_ store: ABComparisonStore) -> some View {
        GroupBox("Expérience") {
            VStack(alignment: .leading, spacing: 12) {
                Picker("Moteur commun", selection: $store.selectedEngineID) { ForEach(store.engines) { Text($0.name).tag($0.id) } }
                HStack {
                    LabeledContent("Température", value: store.temperature.formatted(.number.precision(.fractionLength(1))))
                    Slider(value: $store.temperature, in: 0...1, step: 0.1)
                    Stepper("\(store.drawCount) tirage(s) par côté", value: $store.drawCount, in: 1...5)
                }
                if store.includesD10Email {
                    Picker("Courriel D10", selection: $store.selectedEmailIndex) {
                        ForEach(store.emails.indices, id: \.self) { Text("Courriel \($0 + 1)").tag($0) }
                    }.pickerStyle(.segmented)
                    Text(store.currentEmail).font(.callout).textSelection(.enabled)
                }
                HStack {
                    Menu("Appliquer une technique", systemImage: "wand.and.stars") {
                        ForEach(store.techniques) { technique in Button(technique.nom) { store.applyTechnique(technique.id) } }
                    }
                    if let id = store.appliedTechniqueID {
                        Label(store.techniques.first { $0.id == id }?.nom ?? id, systemImage: "checkmark.circle.fill").foregroundStyle(.teal)
                        Button("Retirer", action: store.revokeTechnique)
                    }
                    Spacer()
                    if store.isRunning { Button("Annuler", systemImage: "stop.circle", action: store.cancel) }
                    Button("Lancer A/B", systemImage: "play.fill", action: store.start).buttonStyle(.borderedProminent).disabled(!store.canRun)
                }
            }.padding(.top, 8)
        }
    }

    private func prompts(_ store: ABComparisonStore) -> some View {
        HStack(alignment: .top, spacing: 14) {
            promptEditor("A — sans technique", text: $store.promptA, color: .blue)
            promptEditor("B — avec technique", text: $store.promptB, color: .teal)
        }
    }

    private func promptEditor(_ title: String, text: Binding<String>, color: Color) -> some View {
        GroupBox { TextEditor(text: text).font(.body.monospaced()).frame(minHeight: 180).padding(.top, 6) } label: {
            Text(title).font(.headline).foregroundStyle(color)
        }.frame(maxWidth: .infinity)
    }

    private var results: some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(1...max(store.drawCount, 1), id: \.self) { draw in
                HStack(alignment: .top, spacing: 14) {
                    resultCard(store.results.first { $0.draw == draw && $0.side == .a }, title: "A · tirage \(draw)")
                    resultCard(store.results.first { $0.draw == draw && $0.side == .b }, title: "B · tirage \(draw)")
                }
            }
        }
    }

    private func resultCard(_ result: ABComparisonResult?, title: String) -> some View {
        GroupBox(title) {
            VStack(alignment: .leading, spacing: 8) {
                if let result {
                    switch result.outcome {
                    case .running: ProgressView("En attente…")
                    case .success(let execution): Text(execution.response).textSelection(.enabled)
                    case .failure(let message): Label(message, systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
                    case .unavailable(let message): Text(message).foregroundStyle(.secondary)
                    }
                } else { Text("Aucun résultat").foregroundStyle(.secondary) }
            }.frame(maxWidth: .infinity, minHeight: 90, alignment: .topLeading).padding(.top, 6)
        }.frame(maxWidth: .infinity)
    }
}
