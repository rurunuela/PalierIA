import Observation
import PalierKit
import SwiftUI

@MainActor
@Observable
final class MistralCloudStore {
    var models: [MistralRemoteModel] = []
    var selectedModelID = ""
    var prompt = "Explique en trois phrases la différence entre un modèle local et un modèle cloud."
    var temperature = 0.2
    var topP = 1.0
    var usesFixedSeed = false
    var seed = 42
    var maximumOutputTokens = 256
    private(set) var partialResponse = ""
    private(set) var execution: PromptExecution?
    private(set) var statusMessage = "Chargez le catalogue pour choisir un modèle."
    private(set) var isLoadingModels = false
    private(set) var isGenerating = false
    private(set) var monthlyInputTokens = 0
    private(set) var monthlyOutputTokens = 0

    private let keyStore: any APIKeyStoring
    private let client: MistralAPIClient
    private let transport: any MistralEventTransport
    private let preferences: any EnginePreferencesStoring
    private var generationTask: Task<Void, Never>?

    init(
        keyStore: any APIKeyStoring = KeychainAPIKeyStore.shared,
        client: MistralAPIClient = MistralAPIClient(),
        transport: any MistralEventTransport = URLSessionMistralEventTransport(),
        preferences: any EnginePreferencesStoring = UserDefaultsEnginePreferences()
    ) {
        self.keyStore = keyStore
        self.client = client
        self.transport = transport
        self.preferences = preferences
        monthlyInputTokens = UserDefaults.standard.integer(forKey: Self.monthlyKey + ".input")
        monthlyOutputTokens = UserDefaults.standard.integer(forKey: Self.monthlyKey + ".output")
    }

    func loadModels() async {
        guard !isLoadingModels else { return }
        isLoadingModels = true
        defer { isLoadingModels = false }
        do {
            guard let apiKey = try keyStore.read(), !apiKey.isEmpty else {
                statusMessage = "Ajoutez d’abord votre clé dans Réglages › Moteurs."
                return
            }
            models = try await client.models(apiKey: apiKey).sorted { $0.id < $1.id }
            if !models.contains(where: { $0.id == selectedModelID }) {
                selectedModelID = models.first?.id ?? ""
            }
            UserDefaults.standard.set(selectedModelID, forKey: "mistral.selected-model")
            statusMessage = models.isEmpty ? "Aucun modèle disponible pour cette clé." : "\(models.count) modèle(s) disponible(s)."
        } catch is CancellationError {
            statusMessage = "Chargement annulé."
        } catch {
            statusMessage = error.localizedDescription
        }
    }

    func generate() {
        guard !isGenerating, !selectedModelID.isEmpty, !prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        generationTask = Task {
            isGenerating = true
            partialResponse = ""
            execution = nil
            defer { isGenerating = false }
            do {
                let model = models.first { $0.id == selectedModelID }
                let executor = MistralPromptExecutor(
                    modelID: selectedModelID,
                    contextLength: model?.maxContextLength,
                    apiKeyStore: keyStore,
                    transport: transport,
                    pricing: configuredPricing
                )
                let version = try PromptVersion(
                    promptID: PromptID(rawValue: UUID()),
                    revision: 1,
                    content: prompt
                )
                execution = try await executor.executeStreaming(
                    prompt: version,
                    settings: GenerationSettings(
                        temperature: temperature,
                        topP: topP,
                        maximumOutputTokens: maximumOutputTokens,
                        seed: usesFixedSeed ? seed : nil
                    )
                ) { text in
                    self.partialResponse = text
                }
                recordMonthlyUsage(execution)
                statusMessage = "Réponse terminée."
            } catch is CancellationError {
                statusMessage = "Génération annulée."
            } catch {
                statusMessage = error.localizedDescription
            }
        }
    }

    private var configuredPricing: MistralPricing? {
        let input = preferences.inputPrice()
        let output = preferences.outputPrice()
        guard input > 0 || output > 0 else { return nil }
        return MistralPricing(
            inputPerMillionTokens: Decimal(input),
            outputPerMillionTokens: Decimal(output),
            currencyCode: "EUR"
        )
    }

    private func recordMonthlyUsage(_ execution: PromptExecution?) {
        guard let execution, let output = execution.tokens.output?.count else { return }
        monthlyInputTokens += execution.tokens.input.count
        monthlyOutputTokens += output
        UserDefaults.standard.set(monthlyInputTokens, forKey: Self.monthlyKey + ".input")
        UserDefaults.standard.set(monthlyOutputTokens, forKey: Self.monthlyKey + ".output")
    }

    private static var monthlyKey: String {
        let components = Calendar(identifier: .gregorian).dateComponents([.year, .month], from: Date())
        return "mistral-usage.\(components.year ?? 0)-\(components.month ?? 0)"
    }

    func cancel() {
        generationTask?.cancel()
        generationTask = nil
    }
}

struct MistralCloudView: View {
    @State private var store = MistralCloudStore()

