import AppKit
import PalierKit
import SwiftUI

struct ContextWindowView: View {
    @State private var store = ContextWindowStore()
 
    
    var body: some View {
        @Bindable var store = store
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                ModuleIntroduction(
                    title: "Fenêtre de contexte",
                    subtitle: "Visualisez la place occupée par le prompt et celle réservée à la réponse.",
                    symbol: "rectangle.split.3x1"
                )
                GroupBox("Simulation") {
                    VStack(alignment: .leading, spacing: 12) {
                        Picker("Moteur", selection: $store.selectedEngineID) {
                            ForEach(store.engines) { engine in
                                Text(engine.name).tag(engine.id)
                            }
                        }
                        TextEditor(text: $store.text)
                            .font(.body.monospaced())
                            .frame(minHeight: 140)
                            .padding(6)
                            .background(.background, in: .rect(cornerRadius: 8))
                        Stepper(
                            "Réserver \(store.reservedResponseTokens) tokens pour la réponse",
                            value: $store.reservedResponseTokens,
                            in: 0...4_096,
                            step: 64
                        )
                        Button("Calculer le budget", systemImage: "gauge.with.dots.needle.50percent") {
                            Task { await store.analyze() }
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(store.text.isEmpty || store.isAnalyzing)
                    }
                    .padding(.top, 8)
                }
                if let report = store.report {
                    ContextBudgetCard(report: report)
                }
            }
            .padding(28)
            .frame(maxWidth: 1050)
            .frame(maxWidth: .infinity)
        }
        .background(.quaternary.opacity(0.3))
        .navigationTitle("Contexte")
    }
}

private struct ContextBudgetCard: View {
    let report: ContextBudgetReport

    var body: some View {
        GroupBox(report.engine.name) {
            switch report.outcome {
            case .unavailable(let message):
                Label(message, systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.orange)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, 8)
            case .success(let budget):
                VStack(alignment: .leading, spacing: 14) {
                    ProgressView(value: min(1, budget.usageFraction))
                        .tint(budget.overflowTokens > 0 ? .red : .teal)
                    HStack(spacing: 28) {
                        MetricView(title: "Prompt", value: "\(budget.promptTokens.count)")
                        MetricView(title: "Réponse réservée", value: "\(budget.reservedResponseTokens)")
                        MetricView(title: "Restants", value: "\(budget.remainingTokens)")
                        MetricView(title: "Fenêtre", value: "\(budget.contextWindow.count)")
                    }
                    Label(
                        budget.overflowTokens > 0
                            ? "Dépassement de \(budget.overflowTokens) tokens : le moteur devra refuser, tronquer ou réduire l’historique."
                            : "Le prompt et la réponse réservée tiennent dans la fenêtre.",
                        systemImage: budget.overflowTokens > 0 ? "exclamationmark.octagon.fill" : "checkmark.circle.fill"
                    )
                    .foregroundStyle(budget.overflowTokens > 0 ? .red : .green)
                    Text("Mesures \(budget.promptTokens.accuracy == .exact ? "exactes" : "estimées")")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .padding(.top, 8)
            }
        }
    }
}

struct EngineComparisonView: View {
    @State private var store: EngineComparisonStore
    @State private var showsCloudConfirmation = false

    init() {
        _store = State(initialValue: AppEngineRegistry.makeComparisonStore())
    }

