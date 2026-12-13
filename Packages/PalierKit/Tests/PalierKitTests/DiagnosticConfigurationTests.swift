import Foundation
import Testing

@Test func mlxLogitSpikeUsesPublicSamplingSurfaceWithoutClaimingFilteredProbabilities() {
    #expect(MLXSamplingSurface.samplerName(temperature: 0, topP: 1, seed: 42) == "ArgMaxSampler")
    #expect(MLXSamplingSurface.samplerName(temperature: 0.7, topP: 0.9, seed: 42) == "TopPSampler")
    #expect(MLXLogitSpikeDecision.result.contains(.exactRawLogitsAndChosenToken))
    #expect(MLXLogitSpikeDecision.result.contains(.unavailablePostSamplingDistribution))
}

@Test func rawLogitAnalyzerReturnsNormalizedCandidatesInDescendingOrder() throws {
    let candidates = RawLogitAnalyzer.topCandidates(logits: [0, 2, 1, -1], limit: 3)

    #expect(candidates.map(\.tokenID) == [1, 2, 0])
    #expect(candidates[0].rawLogit == 2)
    #expect(candidates[0].rawProbability > candidates[1].rawProbability)
    let all = RawLogitAnalyzer.topCandidates(logits: [0, 2, 1, -1], limit: 4)
    #expect(abs(all.map(\.rawProbability).reduce(0, +) - 1) < 0.000_001)
}

@Test func rawLogitAnalyzerHandlesEmptyAndInvalidLimits() {
    #expect(RawLogitAnalyzer.topCandidates(logits: []).isEmpty)
    #expect(RawLogitAnalyzer.topCandidates(logits: [1, 2], limit: 0).isEmpty)
}
@testable import PalierKit

@Test func modelIsSmallAndExplicitlyIdentified() {
    #expect(DiagnosticConfiguration.modelID.hasPrefix("mlx-community/"))
    #expect(DiagnosticConfiguration.approximateDownloadBytes < 100_000_000)
}

@Test func mlxConfigMetadataIsDecoded() throws {
    let data = Data(
        """
        {
          "architectures": ["LlamaForCausalLM"],
          "max_position_embeddings": 2048,
          "quantization_config": { "bits": 4, "group_size": 64 },
          "vocab_size": 49152
        }
        """.utf8
    )

    let metadata = try JSONDecoder().decode(MLXLocalModelMetadata.self, from: data)

    #expect(metadata.architecture == "LlamaForCausalLM")
    #expect(metadata.contextLength == 2_048)
    #expect(metadata.quantizationBits == 4)
    #expect(metadata.quantizationGroupSize == 64)
    #expect(metadata.vocabularySize == 49_152)
    #expect(MLXModelMetadataReader.differences(
        between: DiagnosticConfiguration.mlxMetadata,
        and: metadata
    ).isEmpty)
}

@Test func ministralVisionConfigurationIsDecodedFromNestedTextConfig() throws {
    let data = Data(
        """
        {
          "architectures": ["Mistral3ForConditionalGeneration"],
          "quantization": { "bits": 4, "group_size": 64 },
          "text_config": {
            "max_position_embeddings": 262144,
            "vocab_size": 131072
          }
        }
        """.utf8
    )

    let metadata = try JSONDecoder().decode(MLXLocalModelMetadata.self, from: data)
    let ministral = try #require(
        MLXModelCatalog.models.first { $0.id == "mlx-community/Ministral-3-3B-Instruct-2512-4bit" }
    )

    #expect(ministral.modality == .visionLanguage)
    #expect(ministral.metadata.revision == "a962dcb09eee4169c890e544c9eb938f1113fdee")
    #expect(MLXModelMetadataReader.differences(between: ministral.metadata, and: metadata).isEmpty)
}