    var body: some View {
        @Bindable var store = store
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                MistralIntroduction(
                    title: "Mistral API",
                    subtitle: "Testez un modèle cloud avec streaming et métriques réseau comparables.",
                    symbol: "cloud"
                )
                Label("Cloud — envoyé à Mistral", systemImage: "network")
                    .font(.headline)
                    .foregroundStyle(.orange)
                GroupBox("Requête") {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            Picker("Modèle", selection: $store.selectedModelID) {
                                ForEach(store.models) { model in
                                    Text(model.id).tag(model.id)
                                }
                            }
                            Button(store.isLoadingModels ? "Chargement…" : "Charger les modèles") {
                                Task { await store.loadModels() }
                            }
                            .disabled(store.isLoadingModels || store.isGenerating)
                        }
                        TextEditor(text: $store.prompt)
                            .font(.body.monospaced())
                            .frame(minHeight: 130)
                            .padding(6)
                            .background(.background, in: .rect(cornerRadius: 8))
                        HStack(spacing: 16) {
                            Text("Température \(store.temperature.formatted(.number.precision(.fractionLength(1))))")
                            Slider(value: $store.temperature, in: 0...1, step: 0.1)
                        }
                        HStack(spacing: 16) {
                            Text("Top-p \(store.topP.formatted(.number.precision(.fractionLength(1))))")
                            Slider(value: $store.topP, in: 0.1...1, step: 0.1)
                        }
                        HStack(spacing: 20) {
                            Toggle("Graine fixe", isOn: $store.usesFixedSeed)
                                .toggleStyle(.switch)
                                .fixedSize()
                            Stepper("Graine \(store.seed)", value: $store.seed, in: 0...Int.max)
                                .disabled(!store.usesFixedSeed)
                            Stepper("Sortie maximale demandée : \(store.maximumOutputTokens) tokens", value: $store.maximumOutputTokens, in: 1...8_192)
                        }
                        GenerationSettingsGuide(descriptor: mistralDescriptor)
                        HStack {
                            Button("Envoyer à Mistral", systemImage: "paperplane.fill", action: store.generate)
                                .buttonStyle(.borderedProminent)
                                .disabled(store.isGenerating || store.selectedModelID.isEmpty || store.prompt.isEmpty)
                            if store.isGenerating {
                                Button("Annuler", systemImage: "stop.circle", action: store.cancel)
                            }
                            Text(store.statusMessage).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    .padding(.top, 8)
                }
                if store.isGenerating || !store.partialResponse.isEmpty {
                    GroupBox("Réponse en streaming") {
                        Text(store.partialResponse.isEmpty ? "En attente du premier token…" : store.partialResponse)
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.top, 8)
                    }
                }
                if let execution = store.execution {
                    MistralMetricsCard(execution: execution)
                }
                Text("Consommation locale estimée ce mois-ci : \(store.monthlyInputTokens) tokens d’entrée · \(store.monthlyOutputTokens) tokens de sortie")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Link("Voir ma consommation officielle Mistral", destination: URL(string: "https://console.mistral.ai/usage/")!)
            }
            .padding(28)
            .frame(maxWidth: 1050)
            .frame(maxWidth: .infinity)
        }
        .background(.quaternary.opacity(0.3))
        .navigationTitle("Mistral API")
    }

    private var mistralDescriptor: EngineDescriptor {
        EngineDescriptor(
            reference: EngineReference(id: "mistral.api.settings"),
            name: "Mistral API",
            kind: .thirdPartyCloud(provider: "Mistral"),
            state: .ready,
            contextWindow: TokenMeasurement(count: 0, accuracy: .estimated),
            dataDestination: .thirdPartyCloud(provider: "Mistral"),
            capabilities: EngineCapabilities(
                reasoning: true,
                images: false,
                structuredOutput: true,
                supported: [.streaming, .temperature, .topP, .seed, .outputTokenLimit, .reasoning, .structuredOutput, .exactTokenMetrics, .performanceMetrics]
            ),
            recommendedFormats: [.plainText, .markdown, .json]
        )
    }
}

private struct MistralMetricsCard: View {
    let execution: PromptExecution

    var body: some View {
        GroupBox("Métriques · réseau inclus") {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 28) {
                    MistralMetric(title: "Entrée exacte", value: "\(execution.tokens.input.count) tokens")
                    MistralMetric(title: "Sortie exacte", value: "\(execution.tokens.output?.count ?? 0) tokens")
                    MistralMetric(title: "Premier token mesuré", value: duration(execution.timing.timeToFirstToken))
                    MistralMetric(title: "Durée mesurée", value: duration(execution.timing.total))
                    MistralMetric(title: "Débit mesuré", value: throughput)
                }
                if let metrics = execution.cloudMetrics, let cost = metrics.estimatedCost {
                    Text("Coût estimé : \(cost.formatted(.number.precision(.fractionLength(6)))) \(metrics.currencyCode ?? "")")
                        .font(.callout)
                } else {
                    Text("Coût estimé indisponible : renseignez les tarifs dans Réglages.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                if let headers = execution.cloudMetrics?.rateLimitHeaders, !headers.isEmpty {
                    Text(headers.sorted { $0.key < $1.key }.map { "\($0.key): \($0.value)" }.joined(separator: " · "))
                        .font(.caption.monospaced())
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.top, 8)
        }
    }

    private func duration(_ value: Duration?) -> String {
        guard let value else { return "Non fourni" }
        let components = value.components
        let seconds = Double(components.seconds) + Double(components.attoseconds) / 1e18
        return seconds.formatted(.number.precision(.fractionLength(2))) + " s"
    }

    private var throughput: String {
        guard let count = execution.tokens.output?.count else { return "Non fourni" }
        let components = execution.timing.generation.components
        let seconds = Double(components.seconds) + Double(components.attoseconds) / 1e18
        guard seconds > 0 else { return "Non fourni" }
        return (Double(count) / seconds).formatted(.number.precision(.fractionLength(1))) + " tokens/s"
    }
}

private struct MistralIntroduction: View {
    let title: String
    let subtitle: String
    let symbol: String

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: symbol).font(.largeTitle)
            VStack(alignment: .leading) {
                Text(title).font(.largeTitle.bold())
                Text(subtitle).foregroundStyle(.secondary)
            }
        }
    }
}

private struct MistralMetric: View {
    let title: String
    let value: String

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text(value).font(.headline)
        }
    }
}