    var body: some View {
        @Bindable var store = store
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                ModuleIntroduction(
                    title: "Comparer les moteurs",
                    subtitle: "Choisissez de deux à quatre moteurs : le même prompt et les mêmes réglages leur sont appliqués.",
                    symbol: "square.split.2x1"
                )
                ExecutionControls(
                    prompt: $store.prompt,
                    temperature: $store.temperature,
                    maximumOutputTokens: $store.maximumOutputTokens,
                    maximumOutputTokenLimit: store.maximumOutputTokenLimit,
                    isRunning: store.isRunning,
                    canRun: store.canCompare,
                    runTitle: "Comparer",
                    run: requestComparison,
                    cancel: store.cancel
                )
                .onChange(of: store.maximumOutputTokenLimit) { _, limit in
                    store.maximumOutputTokens = min(store.maximumOutputTokens, limit)
                }
                GroupBox("Moteurs à comparer") {
                    VStack(alignment: .leading, spacing: 10) {
                        ForEach(store.engines) { engine in
                            Toggle(isOn: Binding(
                                get: { store.isSelected(engine.id) },
                                set: { _ in store.toggleSelection(engine.id) }
                            )) {
                                HStack {
                                    Text(engine.name)
                                    Spacer()
                                    Text(destination(for: engine))
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            .disabled(!store.isSelected(engine.id) && store.selectedEngineIDs.count == 4)
                        }
                        Text("\(store.selectedEngineIDs.count)/4 moteurs sélectionnés · minimum 2")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.top, 8)
                }
                if store.isRunning, let currentEngineID = store.currentEngineID,
                   let current = store.engines.first(where: { $0.id == currentEngineID }) {
                    Label("Exécution séquentielle : \(current.name)", systemImage: "hourglass")
                        .font(.callout.weight(.semibold))
                        .foregroundStyle(.secondary)
                }
                ScrollView(.horizontal) {
                    LazyHStack(alignment: .top, spacing: 12) {
                        ForEach(store.results) { result in
                            ExecutionResultCard(
                                result: result,
                                streamingResponse: store.streamingResponses[result.engineID]
                            )
                            .frame(width: 460, alignment: .top)
                        }
                    }
                    .padding(.vertical, 4)
                    .padding(.trailing, 28)
                }
            }
            .padding(28)
            .frame(maxWidth: 1050)
            .frame(maxWidth: .infinity)
        }
        .background(.quaternary.opacity(0.3))
        .navigationTitle("Comparateur")
        .confirmationDialog(
            "Envoyer ce prompt à un fournisseur cloud ?",
            isPresented: $showsCloudConfirmation,
            titleVisibility: .visible
        ) {
            Button("Envoyer et comparer") { store.startComparison() }
            Button("Annuler", role: .cancel) {}
        } message: {
            Text("Le prompt sera transmis aux moteurs cloud sélectionnés. Les modèles locaux restent exécutés sur ce Mac.")
        }
    }

    private func requestComparison() {
        if store.containsThirdPartyCloud { showsCloudConfirmation = true }
        else { store.startComparison() }
    }

    private func destination(for engine: EngineDescriptor) -> String {
        switch engine.dataDestination {
        case .device: "Local"
        case .applePrivateCloud: "Apple cloud privé"
        case .thirdPartyCloud(let provider): "Cloud \(provider)"
        }
    }
}

struct NonDeterminismView: View {
    @State private var store = AppEngineRegistry.makeNonDeterminismStore()

