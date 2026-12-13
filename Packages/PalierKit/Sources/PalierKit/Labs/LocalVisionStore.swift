import Foundation
import Observation

@MainActor
@Observable
public final class LocalVisionStore {
    public var prompt = "Décris précisément cette image en français."
    public private(set) var imageURL: URL?
    public private(set) var state: ProbeState = .idle
    public let models: [MLXModelProfile]
    public private(set) var model: MLXModelProfile?

    @ObservationIgnored private let diagnostic = MLXDiagnostic()
    @ObservationIgnored private var activeTask: Task<Void, Never>?

    public init(models: [MLXModelProfile] = MLXModelCatalog.installedModels().filter { $0.modality == .visionLanguage }) {
        self.models = models
        let selectedID = UserDefaultsMLXModelSelection().selectedModelID()
        model = models.first { $0.id == selectedID } ?? models.first
    }

    public var canRun: Bool {
        model != nil && imageURL != nil && !prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !state.isRunning
    }

    public var requiresDownloadConfirmation: Bool {
        guard let model else { return false }
        return !MLXModelMetadataReader.cachedReport(expected: model.metadata).localState.isInstalled
    }

    public func selectImage(_ url: URL) {
        imageURL = url
        state = .idle
    }

    public func selectModel(id: String) async {
        guard !state.isRunning,
              let selected = models.first(where: { $0.id == id }),
              selected.id != model?.id else { return }
        await diagnostic.unload()
        model = selected
        UserDefaultsMLXModelSelection().saveSelectedModelID(selected.id)
        state = .idle
    }

    public func run() {
        guard canRun, let model, let imageURL else { return }
        let prompt = prompt
        state = .loading(0)
        activeTask = Task { [weak self] in
            guard let self else { return }
            let hasAccess = imageURL.startAccessingSecurityScopedResource()
            defer {
                if hasAccess { imageURL.stopAccessingSecurityScopedResource() }
            }
            do {
                let result = try await diagnostic.run(
                    model: model,
                    prompt: prompt,
                    temperature: 0.2,
                    maximumOutputTokens: 256,
                    imageURL: imageURL,
                    progress: { [weak self] fraction in
                        Task { @MainActor in self?.state = .loading(fraction) }
                    },
                    ready: { [weak self] in self?.state = .generating }
                )
                state = .success(result)
            } catch {
                state = .failure(DiagnosticError.message(for: error))
            }
            activeTask = nil
        }
    }

    public func cancel() {
        activeTask?.cancel()
    }
}
