import Foundation
import HuggingFace
import MLXLLM
import MLXLMCommon
import MLXVLM

struct MLXModelDescriptor: Sendable, Equatable {
    let id: String
    let revision: String
    let cacheDirectory: URL
    let modality: MLXModelProfile.Modality

    static let diagnostic = MLXModelDescriptor(profile: MLXModelCatalog.defaultModel)

    init(profile: MLXModelProfile, modality: MLXModelProfile.Modality? = nil) {
        id = profile.metadata.modelID
        revision = profile.metadata.revision
        cacheDirectory = DiagnosticConfiguration.mlxCacheDirectory
        self.modality = modality ?? profile.modality
    }

    init(id: String, revision: String, cacheDirectory: URL) {
        self.id = id
        self.revision = revision
        self.cacheDirectory = cacheDirectory
        self.modality = .text
    }
}

enum MLXModelLoader {
    static func load(
        descriptor: MLXModelDescriptor,
        progress: @escaping @Sendable (Double) -> Void
    ) async throws -> ModelContainer {
        let client = HubClient(
            host: HubClient.defaultHost,
            bearerToken: nil,
            cache: HubCache(cacheDirectory: descriptor.cacheDirectory)
        )
        let configuration = ModelConfiguration(id: descriptor.id, revision: descriptor.revision)
        let downloader = HuggingFaceDownloader(
            client: client,
            expectedMetadata: MLXModelCatalog.models.first { $0.id == descriptor.id }?.metadata
        )
        let tokenizerLoader = HuggingFaceTokenizerLoader()
        let progressHandler: @Sendable (Progress) -> Void = { update in
            progress(min(1, max(0, update.fractionCompleted)))
        }
        switch descriptor.modality {
        case .text:
            return try await LLMModelFactory.shared.loadContainer(
                from: downloader,
                using: tokenizerLoader,
                configuration: configuration,
                progressHandler: progressHandler
            )
        case .visionLanguage:
            return try await VLMModelFactory.shared.loadContainer(
                from: downloader,
                using: tokenizerLoader,
                configuration: configuration,
                progressHandler: progressHandler
            )
        }
    }
}