    var body: some View {
        @Bindable var store = store
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                ModuleIntroduction(
                    title: "Non-déterminisme",
                    subtitle: "Rejouez exactement le même prompt et observez les variations.",
                    symbol: "repeat"
                )
                GroupBox("Expérience") {
                    VStack(alignment: .leading, spacing: 12) {
                        Picker("Moteur", selection: $store.selectedEngineID) {
                            ForEach(store.engines) { engine in Text(engine.name).tag(engine.id) }
                        }
                        .onChange(of: store.selectedEngineID) { _, _ in
                            store.updateChatTemplateDefault()
                        }
                        if store.selectedEngineIsLocal {
                            Label("Local — rien ne quitte le Mac", systemImage: "lock.shield.fill")
                                .font(.callout.weight(.semibold))
                                .foregroundStyle(.green)
                        }
                        TextEditor(text: $store.prompt)
                            .font(.body.monospaced())
                            .frame(minHeight: 110)
                            .padding(6)
                            .background(.background, in: .rect(cornerRadius: 8))
                        HStack {
                            LabeledContent("Température", value: store.temperature.formatted(.number.precision(.fractionLength(1))))
                            TemperatureHelpButton()
                        }
                        Slider(value: $store.temperature, in: 0...1, step: 0.1)
                        HStack {
                            Toggle("Graine fixe", isOn: $store.usesFixedSeed)
                            if store.usesFixedSeed {
                                Stepper("Graine : \(store.fixedSeed)", value: $store.fixedSeed, in: 0...999_999)
                            }
                            Button("Mode reproductible", systemImage: "scope") {
                                store.useDeterministicSettings()
                            }
                            .help("Active une graine fixe et règle la température à 0")
                        }
                        if store.selectedEngineSupportsChatTemplate {
                            Toggle("Appliquer le modèle de conversation", isOn: $store.applyChatTemplate)
                            Text(store.applyChatTemplate
                                ? "Le tokenizer ajoute le gabarit de conversation du modèle."
                                : "Complétion brute : le texte est transmis sans gabarit de conversation.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        } else if let message = store.selectedEngineChatTemplateMessage {
                            Label(message, systemImage: "text.badge.xmark")
                                .font(.callout)
                                .foregroundStyle(.orange)
                        }
                        OutputTokenBudgetControl(
                            maximumOutputTokens: $store.maximumOutputTokens,
                            limit: store.maximumOutputTokenLimit,
                            repetitionCount: store.repetitionCount
                        )
                        Stepper("\(store.repetitionCount) tirages", value: $store.repetitionCount, in: 1...8)
                        HStack {
                            Button("Lancer les répétitions", systemImage: "repeat", action: store.start)
                                .buttonStyle(.borderedProminent)
                                .disabled(store.isRunning || store.prompt.isEmpty)
                            if store.isRunning {
                                Button("Annuler", systemImage: "stop.circle", action: store.cancel)
                            }
                        }
                    }
                    .padding(.top, 8)
                }
                .onChange(of: store.maximumOutputTokenLimit) { _, limit in
                    store.maximumOutputTokens = min(store.maximumOutputTokens, limit)
                }
                if let descriptor = store.engines.first(where: { $0.id == store.selectedEngineID }) {
                    GenerationSettingsGuide(descriptor: descriptor)
                    GroupBox("Rejouer avec une autre température") {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("Le même prompt est exécuté deux fois, en séquence, avec tous les autres réglages identiques.")
                                .font(.callout).foregroundStyle(.secondary)
                            HStack {
                                Text("A : \(store.temperature.formatted(.number.precision(.fractionLength(1))))")
                                Slider(value: $store.comparisonTemperature, in: 0...1, step: 0.1)
                                Text("B : \(store.comparisonTemperature.formatted(.number.precision(.fractionLength(1))))")
                                Button("Comparer A/B", systemImage: "arrow.left.arrow.right", action: store.startSettingsComparison)
                                    .buttonStyle(.borderedProminent)
                                    .disabled(store.isRunning || store.prompt.isEmpty || !descriptor.capabilities.supports(.temperature))
                            }
                        }
                        .padding(.top, 8)
                    }
                }
                if store.isRunning, !store.streamingResponse.isEmpty {
                    GroupBox("Tirage \(store.currentRepetition) — génération en cours") {
                        Text(store.streamingResponse)
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.top, 6)
                    }
                }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 420), spacing: 14)], spacing: 14) {
                    ForEach(Array(store.results.enumerated()), id: \.element.id) { index, result in
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Tirage \(index + 1)").font(.headline)
                            ExecutionResultCard(
                                result: result,
                                comparisonResponse: firstSuccessfulResponse(in: store.results)
                            )
                        }
                    }
                }
                if !store.settingsComparisonResults.isEmpty {
                    HStack(alignment: .top, spacing: 14) {
                        ForEach(Array(store.settingsComparisonResults.enumerated()), id: \.element.id) { index, result in
                            VStack(alignment: .leading, spacing: 8) {
                                Text(index == 0 ? "A — réglage initial" : "B — autre réglage").font(.headline)
                                ExecutionResultCard(result: result)
                            }
                            .frame(maxWidth: .infinity)
                        }
                    }
                }
            }
            .padding(28)
            .frame(maxWidth: 1050)
            .frame(maxWidth: .infinity)
        }
        .background(.quaternary.opacity(0.3))
        .navigationTitle("Non-déterminisme")
    }

    private func firstSuccessfulResponse(in results: [EngineExecutionResult]) -> String? {
        for result in results {
            if case .success(let execution) = result.outcome { return execution.response }
        }
        return nil
    }
}