@Test func ministralBaseIsPinnedAndClearlySeparatedFromInstruct() throws {
    let base = try #require(
        MLXModelCatalog.models.first { $0.id == "mlx-community/Ministral-3-3B-Base-2512-4bit" }
    )

    #expect(base.modality == .visionLanguage)
    #expect(base.metadata.revision == "853f50105f14039a2acba1d9d380efdecc674dd4")
    #expect(base.metadata.approximateDownloadBytes == 2_800_000_000)
    #expect(base.limitations.contains("non instruction-tuné"))
}

@Test func ministralReasoningIsPinnedAndMultimodal() throws {
    let reasoning = try #require(
        MLXModelCatalog.models.first { $0.id == "mlx-community/Ministral-3-3B-Reasoning-2512-4bit" }
    )

    #expect(reasoning.modality == .visionLanguage)
    #expect(reasoning.metadata.revision == "2cd2087aad40c28747f8ede17851de6035f12b16")
    #expect(reasoning.metadata.contextLength == 262_144)
    #expect(reasoning.metadata.approximateDownloadBytes == 2_750_000_000)
    #expect(reasoning.recommendedUse.contains("Raisonnement"))
    #expect(!reasoning.supportsChatTemplate)
}

@Test func chatTemplateDetectorFindsStandaloneTemplate() throws {
    let directory = FileManager.default.temporaryDirectory
        .appending(path: UUID().uuidString, directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    try "{{ messages }}".write(
        to: directory.appending(path: "chat_template.jinja"),
        atomically: true,
        encoding: .utf8
    )

    #expect(MLXChatTemplateDetector.hasTemplate(in: directory))
}

@Test func chatTemplateDetectorRejectsNullConfiguration() throws {
    let directory = FileManager.default.temporaryDirectory
        .appending(path: UUID().uuidString, directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    try #"{"chat_template":null}"#.write(
        to: directory.appending(path: "tokenizer_config.json"),
        atomically: true,
        encoding: .utf8
    )

    #expect(!MLXChatTemplateDetector.hasTemplate(in: directory))
}

@Test func cachedMetadataIsReadWithoutNetwork() throws {
    let cache = FileManager.default.temporaryDirectory
        .appending(path: "PalierIA-T003-\(UUID().uuidString)", directoryHint: .isDirectory)
    let config = cache
        .appending(path: "models--mlx-community--SmolLM-135M-Instruct-4bit/snapshots")
        .appending(path: DiagnosticConfiguration.modelRevision)
        .appending(path: "config.json")
    try FileManager.default.createDirectory(
        at: config.deletingLastPathComponent(),
        withIntermediateDirectories: true
    )
    defer { try? FileManager.default.removeItem(at: cache) }
    try Data(
        """
        {
          "architectures": ["UnexpectedArchitecture"],
          "max_position_embeddings": 4096,
          "quantization_config": { "bits": 8, "group_size": 32 },
          "vocab_size": 50000
        }
        """.utf8
    ).write(to: config)

    let expected = MLXModelMetadata(
        modelID: DiagnosticConfiguration.modelID,
        revision: DiagnosticConfiguration.modelRevision,
        architecture: "LlamaForCausalLM",
        contextLength: 2_048,
        parameterCount: 135_000_000,
        quantizationBits: 4,
        quantizationGroupSize: 64,
        vocabularySize: 49_152,
        approximateDownloadBytes: 79_000_000,
        primaryLanguage: "Anglais",
        license: "Apache 2.0"
    )
    let report = MLXModelMetadataReader.cachedReport(expected: expected, cacheDirectory: cache)

    guard case .differs(_, let differences) = report.localState else {
        Issue.record("Les divergences du config.json local devaient être signalées.")
        return
    }
    #expect(differences.contains("architecture"))
    #expect(differences.contains("fenêtre de contexte"))
    #expect(differences.contains("quantification"))
    #expect(differences.contains("groupe de quantification"))
    #expect(differences.contains("vocabulaire"))
}

@Test func missingCacheDoesNotTriggerMetadataDownload() {
    let missingCache = FileManager.default.temporaryDirectory
        .appending(path: "PalierIA-T003-missing-\(UUID().uuidString)", directoryHint: .isDirectory)

    let report = MLXModelMetadataReader.cachedReport(cacheDirectory: missingCache)

    #expect(report.localState == .notCached)
    #expect(!FileManager.default.fileExists(atPath: missingCache.path))
}

@Test func incompleteModelIsNotInstalledAndPurgeIsScopedToOneModel() throws {
    let cache = FileManager.default.temporaryDirectory
        .appending(path: "PalierIA-model-library-\(UUID().uuidString)", directoryHint: .isDirectory)
    defer { try? FileManager.default.removeItem(at: cache) }
    let model = MLXModelCatalog.defaultModel
    let repositoryDirectory = cache.appending(
        path: "models--\(model.id.replacingOccurrences(of: "/", with: "--"))",
        directoryHint: .isDirectory
    )
    let config = repositoryDirectory
        .appending(path: "snapshots", directoryHint: .isDirectory)
        .appending(path: model.metadata.revision, directoryHint: .isDirectory)
        .appending(path: "config.json")
    try FileManager.default.createDirectory(at: config.deletingLastPathComponent(), withIntermediateDirectories: true)
    try Data(
        """
        {
          "architectures": ["LlamaForCausalLM"],
          "max_position_embeddings": 2048,
          "quantization_config": { "bits": 4, "group_size": 64 },
          "vocab_size": 49152
        }
        """.utf8
    ).write(to: config)
    let unrelated = cache.appending(path: "keep.txt")
    try Data("keep".utf8).write(to: unrelated)

    #expect(MLXModelCatalog.installedModels(cacheDirectory: cache).isEmpty)
    let storage = MLXModelCache.storageReport(model: model, cacheDirectory: cache)
    #expect(storage.announcedBytes == model.metadata.approximateDownloadBytes)
    #expect((storage.occupiedBytes ?? 0) > 0)
    let freedBytes = try MLXModelCache.purge(model: model, cacheDirectory: cache)
    #expect(freedBytes == storage.occupiedBytes)
    #expect(!FileManager.default.fileExists(atPath: repositoryDirectory.path))
    #expect(FileManager.default.fileExists(atPath: unrelated.path))
}

@Test func modelLibraryMemoryEstimateIsExplicitAndConservative() {
    let model = MLXModelCatalog.defaultModel
    let storage = MLXModelCache.storageReport(
        model: model,
        cacheDirectory: FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    )

    #expect(storage.estimatedMemoryBytes > storage.announcedBytes)
    #expect(storage.isEstimatedToFit(physicalMemoryBytes: UInt64(storage.estimatedMemoryBytes) * 2))
    #expect(!storage.isEstimatedToFit(physicalMemoryBytes: UInt64(storage.estimatedMemoryBytes)))
}

@Test func downloadedWeightsRequireExactSizeAndSHA256() throws {
    let cache = FileManager.default.temporaryDirectory
        .appending(path: "PalierIA-integrity-\(UUID().uuidString)", directoryHint: .isDirectory)
    defer { try? FileManager.default.removeItem(at: cache) }
    let expected = MLXModelMetadata(
        modelID: "tests/tiny-model",
        revision: "0123456789012345678901234567890123456789",
        architecture: "LlamaForCausalLM",
        contextLength: 16,
        parameterCount: 1,
        quantizationBits: 4,
        quantizationGroupSize: 64,
        vocabularySize: 32,
        approximateDownloadBytes: 3,
        weightFileSize: 3,
        weightSHA256: "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad",
        primaryLanguage: "Test",
        license: "Test"
    )
    let snapshot = cache
        .appending(path: "models--tests--tiny-model/snapshots", directoryHint: .isDirectory)
        .appending(path: expected.revision, directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: snapshot, withIntermediateDirectories: true)
    try Data("ab".utf8).write(to: snapshot.appending(path: "model.safetensors"))

    #expect(throws: MLXModelIntegrityError.self) {
        try MLXModelMetadataReader.verifyDownloadedWeights(
            expected: expected,
            snapshotDirectory: snapshot,
            cacheDirectory: cache
        )
    }

    try Data("abc".utf8).write(to: snapshot.appending(path: "model.safetensors"))
    try MLXModelMetadataReader.verifyDownloadedWeights(
        expected: expected,
        snapshotDirectory: snapshot,
        cacheDirectory: cache
    )
}

