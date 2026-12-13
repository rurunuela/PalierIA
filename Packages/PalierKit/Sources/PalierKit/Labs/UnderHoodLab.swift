import Foundation
import Observation

@MainActor
@Observable
public final class UnderHoodLabStore {
    public enum State: Equatable {
        case idle
        case loading(Double)
        case generating
        case completed
        case failed(String)
    }

    public var prompt = "La préfecture est"
    public var temperature = 0.7
    public var topP = 0.9
    public var maximumOutputTokens = 12
    public var applyChatTemplate = true
    public var usesFixedSeed = true
    public var seed = 42
    public var selectedModelID: String?
    public private(set) var models: [MLXModelProfile]
    public private(set) var selectedModelHasChatTemplate = false
    public private(set) var observations: [LogitObservation] = []
    public private(set) var response = ""
    public private(set) var inputDetails: PromptInputDetails?
    public private(set) var state: State = .idle
    public var selectedStep = 0

    private let diagnostic: MLXDiagnostic

    public init(
        models: [MLXModelProfile] = MLXModelCatalog.installedModels(),
        diagnostic: MLXDiagnostic = MLXDiagnostic()
    ) {
        self.models = models
        self.diagnostic = diagnostic
        selectedModelID = models.first?.id
        refreshInputCapabilities()
        applyRecommendedInputMode()
    }

    public var selectedModel: MLXModelProfile? {
        guard let selectedModelID else { return nil }
        return models.first { $0.id == selectedModelID }
    }

    public var currentObservation: LogitObservation? {
        guard observations.indices.contains(selectedStep) else { return nil }
        return observations[selectedStep]
    }

    public var canRun: Bool {
        selectedModel != nil
            && !prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && state != .generating
    }

    public func refreshModels() {
        models = MLXModelCatalog.installedModels()
        if !models.contains(where: { $0.id == selectedModelID }) {
            selectedModelID = models.first?.id
            refreshInputCapabilities()
            applyRecommendedInputMode()
        }
    }

    public func selectModel(id: String?) {
        guard selectedModelID != id else { return }
        selectedModelID = id
        inputDetails = nil
        refreshInputCapabilities()
        applyRecommendedInputMode()
    }

    public func applyRecommendedInputMode() {
        applyChatTemplate = selectedModel.map(Self.recommendsChatTemplate) ?? false
    }

    public static func recommendsChatTemplate(for model: MLXModelProfile) -> Bool {
        model.supportsChatTemplate && !model.name.localizedCaseInsensitiveContains("Base")
    }

    private func refreshInputCapabilities() {
        guard let selectedModel else {
            selectedModelHasChatTemplate = false
            return
        }
        selectedModelHasChatTemplate = selectedModel.supportsChatTemplate
            && MLXModelCache.hasChatTemplate(model: selectedModel)
    }

    public func run() async {
        guard let model = selectedModel else { return }
        observations = []
        response = ""
        inputDetails = nil
        selectedStep = 0
        state = .loading(0)

        do {
            let effectiveChatTemplate = applyChatTemplate && selectedModelHasChatTemplate
            inputDetails = try await CachedMLXTextTokenizer(profile: model).inspectPrompt(
                prompt,
                applyChatTemplate: effectiveChatTemplate
            )
            _ = try await diagnostic.observeLogits(
                model: model,
                prompt: prompt,
                temperature: temperature,
                topP: topP,
                maximumOutputTokens: maximumOutputTokens,
                applyChatTemplate: effectiveChatTemplate,
                seed: usesFixedSeed ? seed : nil,
                onObservation: { [weak self] observation in
                    Task { @MainActor in
                        self?.append(observation)
                    }
                },
                onChunk: { [weak self] text in
                    self?.response = text
                },
                progress: { [weak self] progress in
                    Task { @MainActor in
                        self?.state = .loading(progress)
                    }
                },
                ready: { [weak self] in
                    self?.state = .generating
                }
            )
            state = .completed
        } catch is CancellationError {
            state = .idle
        } catch {
            state = .failed(error.localizedDescription)
        }
    }

    public func selectPreviousStep() {
        selectedStep = max(0, selectedStep - 1)
    }

    public func selectNextStep() {
        selectedStep = min(max(0, observations.count - 1), selectedStep + 1)
    }

    private func append(_ observation: LogitObservation) {
        observations.append(observation)
        selectedStep = observations.count - 1
    }
}