private struct ExecutionControls: View {
    @Binding var prompt: String
    @Binding var temperature: Double
    @Binding var maximumOutputTokens: Int
    let maximumOutputTokenLimit: Int
    let isRunning: Bool
    let canRun: Bool
    let runTitle: String
    let run: () -> Void
    let cancel: () -> Void

    var body: some View {
        GroupBox("Prompt commun") {
            VStack(alignment: .leading, spacing: 12) {
                TextEditor(text: $prompt)
                    .font(.body.monospaced())
                    .frame(minHeight: 120)
                    .padding(6)
                    .background(.background, in: .rect(cornerRadius: 8))
                HStack {
                    LabeledContent("Température", value: temperature.formatted(.number.precision(.fractionLength(1))))
                    TemperatureHelpButton()
                }
                Slider(value: $temperature, in: 0...1, step: 0.1)
                OutputTokenBudgetControl(
                    maximumOutputTokens: $maximumOutputTokens,
                    limit: maximumOutputTokenLimit
                )
                HStack {
                    Button(runTitle, systemImage: "play.fill", action: run)
                        .buttonStyle(.borderedProminent)
                        .disabled(!canRun)
                    if isRunning { Button("Annuler", systemImage: "stop.circle", action: cancel) }
                }
            }
            .padding(.top, 8)
        }
    }
}

private struct OutputTokenBudgetControl: View {
    @Binding var maximumOutputTokens: Int
    let limit: Int
    var repetitionCount: Int = 1

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Stepper(
                    "Sortie maximale : \(maximumOutputTokens) tokens",
                    value: $maximumOutputTokens,
                    in: 32...limit,
                    step: 32
                )
                OutputTokenHelpButton()
            }
            Text(summary)
                .font(.caption)
                .foregroundStyle(maximumOutputTokens >= 2_048 ? .orange : .secondary)
        }
    }

    private var summary: String {
        if repetitionCount > 1 {
            return "Jusqu’à \(maximumOutputTokens * repetitionCount) tokens générés sur \(repetitionCount) répétitions. Une valeur élevée augmente fortement la durée."
        }
        return "La limite effective sera réduite automatiquement si l’entrée occupe presque toute la fenêtre de contexte."
    }
}

private struct OutputTokenHelpButton: View {
    @State private var isPresented = false

    var body: some View {
        Button("Comprendre la limite de sortie", systemImage: "questionmark.circle") {
            isPresented.toggle()
        }
        .labelStyle(.iconOnly)
        .buttonStyle(.plain)
        .popover(isPresented: $isPresented) {
            VStack(alignment: .leading, spacing: 10) {
                Label("Budget de sortie", systemImage: "text.append").font(.headline)
                Text("Cette valeur est le nombre maximal de tokens que le moteur peut générer. Ce n’est pas une longueur garantie.")
                Text("Palier IA réduit automatiquement la valeur si le prompt préparé et la sortie dépasseraient la fenêtre de contexte.")
                    .foregroundStyle(.secondary)
                Text("Augmenter la limite allonge le temps de calcul et peut accroître la mémoire utilisée.")
                    .foregroundStyle(.secondary)
            }
            .padding(20)
            .frame(width: 380)
        }
    }
}

private struct TemperatureHelpButton: View {
    @State private var isPresented = false

    var body: some View {
        Button("Comprendre la température", systemImage: "questionmark.circle") {
            isPresented.toggle()
        }
        .labelStyle(.iconOnly)
        .buttonStyle(.plain)
        .popover(isPresented: $isPresented) {
            TemperatureHelpView().padding(20).frame(width: 360)
        }
    }
}

