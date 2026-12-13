import PalierKit
import SwiftUI

struct PromptAnalysisView: View {
    @State private var store = PromptAnalysisStore.live()
    let openComposer: (PromptComposerPrefill) -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                header
                input
                disclaimer
                alerts
                blockSummary
            }
            .padding(28)
            .frame(maxWidth: 1050)
            .frame(maxWidth: .infinity)
        }
        .background(.quaternary.opacity(0.3))
        .navigationTitle("Analyser")
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("Analyser un prompt", systemImage: "text.magnifyingglass")
                .font(.largeTitle.bold())
            Text("Repérez les ingrédients explicites et les formulations à surveiller avant d’interroger un moteur.")
                .foregroundStyle(.secondary)
        }
    }

    private var input: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Prompt à examiner").font(.headline)
                Spacer()
                Text("\(store.report.wordCount) mots").foregroundStyle(.secondary)
            }
            TextEditor(text: $store.prompt)
                .font(.body.monospaced())
                .frame(minHeight: 130)
                .padding(8)
                .background(.background, in: RoundedRectangle(cornerRadius: 12))
        }
    }

    private var disclaimer: some View {
        Label(
            "Repérage indicatif par règles locales : aucune note de qualité n’est calculée et aucun texte ne quitte le Mac.",
            systemImage: "info.circle"
        )
        .font(.callout)
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.blue.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
    }

    @ViewBuilder private var alerts: some View {
        if !store.report.alerts.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                Label("Points d’attention", systemImage: "exclamationmark.triangle")
                    .font(.title2.bold())
                ForEach(store.report.alerts) { alert in
                    VStack(alignment: .leading, spacing: 5) {
                        Text(alert.message).font(.headline)
                        Text(alert.explanation).font(.callout).foregroundStyle(.secondary)
                        if let technique = alert.techniqueName {
                            Text("Technique suggérée : \(technique)")
                                .font(.caption).foregroundStyle(.teal)
                        }
                    }
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(.orange.opacity(0.1), in: RoundedRectangle(cornerRadius: 12))
                }
            }
        }
    }

    private var blockSummary: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Les six blocs").font(.title2.bold())
            ForEach(store.report.blocks) { block in blockRow(block) }
        }
    }

    private func blockRow(_ block: PromptBlockAnalysis) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Circle()
                .fill(Color(promptHex: block.colorHex))
                .frame(width: 14, height: 14)
                .padding(.top, 5)
            VStack(alignment: .leading, spacing: 5) {
                HStack {
                    Text(block.name).font(.headline)
                    Label(
                        block.presence == .present ? "Présent" : "Non repéré",
                        systemImage: block.presence == .present ? "checkmark.circle.fill" : "circle.dashed"
                    )
                    .font(.caption)
                    .foregroundStyle(block.presence == .present ? .green : .secondary)
                }
                Text(block.explanation).font(.callout).foregroundStyle(.secondary)
                if let suggestion = block.suggestion {
                    Text(suggestion).font(.callout)
                }
                if let technique = block.techniqueName {
                    Text("Technique du catalogue : \(technique)")
                        .font(.caption).foregroundStyle(.teal)
                }
            }
            Spacer(minLength: 16)
            if let prefill = store.prefill(for: block) {
                Button("Ajouter ce bloc", systemImage: "plus") { openComposer(prefill) }
                    .buttonStyle(.bordered)
            }
        }
        .padding(14)
        .background(.background, in: RoundedRectangle(cornerRadius: 12))
        .overlay(alignment: .leading) {
            Color(promptHex: block.colorHex).frame(width: 4).clipShape(.rect(cornerRadius: 2))
        }
    }
}

private extension Color {
    init(promptHex: String) {
        let value = UInt64(promptHex.trimmingCharacters(in: CharacterSet(charactersIn: "#")), radix: 16) ?? 0
        self.init(
            red: Double((value >> 16) & 255) / 255,
            green: Double((value >> 8) & 255) / 255,
            blue: Double(value & 255) / 255
        )
    }
}