@Test func mlxMetadataFormattingIsStableInFrench() {
    #expect(DiagnosticFormatting.parameterCount(135_000_000) == "135 millions")
    #expect(DiagnosticFormatting.quantization(bits: 4, groupSize: 64) == "4 bits · groupe 64")
}

@Test func chunkManifestSkipsOnlyCompletedAlignedRanges() throws {
    let chunkSize = ChunkDownloadManifest.chunkSize
    let manifest = ChunkDownloadManifest(
        totalBytes: chunkSize * 2 + 17,
        chunkSize: chunkSize,
        completedRangeIndexes: [0, 2]
    )

    #expect(manifest.contains(0 ..< chunkSize))
    #expect(!manifest.contains(chunkSize ..< chunkSize * 2))
    #expect(manifest.contains(chunkSize * 2 ..< chunkSize * 2 + 17))
    #expect(!manifest.contains(1 ..< chunkSize + 1))

    let encoded = try JSONEncoder().encode(manifest)
    #expect(try JSONDecoder().decode(ChunkDownloadManifest.self, from: encoded) == manifest)
}

private actor DownloadAttemptCounter {
    private(set) var value = 0

    func increment() -> Int {
        value += 1
        return value
    }
}

@Test func transientDownloadTimeoutIsRetried() async throws {
    let attempts = DownloadAttemptCounter()
    let result: String = try await DownloadRetryPolicy.run(
        maximumAttempts: 3,
        delay: .zero
    ) { _ in
        let attempt = await attempts.increment()
        if attempt < 3 { throw URLError(.timedOut) }
        return "terminé"
    }

    #expect(result == "terminé")
    #expect(await attempts.value == 3)
}