private struct TemperatureHelpView: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("Température", systemImage: "thermometer.medium").font(.headline)
            Text("La température règle la variété du tirage des prochains tokens. Elle ne mesure pas la température physique du Mac.")
            Text("0 privilégie les choix les plus probables et rend les réponses plus stables. Une valeur élevée augmente la diversité, mais aussi le risque d’imprécision.")
                .foregroundStyle(.secondary)
            Text("Comparer deux moteurs demande de conserver exactement la même valeur.")
                .font(.callout.weight(.medium))
        }
    }
}

private struct ExecutionResultCard: View {
    let result: EngineExecutionResult
    let comparisonResponse: String?
    let streamingResponse: String?

    init(
        result: EngineExecutionResult,
        comparisonResponse: String? = nil,
        streamingResponse: String? = nil
    ) {
        self.result = result
        self.comparisonResponse = comparisonResponse
        self.streamingResponse = streamingResponse
    }

    var body: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text(result.descriptor.name).font(.title3.bold())
                    Spacer()
                    Text(destination).font(.caption).foregroundStyle(.secondary)
                }
                switch result.outcome {
                case .running:
                    VStack(alignment: .leading, spacing: 8) {
                        ProgressView("Exécution en cours…")
                        if let streamingResponse, !streamingResponse.isEmpty {
                            Text(streamingResponse).textSelection(.enabled)
                        }
                    }
                case .unavailable(let reason):
                    Label(reason, systemImage: "nosign")
                        .foregroundStyle(.secondary)
                case .failure(let message):
                    Label(message, systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
                case .success(let execution):
                    ResponseContentView(
                        response: execution.response,
                        comparisonResponse: comparisonResponse
                    )
                    ExecutionInspector(execution: execution, descriptor: result.descriptor)
                    if let details = execution.inputDetails {
                        PromptInputDetailsView(details: details)
                    }
                    if execution.reachedOutputLimit,
                       let limit = execution.settings.maximumOutputTokens {
                        Label(
                            "La réponse a atteint la limite demandée de \(limit) tokens et peut être incomplète.",
                            systemImage: "scissors"
                        )
                        .font(.callout)
                        .foregroundStyle(.orange)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .opacity(isUnavailable ? 0.58 : 1)
    }

    private var destination: String {
        switch result.descriptor.dataDestination {
        case .device: "Local — rien ne quitte le Mac"
        case .applePrivateCloud: "Cloud privé Apple"
        case .thirdPartyCloud(let provider): provider
        }
    }

    private var isUnavailable: Bool {
        if case .unavailable = result.outcome { return true }
        return false
    }
}

private struct ComparisonSupplementaryMetrics: View {
    let execution: PromptExecution
    let descriptor: EngineDescriptor

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 22) {
                MetricView(
                    title: "Contexte · \(contextQualification.rawValue)",
                    value: descriptor.contextWindow.count > 0 ? "\(descriptor.contextWindow.count) tokens" : "Non fourni"
                )
                MetricView(title: "Coût · \(costQualification.rawValue)", value: costValue)
            }
            if case .device = descriptor.dataDestination, let resources = execution.resourceMetrics {
                HStack(spacing: 22) {
                    MetricView(
                        title: "Mémoire · \(MetricQualification.measured.rawValue)",
                        value: ByteCountFormatter.string(fromByteCount: Int64(resources.memoryAfterBytes), countStyle: .memory)
                    )
                    MetricView(
                        title: "Thermique · \(MetricQualification.measured.rawValue)",
                        value: "\(resources.thermalBefore.label) → \(resources.thermalAfter.label)"
                    )
                }
            }
        }
    }

    private var contextQualification: MetricQualification {
        descriptor.contextWindow.count == 0
            ? .notProvided
            : (descriptor.contextWindow.accuracy == .exact ? .exact : .estimated)
    }

    private var costQualification: MetricQualification {
        switch descriptor.dataDestination {
        case .device: .notApplicable
        case .applePrivateCloud: .notProvided
        case .thirdPartyCloud: execution.cloudMetrics?.estimatedCost == nil ? .notProvided : .estimated
        }
    }

    private var costValue: String {
        guard let metrics = execution.cloudMetrics, let cost = metrics.estimatedCost else {
            return costQualification == .notApplicable ? "Non applicable" : "Non fourni"
        }
        return cost.formatted(.number.precision(.fractionLength(6))) + " " + (metrics.currencyCode ?? "")
    }
}

