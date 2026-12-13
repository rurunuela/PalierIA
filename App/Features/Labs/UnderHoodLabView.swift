import PalierKit
import SwiftUI

struct UnderHoodLabView: View {
    @State private var store = UnderHoodLabStore()

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                UnderHoodIntroduction()
                UnderHoodControls(store: store)
                if let inputDetails = store.inputDetails {
                    UnderHoodPreparedInput(details: inputDetails, appliesChatTemplate: store.applyChatTemplate)
                }
                if let observation = store.currentObservation {
                    UnderHoodStepView(
                        observation: observation,
                        stepIndex: store.selectedStep,
                        stepCount: store.observations.count,
                        temperature: store.temperature,
                        topP: store.topP,
                        response: store.response,
                        previous: store.selectPreviousStep,
                        next: store.selectNextStep
                    )
                } else {
                    UnderHoodEmptyState(state: store.state, hasModel: store.selectedModel != nil)
                }
                UnderHoodAvailabilityNote()
            }
            .padding(28)
            .frame(maxWidth: 1050)
            .frame(maxWidth: .infinity)
        }
        .background(.quaternary.opacity(0.3))
        .navigationTitle("Sous le capot")
        .task { store.refreshModels() }
    }
}

private struct UnderHoodIntroduction: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("Sous le capot", systemImage: "gauge.with.dots.needle.67percent")
                .font(.largeTitle.bold())
            Text("Observez comment un modèle MLX local choisit chaque prochain token parmi ses candidats.")
                .font(.title3)
                .foregroundStyle(.secondary)
            Label("Local — rien ne quitte le Mac", systemImage: "lock.shield")
                .foregroundStyle(.teal)
        }
    }
}

private struct UnderHoodControls: View {
    @Bindable var store: UnderHoodLabStore

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Picker(
                "Modèle MLX",
                selection: Binding(
                    get: { store.selectedModelID },
                    set: store.selectModel
                )
            ) {
                ForEach(store.models) { model in
                    Text(model.name).tag(Optional(model.id))
                }
            }
            Text("Prompt utilisateur").font(.headline)
            TextField("Saisissez le texte transmis au modèle", text: $store.prompt, axis: .vertical)
                .textFieldStyle(.roundedBorder)
                .lineLimit(2...5)
            Toggle("Appliquer le modèle de conversation (chat template)", isOn: $store.applyChatTemplate)
                .disabled(!store.selectedModelHasChatTemplate)
            Text(inputModeExplanation)
                .font(.caption)
                .foregroundStyle(.secondary)
            HStack {
                LabeledContent("Température") {
                    Slider(value: $store.temperature, in: 0...1.5, step: 0.1)
                    Text(store.temperature, format: .number.precision(.fractionLength(1)))
                        .monospacedDigit()
                        .frame(width: 34)
                }
                LabeledContent("Top-p") {
                    Slider(value: $store.topP, in: 0.1...1, step: 0.05)
                    Text(store.topP, format: .number.precision(.fractionLength(2)))
                        .monospacedDigit()
                        .frame(width: 42)
                }
            }
            HStack {
                Stepper("\(store.maximumOutputTokens) tokens maximum", value: $store.maximumOutputTokens, in: 1...32)
                Toggle("Graine fixe", isOn: $store.usesFixedSeed)
                if store.usesFixedSeed {
                    TextField("Graine", value: $store.seed, format: .number)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 90)
                }
                Spacer()
                Button {
                    Task { await store.run() }
                } label: {
                    Label("Observer la génération", systemImage: "play.fill")
                }
                .buttonStyle(.borderedProminent)
                .disabled(!store.canRun)
            }
        }
        .padding(20)
        .background(.background, in: RoundedRectangle(cornerRadius: 16))
    }

    private var inputModeExplanation: String {
        if !store.selectedModelHasChatTemplate {
            return "Ce dépôt ne fournit pas de modèle de conversation exploitable : le texte sera transmis brut."
        }
        return store.applyChatTemplate
            ? "Le tokenizer ajoutera les instructions système et les marqueurs de conversation du modèle."
            : "Mode texte brut : seul le texte visible sera tokenisé, utile pour observer une continuation Base."
    }
}

private struct UnderHoodPreparedInput: View {
    let details: PromptInputDetails
    let appliesChatTemplate: Bool

    var body: some View {
        DisclosureGroup {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 18) {
                    Label("\(details.userTokens.count) tokens utilisateur", systemImage: "person.text.rectangle")
                    if let complete = details.completeInputTokens {
                        Label("\(complete.count) tokens réellement traités", systemImage: "text.word.spacing")
                        if let templateTokens = details.templateTokens {
                            Label("\(templateTokens) ajoutés par le template", systemImage: "plus.square.dashed")
                        }
                    }
                }
                .font(.callout)
                .monospacedDigit()
                if details.preparedSegments.isEmpty {
                    Text(details.renderedInput ?? details.userPrompt)
                        .font(.body.monospaced())
                        .textSelection(.enabled)
                } else {
                    VStack(alignment: .leading, spacing: 5) {
                        ForEach(details.preparedSegments) { segment in
                            PreparedInputSegmentView(segment: segment)
                        }
                    }
                }
                Text(
                    appliesChatTemplate
                        ? "Les blocs système et template sont ajoutés par le dépôt du modèle ; ils font partie de l’entrée réelle."
                        : "Mode brut : l’entrée préparée est identique au prompt utilisateur."
                )
                .font(.caption)
                .foregroundStyle(.secondary)
            }
            .padding(.top, 12)
        } label: {
            Label("Entrée réellement préparée", systemImage: "doc.text.magnifyingglass")
                .font(.title2.bold())
        }
        .padding(20)
        .background(.background, in: RoundedRectangle(cornerRadius: 16))
    }
}