@Test func permanentDownloadErrorIsNotRetried() async {
    let attempts = DownloadAttemptCounter()

    await #expect(throws: CocoaError.self) {
        let _: String = try await DownloadRetryPolicy.run(
            maximumAttempts: 3,
            delay: .zero
        ) { _ in
            _ = await attempts.increment()
            throw CocoaError(.fileReadCorruptFile)
        }
    }

    #expect(await attempts.value == 1)
}

/// Test réseau optionnel : `PALIERIA_RUN_NETWORK_TESTS=1` télécharge environ 79 Mo.
@Test func smolLM135MDownloadsAndPassesIntegrityCheck() async throws {
    guard ProcessInfo.processInfo.environment["PALIERIA_RUN_NETWORK_TESTS"] == "1" else {
        return
    }
    let directory = FileManager.default.temporaryDirectory
        .appending(path: "PalierIA-SmolLM-download-\(UUID().uuidString)", directoryHint: .isDirectory)
    defer { try? FileManager.default.removeItem(at: directory) }
    let profile = MLXModelCatalog.defaultModel
    let snapshot = try await MLXModelDownloadIntegration.download(
        profile: profile,
        cacheDirectory: directory
    )

    let weights = snapshot.appending(path: "model.safetensors").resolvingSymlinksInPath()
    let size = try weights.resourceValues(forKeys: [.fileSizeKey]).fileSize
    #expect(Int64(size ?? -1) == profile.metadata.weightFileSize)
    #expect(
        MLXModelMetadataReader.cachedReport(
            expected: profile.metadata,
            cacheDirectory: directory
        ).localState.isInstalled
    )
}