extension ThermalLevel {
    var label: String {
        switch self {
        case .nominal: "nominal"
        case .fair: "modéré"
        case .serious: "sérieux"
        case .critical: "critique"
        }
    }
}

private struct ResponseContentView: View {
    let response: String
    let comparisonResponse: String?

    var body: some View {
        let content = ReasoningContent.parse(response)
        VStack(alignment: .leading, spacing: 10) {
            if let reasoning = content.reasoning {
                DisclosureGroup("Raisonnement du modèle") {
                    Text(reasoning)
                        .font(.callout.monospaced())
                        .textSelection(.enabled)
                        .padding(.top, 6)
                }
                .tint(.purple)
            }
            Text(highlighted(content.answer))
                .textSelection(.enabled)
        }
    }

    private func highlighted(_ text: String) -> AttributedString {
        var attributed = AttributedString(text)
        guard let comparisonResponse, comparisonResponse != response else { return attributed }
        let baselineWords = Set(comparisonResponse.lowercased().split(whereSeparator: \.isWhitespace).map(String.init))
        var searchStart = text.startIndex
        for word in text.split(whereSeparator: \.isWhitespace) {
            let value = String(word)
            guard !baselineWords.contains(value.lowercased()),
                  let stringRange = text.range(of: value, range: searchStart..<text.endIndex),
                  let range = Range(stringRange, in: attributed) else { continue }
            attributed[range].backgroundColor = .orange.opacity(0.22)
            attributed[range].underlineStyle = .single
            searchStart = stringRange.upperBound
        }
        return attributed
    }
}

private struct PromptInputDetailsView: View {
    let details: PromptInputDetails
    @State private var presentation: PreparedInputPresentation = .pedagogical

    var body: some View {
        DisclosureGroup("Inspecter l’entrée du modèle") {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 24) {
                    MetricView(title: "Prompt utilisateur", value: tokenValue(details.userTokens))
                    if let templateTokens = details.templateTokens {
                        MetricView(title: "Système + gabarit", value: "\(templateTokens) exacts")
                    }
                    if let complete = details.completeInputTokens {
                        MetricView(title: "Entrée complète", value: tokenValue(complete))
                    }
                    PromptInputHelpButton()
                }
                if let note = details.internalRepresentationNote {
                    Label(note, systemImage: "eye.slash")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                if let renderedInput = details.renderedInput {
                    HStack {
                        Text("Représentation préparée par le tokenizer")
                            .font(.headline)
                        Spacer()
                        Picker("Présentation", selection: $presentation) {
                            ForEach(PreparedInputPresentation.allCases) { option in
                                Text(option.title).tag(option)
                            }
                        }
                        .pickerStyle(.segmented)
                        .frame(maxWidth: 320)
                        Button("Copier l’entrée complète", systemImage: "doc.on.doc") {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(renderedInput, forType: .string)
                        }
                        .labelStyle(.iconOnly)
                        .help("Copier l’entrée complète")
                    }
                    if presentation == .pedagogical, !details.preparedSegments.isEmpty {
                        PreparedPromptBlocksView(segments: details.preparedSegments)
                    } else {
                        PreparedPromptRawView(text: renderedInput)
                    }
                }
            }
            .padding(.top, 8)
        }
    }

    private func tokenValue(_ value: TokenMeasurement) -> String {
        "\(value.count) \(value.accuracy == .exact ? "exacts" : "estimés")"
    }
}

private enum PreparedInputPresentation: String, CaseIterable, Identifiable {
    case pedagogical
    case raw

    var id: Self { self }
    var title: String { self == .pedagogical ? "Vue pédagogique" : "Texte brut exact" }
}

