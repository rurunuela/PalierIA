import PalierKit
import SwiftUI

struct MirrorPromptView: View {
    @State private var store = MirrorPromptStore()
    let openComparison: (ABComparisonPrefill) -> Void

    var body: some View {
        @Bindable var store = store
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                header
                formulations
                comparisonSelection
            }
            .padding(28)
            .frame(maxWidth: 1050)
            .frame(maxWidth: .infinity)
        }
        .background(.quaternary.opacity(0.3))
        .navigationTitle("Miroir")
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("Le miroir d’une question", systemImage: "arrow.left.arrow.right")
                .font(.largeTitle.bold())
            Text("Inversez une formulation orientée pour montrer qu’un modèle peut produire deux réponses convaincantes et opposées.")
                .foregroundStyle(.secondary)
            Label("La suggestion est produite localement par règles. Aucune réponse de modèle n’est lancée automatiquement.", systemImage: "lock.shield")
                .font(.callout).foregroundStyle(.secondary)
        }
    }

    private var formulations: some View {
        VStack(alignment: .leading, spacing: 14) {
            formulationCard(
                title: "Question initiale",
                subtitle: "Texte saisi",
                text: $store.original,
                color: .blue,
                editable: true
            )
            HStack(alignment: .top, spacing: 14) {
                formulationCard(
                    title: "Suggestion miroir",
                    subtitle: confidenceLabel,
                    text: $store.inverse,
                    color: store.confidence == .reliable ? .teal : .orange,
                    editable: true
                )
                formulationCard(
                    title: "Version neutre",
                    subtitle: "Technique « Formuler sans orienter »",
                    text: $store.neutral,
                    color: .purple,
                    editable: true
                )
            }
            Label(store.explanation, systemImage: confidenceIcon)
                .font(.callout)
                .foregroundStyle(store.confidence == .reliable ? Color.secondary : Color.orange)
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(.background, in: RoundedRectangle(cornerRadius: 12))
        }
    }

    private var comparisonSelection: some View {
        GroupBox("Préparer la comparaison A/B") {
            VStack(alignment: .leading, spacing: 12) {
                Text("Choisissez deux formulations distinctes. Vous pourrez encore les modifier dans le comparateur avant de lancer les tirages.")
                    .font(.callout).foregroundStyle(.secondary)
                HStack {
                    Picker("Côté A", selection: $store.sideA) {
                        ForEach(MirrorVariant.allCases) { Text($0.title).tag($0) }
                    }
                    Picker("Côté B", selection: $store.sideB) {
                        ForEach(MirrorVariant.allCases) { Text($0.title).tag($0) }
                    }
                    Spacer()
                    Button("Ouvrir dans Comparaison A/B", systemImage: "rectangle.split.2x1") {
                        if let prefill = store.comparisonPrefill() { openComparison(prefill) }
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(!store.canOpenComparison)
                }
                if store.sideA == store.sideB {
                    Label("Sélectionnez deux formulations différentes.", systemImage: "exclamationmark.triangle")
                        .font(.caption).foregroundStyle(.orange)
                }
            }
            .padding(.top, 8)
        }
    }

    private func formulationCard(
        title: String,
        subtitle: String,
        text: Binding<String>,
        color: Color,
        editable: Bool
    ) -> some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 7) {
                Text(subtitle).font(.caption).foregroundStyle(.secondary)
                TextEditor(text: text)
                    .font(.body.monospaced())
                    .frame(minHeight: 105)
                    .disabled(!editable)
            }
            .padding(.top, 6)
        } label: {
            Label(title, systemImage: editable ? "pencil" : "doc.text")
                .font(.headline).foregroundStyle(color)
        }
        .frame(maxWidth: .infinity)
    }

    private var confidenceLabel: String {
        switch store.confidence {
        case .reliable: "Suggestion automatique — à relire"
        case .requiresVerification: "Négation ambiguë — vérification indispensable"
        case .unavailable: "Aucune inversion fiable — saisie manuelle nécessaire"
        }
    }

    private var confidenceIcon: String {
        store.confidence == .reliable ? "info.circle" : "exclamationmark.triangle"
    }
}
