import Foundation
import MLXLLM
import MLXLMCommon

public actor MLXDiagnostic {
    private var loadedModel: (id: String, modality: MLXModelProfile.Modality, container: ModelContainer)?

    public init() {}

    public func run(
        model profile: MLXModelProfile,
        progress: @escaping @Sendable (Double) -> Void,
        ready: @escaping @MainActor @Sendable () -> Void
    ) async throws -> DiagnosticResult {
        try await run(
            model: profile,
            prompt: DiagnosticConfiguration.mlxPrompt,
            temperature: 0,
            maximumOutputTokens: 64,
            progress: progress,
            ready: ready
        )
    }

    public func run(
        model profile: MLXModelProfile,
        prompt: String,
        temperature: Double,
        maximumOutputTokens: Int,
        applyChatTemplate: Bool = true,
        seed: Int? = nil,
        imageURL: URL? = nil,
        onChunk: @escaping @MainActor @Sendable (String) -> Void = { _ in },
        progress: @escaping @Sendable (Double) -> Void,
        ready: @escaping @MainActor @Sendable () -> Void
    ) async throws -> DiagnosticResult {
        let clock = ContinuousClock()
        let loadingStart = clock.now
        let loadingModality: MLXModelProfile.Modality = imageURL == nil ? .text : profile.modality
        let container: ModelContainer
        if let loadedModel,
           loadedModel.id == profile.id,
           loadedModel.modality == loadingModality {
            container = loadedModel.container
        } else {
            loadedModel = nil
            container = try await MLXModelLoader.load(
                descriptor: MLXModelDescriptor(profile: profile, modality: loadingModality),
                progress: progress
            )
            try Task.checkCancellation()
            loadedModel = (profile.id, loadingModality, container)
        }
        let loadingDuration = loadingStart.duration(to: clock.now)
        await ready()
        try Task.checkCancellation()
        let generationStart = clock.now
        let images: [UserInput.Image] = imageURL.map { [.url($0)] } ?? []
        let userInput = applyChatTemplate
            ? UserInput(prompt: prompt, images: images)
            : UserInput(prompt: .text(prompt), images: images)
        let input = try await container.prepare(input: userInput)
        let stream = try await container.generate(
            input: input,
            parameters: GenerateParameters(
                maxTokens: max(1, maximumOutputTokens),
                temperature: Float(temperature),
                seed: seed.map { UInt64(max(0, $0)) }
            )
        )
        var response = ""
        var completion: GenerateCompletionInfo?
        var timeToFirstToken: Duration?
        for await event in stream {
            try Task.checkCancellation()
            if let chunk = event.chunk {
                if timeToFirstToken == nil, !chunk.isEmpty {
                    timeToFirstToken = generationStart.duration(to: clock.now)
                }
                response += chunk
                await onChunk(response)
            }
            if let info = event.info {
                completion = info
            }
        }
        try Task.checkCancellation()
        guard let completion else {
            throw DiagnosticError.operationFailed("La génération MLX n’a pas fourni ses mesures de tokens.")
        }
        return try DiagnosticResult(
            response: response,
            promptTokens: completion.promptTokenCount,
            generatedTokens: completion.generationTokenCount,
            duration: generationStart.duration(to: clock.now),
            loadingDuration: loadingDuration,
            timeToFirstToken: timeToFirstToken,
            model: DiagnosticModelReference(
                id: profile.metadata.modelID,
                revision: profile.metadata.revision
            )
        )
    }

    public func unload() {
        loadedModel = nil
    }

    public func observeLogits(
        model profile: MLXModelProfile,
        prompt: String,
        temperature: Double,
        topP: Double,
        maximumOutputTokens: Int,
        applyChatTemplate: Bool = true,
        seed: Int?,
        onObservation: @escaping @Sendable (LogitObservation) -> Void,
        onChunk: @escaping @MainActor @Sendable (String) -> Void,
        progress: @escaping @Sendable (Double) -> Void,
        ready: @escaping @MainActor @Sendable () -> Void
    ) async throws -> String {
        let container: ModelContainer
        if let loadedModel,
           loadedModel.id == profile.id,
           loadedModel.modality == .text {
            container = loadedModel.container
        } else {
            loadedModel = nil
            container = try await MLXModelLoader.load(
                descriptor: MLXModelDescriptor(profile: profile, modality: .text),
                progress: progress
            )
            try Task.checkCancellation()
            loadedModel = (profile.id, .text, container)
        }

        await ready()
        let userInput = applyChatTemplate
            ? UserInput(prompt: prompt)
            : UserInput(prompt: .text(prompt))
        let input = try await container.prepare(input: userInput)
        let parameters = GenerateParameters(
            maxTokens: max(1, maximumOutputTokens),
            temperature: Float(temperature),
            topP: Float(topP),
            seed: seed.map { UInt64(max(0, $0)) }
        )
        let tokenizer = await container.tokenizer
        let components = GenerationComponents(logitProcessorFactory: {
            RawLogitObservationProcessor(
                decode: { tokenizer.decode(tokenIds: $0) },
                observation: onObservation
            )
        })
        let stream = try await container.perform(nonSendable: input) { context, preparedInput in
            try MLXLMCommon.generate(
                input: preparedInput,
                parameters: parameters,
                context: context,
                components: components
            )
        }

        var response = ""
        for await event in stream {
            try Task.checkCancellation()
            if let chunk = event.chunk {
                response += chunk
                await onChunk(response)
            }
        }
        return response
    }
}