private struct PreparedPromptBlocksView: View {
    let segments: [PreparedPromptSegment]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            PreparedPromptLegendView(kinds: uniqueKinds)
            ForEach(segments) { segment in
                PreparedPromptBlockView(segment: segment)
            }
            Label(
                "Les blocs sont une aide visuelle. Le texte brut exact reste la source de vérité.",
                systemImage: "checkmark.shield"
            )
            .font(.caption)
            .foregroundStyle(.secondary)
        }
    }

    private var uniqueKinds: [PreparedPromptSegmentKind] {
        PreparedPromptSegmentKind.allDisplayCases.filter { kind in
            segments.contains { $0.kind == kind }
        }
    }
}

private struct PreparedPromptLegendView: View {
    let kinds: [PreparedPromptSegmentKind]

    var body: some View {
        HStack(spacing: 14) {
            ForEach(kinds, id: \.rawValue) { kind in
                Label(kind.title, systemImage: kind.symbol)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(kind.color)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Légende des blocs de l’entrée préparée")
    }
}

private struct PreparedPromptBlockView: View {
    let segment: PreparedPromptSegment
    @State private var isExpanded = false

    var body: some View {
        DisclosureGroup(isExpanded: $isExpanded) {
            ScrollView(.horizontal) {
                Text(segment.text)
                    .font(.caption.monospaced())
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, 6)
            }
        } label: {
            HStack {
                Label(segment.kind.title, systemImage: segment.kind.symbol)
                    .font(.callout.weight(.semibold))
                Spacer()
                Text(segment.text.count.formatted() + " caractères")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                Text(preview)
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .frame(maxWidth: 360, alignment: .leading)
            }
        }
        .tint(segment.kind.color)
        .padding(10)
        .background(segment.kind.color.opacity(0.09), in: .rect(cornerRadius: 9))
        .overlay {
            RoundedRectangle(cornerRadius: 9)
                .stroke(segment.kind.color.opacity(0.28), lineWidth: 1)
        }
        .accessibilityElement(children: .contain)
    }

    private var preview: String {
        segment.text.replacingOccurrences(of: "\n", with: " ↵ ")
    }
}

private struct PreparedPromptRawView: View {
    let text: String

    var body: some View {
        ScrollView([.horizontal, .vertical]) {
            Text(text)
                .font(.caption.monospaced())
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxHeight: 300)
        .padding(10)
        .background(.secondary.opacity(0.06), in: .rect(cornerRadius: 8))
    }
}

private extension PreparedPromptSegmentKind {
    static let allDisplayCases: [Self] = [.system, .user, .template, .generation]

    var title: String {
        switch self {
        case .system: "Message système"
        case .user: "Prompt utilisateur"
        case .template: "Gabarit et balises"
        case .generation: "Début de génération"
        }
    }

    var symbol: String {
        switch self {
        case .system: "gearshape.2"
        case .user: "person.fill"
        case .template: "chevron.left.forwardslash.chevron.right"
        case .generation: "sparkles"
        }
    }

    var color: Color {
        switch self {
        case .system: .purple
        case .user: .blue
        case .template: .orange
        case .generation: .green
        }
    }
}

private struct PromptInputHelpButton: View {
    @State private var isPresented = false

    var body: some View {
        Button("Comprendre l’entrée du modèle", systemImage: "questionmark.circle") {
            isPresented.toggle()
        }
        .labelStyle(.iconOnly)
        .buttonStyle(.plain)
        .popover(isPresented: $isPresented) {
            VStack(alignment: .leading, spacing: 10) {
                Label("Entrée préparée", systemImage: "text.badge.checkmark").font(.headline)
                Text("Le prompt utilisateur est le texte saisi. Le tokenizer peut lui ajouter un message système et des balises de conversation avant l’inférence.")
                Text("L’entrée complète est le nombre réellement traité par MLX. Foundation Models fournit le compte du texte demandé, mais ne publie pas sa représentation interne complète.")
                    .foregroundStyle(.secondary)
            }
            .padding(20)
            .frame(width: 400)
        }
    }
}

private struct ModuleIntroduction: View {
    let title: String
    let subtitle: String
    let symbol: String

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(title, systemImage: symbol).font(.largeTitle.bold())
            Text(subtitle).font(.title3).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct MetricView: View {
    let title: String
    let value: String

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text(value).font(.headline.monospacedDigit())
        }
    }
}