private struct PreparedInputSegmentView: View {
    let segment: PreparedPromptSegment

    var body: some View {
        Text(segment.text)
            .font(.body.monospaced())
            .textSelection(.enabled)
            .padding(.horizontal, 7)
            .padding(.vertical, 4)
            .background(color.opacity(0.16), in: RoundedRectangle(cornerRadius: 6))
            .help(helpText)
    }

    private var color: Color {
        switch segment.kind {
        case .system: .purple
        case .user: .teal
        case .template: .orange
        case .generation: .blue
        }
    }

    private var helpText: String {
        switch segment.kind {
        case .system: "Prompt système ajouté par le modèle"
        case .user: "Prompt utilisateur"
        case .template: "Marqueur du chat template"
        case .generation: "Début attendu de la réponse"
        }
    }
}

private struct UnderHoodStepView: View {
    let observation: LogitObservation
    let stepIndex: Int
    let stepCount: Int
    let temperature: Double
    let topP: Double
    let response: String
    let previous: () -> Void
    let next: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("Étape \(stepIndex + 1) sur \(stepCount)").font(.title2.bold())
                Spacer()
                Button("Précédent", systemImage: "chevron.left", action: previous)
                    .disabled(stepIndex == 0)
                Button("Suivant", systemImage: "chevron.right", action: next)
                    .disabled(stepIndex + 1 >= stepCount)
            }
            Text(response.isEmpty ? "La réponse est en cours de construction…" : response)
                .font(.title3.monospaced())
                .textSelection(.enabled)
                .padding()
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(.teal.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
            VStack(spacing: 10) {
                ForEach(observation.candidates) { candidate in
                    LogitCandidateRow(
                        candidate: candidate,
                        isSelected: candidate.tokenID == observation.selectedTokenID
                    )
                }
            }
            Text("Le modèle a choisi « \(visibleToken(observation.selectedText)) » (#\(observation.selectedTokenID)).")
                .font(.headline)
            Label(
                "Probabilités exactes des logits bruts, après pénalités et avant température \(temperature.formatted(.number.precision(.fractionLength(1)))) / top-p \(topP.formatted(.number.precision(.fractionLength(2)))). La distribution interne après filtrage n’est pas exposée par MLX.",
                systemImage: "info.circle"
            )
            .font(.callout)
            .foregroundStyle(.secondary)
        }
        .padding(20)
        .background(.background, in: RoundedRectangle(cornerRadius: 16))
    }

    private func visibleToken(_ token: String) -> String {
        token.replacingOccurrences(of: " ", with: "␠").replacingOccurrences(of: "\n", with: "↵")
    }
}

private struct LogitCandidateRow: View {
    let candidate: LogitCandidate
    let isSelected: Bool

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                .foregroundStyle(isSelected ? .teal : .secondary)
            Text(visibleToken).font(.body.monospaced()).frame(width: 150, alignment: .leading)
            ProgressView(value: candidate.rawProbability)
            Text(candidate.rawProbability, format: .percent.precision(.fractionLength(2)))
                .monospacedDigit()
                .frame(width: 72, alignment: .trailing)
            Text("logit \(candidate.rawLogit.formatted(.number.precision(.fractionLength(2))))")
                .font(.caption.monospaced())
                .foregroundStyle(.secondary)
                .frame(width: 92, alignment: .trailing)
        }
        .padding(10)
        .background(isSelected ? .teal.opacity(0.12) : .clear, in: RoundedRectangle(cornerRadius: 10))
    }

    private var visibleToken: String {
        let value = candidate.text.replacingOccurrences(of: " ", with: "␠").replacingOccurrences(of: "\n", with: "↵")
        return value.isEmpty ? "<vide>" : value
    }
}

private struct UnderHoodEmptyState: View {
    let state: UnderHoodLabStore.State
    let hasModel: Bool

    var body: some View {
        ContentUnavailableView {
            Label(title, systemImage: hasModel ? "sparkles" : "externaldrive.badge.xmark")
        } description: {
            Text(message)
        }
    }

    private var title: String {
        switch state {
        case .failed: "Génération impossible"
        case .loading: "Chargement du modèle"
        case .generating: "Génération en cours"
        default: hasModel ? "Prêt à observer" : "Aucun modèle MLX installé"
        }
    }

    private var message: String {
        switch state {
        case .failed(let reason): reason
        case .loading(let progress): "Chargement : \(progress.formatted(.percent.precision(.fractionLength(0))))"
        case .generating: "Les premiers candidats vont apparaître."
        default: hasModel ? "Lancez une génération pour afficher les candidats token par token." : "Téléchargez d’abord un modèle depuis Diagnostic."
        }
    }
}

private struct UnderHoodAvailabilityNote: View {
    var body: some View {
        Label(
            "Apple Intelligence et les moteurs cloud ne donnent pas accès à leurs logits : ce laboratoire est disponible uniquement avec MLX local.",
            systemImage: "eye.slash"
        )
        .font(.callout)
        .foregroundStyle(.secondary)
    }
}
