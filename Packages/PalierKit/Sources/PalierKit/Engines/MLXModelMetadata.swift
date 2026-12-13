import Foundation
import HuggingFace
import CryptoKit

public struct MLXModelProfile: Sendable, Equatable, Identifiable {
    public enum Modality: Sendable, Equatable {
        case text
        case visionLanguage
    }

    public let name: String
    public let metadata: MLXModelMetadata
    public let recommendedUse: String
    public let limitations: String
    public let supportsChatTemplate: Bool
    public let modality: Modality

    public var id: String { metadata.modelID }

    public init(
        name: String,
        metadata: MLXModelMetadata,
        recommendedUse: String,
        limitations: String,
        supportsChatTemplate: Bool,
        modality: Modality = .text
    ) {
        self.name = name
        self.metadata = metadata
        self.recommendedUse = recommendedUse
        self.limitations = limitations
        self.supportsChatTemplate = supportsChatTemplate
        self.modality = modality
    }
}

public enum MLXModelCatalog {
    public static let models: [MLXModelProfile] = [
        MLXModelProfile(
            name: "SmolLM 135M Instruct",
            metadata: DiagnosticConfiguration.mlxMetadata,
            recommendedUse: "Diagnostic rapide et machines disposant de peu de mémoire.",
            limitations: "Réponses très courtes, connaissances et français limités.",
            supportsChatTemplate: true
        ),
        MLXModelProfile(
            name: "SmolLM 360M Instruct",
            metadata: MLXModelMetadata(
                modelID: "mlx-community/SmolLM-360M-Instruct-4bit",
                revision: "1fb1b2e594df1a66f1a08d820d3fb730d405a479",
                architecture: "LlamaForCausalLM",
                contextLength: 2_048,
                parameterCount: 360_000_000,
                quantizationBits: 4,
                quantizationGroupSize: 64,
                vocabularySize: 49_152,
                approximateDownloadBytes: 207_000_000,
                weightFileSize: 203_695_265,
                weightSHA256: "705ad1349c08a0652982e89cd3f9ce5c5613cafa786ecbcb826067e473de6668",
                primaryLanguage: "Anglais",
                license: "Apache 2.0"
            ),
            recommendedUse: "Démonstrations locales un peu plus expressives.",
            limitations: "Plus lent et plus gourmand en mémoire que le modèle 135M.",
            supportsChatTemplate: true
        ),
        MLXModelProfile(
            name: "Ministral 3 3B Instruct",
            metadata: MLXModelMetadata(
                modelID: "mlx-community/Ministral-3-3B-Instruct-2512-4bit",
                revision: "a962dcb09eee4169c890e544c9eb938f1113fdee",
                architecture: "Mistral3ForConditionalGeneration",
                contextLength: 262_144,
                parameterCount: 3_400_000_000,
                quantizationBits: 4,
                quantizationGroupSize: 64,
                vocabularySize: 131_072,
                approximateDownloadBytes: 2_780_000_000,
                weightFileSize: 2_745_210_934,
                weightSHA256: "69a68c0a961a64bb1145a697a83cf6cec45220d425c77a6c0a3568924078c3b4",
                primaryLanguage: "Multilingue",
                license: "Apache 2.0"
            ),
            recommendedUse: "Texte et analyse d’images, entièrement en local sur Apple Silicon.",
            limitations: "Téléchargement initial d’environ 2,78 Go et besoin mémoire nettement supérieur à SmolLM.",
            supportsChatTemplate: true,
            modality: .visionLanguage
        ),
        MLXModelProfile(
            name: "Ministral 3 3B Instruct — 8 bits",
            metadata: MLXModelMetadata(
                modelID: "mlx-community/Ministral-3-3B-Instruct-2512-8bit",
                revision: "79ebb6ee5067d20a89765e54f43449cadccb66ff",
                architecture: "Mistral3ForConditionalGeneration",
                contextLength: 262_144,
                parameterCount: 3_400_000_000,
                quantizationBits: 8,
                quantizationGroupSize: 64,
                vocabularySize: 131_072,
                approximateDownloadBytes: 4_501_852_866,
                weightFileSize: 4_468_021_687,
                weightSHA256: "1f7ae9cc5695fbb88b1b18413e34b34792649e2dac248278387646ef691c4376",
                primaryLanguage: "Multilingue",
                license: "Apache 2.0"
            ),
            recommendedUse: "Comparer la fidélité et le coût matériel d’une quantification 8 bits.",
            limitations: "Environ 4,5 Go à télécharger et une pression mémoire supérieure à la version 4 bits.",
            supportsChatTemplate: true,
            modality: .visionLanguage
        ),
        MLXModelProfile(
            name: "Ministral 3 3B Base",
            metadata: MLXModelMetadata(
                modelID: "mlx-community/Ministral-3-3B-Base-2512-4bit",
                revision: "853f50105f14039a2acba1d9d380efdecc674dd4",
                architecture: "Mistral3ForConditionalGeneration",
                contextLength: 262_144,
                parameterCount: 3_400_000_000,
                quantizationBits: 4,
                quantizationGroupSize: 64,
                vocabularySize: 131_072,
                approximateDownloadBytes: 2_800_000_000,
                weightFileSize: 2_769_327_572,
                weightSHA256: "63a086a26e81304295a2fd5fb2f97afd4b1498208648c50c5c08d4fb98019d4c",
                primaryLanguage: "Multilingue",
                license: "Apache 2.0"
            ),
            recommendedUse: "Expérimentation, complétion brute et base de fine-tuning, avec texte et vision en local.",
            limitations: "Modèle pré-entraîné non instruction-tuné : ne pas attendre un comportement fiable d’assistant ou de chat.",
            supportsChatTemplate: true,
            modality: .visionLanguage
        ),
        MLXModelProfile(
            name: "Ministral 3 3B Reasoning",
            metadata: MLXModelMetadata(
                modelID: "mlx-community/Ministral-3-3B-Reasoning-2512-4bit",
                revision: "2cd2087aad40c28747f8ede17851de6035f12b16",
                architecture: "Mistral3ForConditionalGeneration",
                contextLength: 262_144,
                parameterCount: 3_400_000_000,
                quantizationBits: 4,
                quantizationGroupSize: 64,
                vocabularySize: 131_072,
                approximateDownloadBytes: 2_750_000_000,
                weightFileSize: 2_745_210_934,
                weightSHA256: "cec815b6db8d87d2a059d0ba91309adb58e8bfba7bfdcb814e5fb13a728a5b8a",
                primaryLanguage: "Multilingue",
                license: "Apache 2.0"
            ),
            recommendedUse: "Raisonnement local sur des problèmes complexes et analyse d’images.",
            limitations: "Les réponses de raisonnement peuvent être plus longues et plus lentes ; prévoir davantage de tokens de sortie.",
            supportsChatTemplate: false,
            modality: .visionLanguage
        )
    ]

    public static let defaultModel = models[0]

    public static func model(id: String?) -> MLXModelProfile {
        models.first { $0.id == id } ?? defaultModel
    }

    public static func installedModels(
        cacheDirectory: URL = DiagnosticConfiguration.mlxCacheDirectory
    ) -> [MLXModelProfile] {
        models.filter {
            MLXModelMetadataReader.cachedReport(
                expected: $0.metadata,
                cacheDirectory: cacheDirectory
            ).localState.isInstalled
        }
    }
}

public enum MLXModelCache {
    public struct StorageReport: Sendable, Equatable {
        public let announcedBytes: Int64
        public let occupiedBytes: Int64?
        public let estimatedMemoryBytes: Int64

        public init(announcedBytes: Int64, occupiedBytes: Int64?, estimatedMemoryBytes: Int64) {
            self.announcedBytes = announcedBytes
            self.occupiedBytes = occupiedBytes
            self.estimatedMemoryBytes = estimatedMemoryBytes
        }

        public func isEstimatedToFit(physicalMemoryBytes: UInt64) -> Bool {
            UInt64(max(0, estimatedMemoryBytes)) <= physicalMemoryBytes * 7 / 10
        }
    }

    public static func storageReport(
        model: MLXModelProfile,
        cacheDirectory: URL = DiagnosticConfiguration.mlxCacheDirectory
    ) -> StorageReport {
        let occupiedBytes = repositoryDirectory(model: model, cacheDirectory: cacheDirectory)
            .flatMap(directoryAllocatedSize)
        // Les poids quantifiés dominent l’occupation ; 25 % couvrent les buffers et le runtime.
        let estimatedMemoryBytes = Int64(Double(model.metadata.approximateDownloadBytes) * 1.25)
        return StorageReport(
            announcedBytes: model.metadata.approximateDownloadBytes,
            occupiedBytes: occupiedBytes,
            estimatedMemoryBytes: estimatedMemoryBytes
        )
    }

    public static func hasChatTemplate(
        model: MLXModelProfile,
        cacheDirectory: URL = DiagnosticConfiguration.mlxCacheDirectory
    ) -> Bool {
        guard let repository = Repo.ID(rawValue: model.id) else { return false }
        let cache = HubCache(cacheDirectory: cacheDirectory)
        let snapshot = cache.repoDirectory(repo: repository, kind: .model)
            .appending(path: "snapshots", directoryHint: .isDirectory)
            .appending(path: model.metadata.revision, directoryHint: .isDirectory)
        return MLXChatTemplateDetector.hasTemplate(in: snapshot)
    }

    @discardableResult
    public static func purge(
        model: MLXModelProfile,
        cacheDirectory: URL = DiagnosticConfiguration.mlxCacheDirectory
    ) throws -> Int64 {
        guard let repository = Repo.ID(rawValue: model.id) else {
            throw CocoaError(.fileNoSuchFile)
        }
        let cache = HubCache(cacheDirectory: cacheDirectory)
        let fileManager = FileManager.default
        let occupiedBefore = storageReport(model: model, cacheDirectory: cacheDirectory).occupiedBytes ?? 0
        let targets = [
            cache.repoDirectory(repo: repository, kind: .model),
            cache.metadataDirectory(repo: repository, kind: .model),
            cache.cacheDirectory
                .appending(path: ".locks", directoryHint: .isDirectory)
                .appending(path: "models--\(repository.description.replacingOccurrences(of: "/", with: "--"))", directoryHint: .isDirectory),
            cache.cacheDirectory
                .appending(path: ".palieria-integrity", directoryHint: .isDirectory)
                .appending(path: repository.description.replacingOccurrences(of: "/", with: "--"), directoryHint: .isDirectory)
        ]
        for target in targets where fileManager.fileExists(atPath: target.path) {
            try fileManager.removeItem(at: target)
        }
        return occupiedBefore
    }

    private static func repositoryDirectory(model: MLXModelProfile, cacheDirectory: URL) -> URL? {
        guard let repository = Repo.ID(rawValue: model.id) else { return nil }
        return HubCache(cacheDirectory: cacheDirectory).repoDirectory(repo: repository, kind: .model)
    }

    private static func directoryAllocatedSize(_ directory: URL) -> Int64? {
        guard FileManager.default.fileExists(atPath: directory.path) else { return nil }
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .totalFileAllocatedSizeKey, .fileAllocatedSizeKey, .fileSizeKey]
        guard let enumerator = FileManager.default.enumerator(
            at: directory,
            includingPropertiesForKeys: Array(keys),
            options: [.skipsPackageDescendants]
        ) else { return nil }
        var total: Int64 = 0
        for case let fileURL as URL in enumerator {
            guard let values = try? fileURL.resourceValues(forKeys: keys), values.isRegularFile == true else { continue }
            total += Int64(values.totalFileAllocatedSize ?? values.fileAllocatedSize ?? values.fileSize ?? 0)
        }
        return total
    }
}

public enum MLXChatTemplateDetector {
    public static func hasTemplate(in modelDirectory: URL) -> Bool {
        let fileManager = FileManager.default
        let standaloneTemplate = modelDirectory.appending(path: "chat_template.jinja")
        if fileManager.fileExists(atPath: standaloneTemplate.path),
           (try? String(contentsOf: standaloneTemplate, encoding: .utf8))?.isEmpty == false {
            return true
        }
        let configurationURL = modelDirectory.appending(path: "tokenizer_config.json")
        guard let data = try? Data(contentsOf: configurationURL),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let template = object["chat_template"] as? String else {
            return false
        }
        return !template.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}

public struct MLXModelMetadata: Sendable, Equatable {
    public let modelID: String
    public let revision: String
    public let architecture: String
    public let contextLength: Int
    public let parameterCount: Int
    public let quantizationBits: Int
    public let quantizationGroupSize: Int
    public let vocabularySize: Int
    public let approximateDownloadBytes: Int64
    public let weightFileSize: Int64?
    public let weightSHA256: String?
    public let primaryLanguage: String
    public let license: String

    public init(
        modelID: String,
        revision: String,
        architecture: String,
        contextLength: Int,
        parameterCount: Int,
        quantizationBits: Int,
        quantizationGroupSize: Int,
        vocabularySize: Int,
        approximateDownloadBytes: Int64,
        weightFileSize: Int64? = nil,
        weightSHA256: String? = nil,
        primaryLanguage: String,
        license: String
    ) {
        self.modelID = modelID
        self.revision = revision
        self.architecture = architecture
        self.contextLength = contextLength
        self.parameterCount = parameterCount
        self.quantizationBits = quantizationBits
        self.quantizationGroupSize = quantizationGroupSize
        self.vocabularySize = vocabularySize
        self.approximateDownloadBytes = approximateDownloadBytes
        self.weightFileSize = weightFileSize
        self.weightSHA256 = weightSHA256
        self.primaryLanguage = primaryLanguage
        self.license = license
    }
}

public struct MLXLocalModelMetadata: Sendable, Equatable, Decodable {
    public let architecture: String
    public let contextLength: Int
    public let quantizationBits: Int
    public let quantizationGroupSize: Int
    public let vocabularySize: Int

    private enum CodingKeys: String, CodingKey {
        case architectures
        case contextLength = "max_position_embeddings"
        case quantization = "quantization_config"
        case legacyQuantization = "quantization"
        case vocabularySize = "vocab_size"
        case textConfiguration = "text_config"
    }

    private enum QuantizationKeys: String, CodingKey {
        case bits
        case groupSize = "group_size"
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let architectures = try container.decode([String].self, forKey: .architectures)
        guard let architecture = architectures.first else {
            throw DecodingError.valueNotFound(
                String.self,
                .init(codingPath: [CodingKeys.architectures], debugDescription: "Architecture absente")
            )
        }
        let values = container.contains(.textConfiguration)
            ? try container.nestedContainer(keyedBy: CodingKeys.self, forKey: .textConfiguration)
            : container
        let quantization: KeyedDecodingContainer<QuantizationKeys>
        if values.contains(.quantization) {
            quantization = try values.nestedContainer(
                keyedBy: QuantizationKeys.self,
                forKey: .quantization
            )
        } else if values.contains(.legacyQuantization) {
            quantization = try values.nestedContainer(
                keyedBy: QuantizationKeys.self,
                forKey: .legacyQuantization
            )
        } else {
            let quantizationKey: CodingKeys = container.contains(.quantization)
                ? .quantization : .legacyQuantization
            quantization = try container.nestedContainer(
                keyedBy: QuantizationKeys.self,
                forKey: quantizationKey
            )
        }
        self.architecture = architecture
        self.contextLength = try values.decode(Int.self, forKey: .contextLength)
        self.quantizationBits = try quantization.decode(Int.self, forKey: .bits)
        self.quantizationGroupSize = try quantization.decode(Int.self, forKey: .groupSize)
        self.vocabularySize = try values.decode(Int.self, forKey: .vocabularySize)
    }
}

public enum MLXLocalMetadataState: Sendable, Equatable {
    case notCached
    case matches(MLXLocalModelMetadata)
    case differs(MLXLocalModelMetadata, differences: [String])
    case unreadable(String)
}

public struct MLXMetadataReport: Sendable, Equatable {
    public let expected: MLXModelMetadata
    public let localState: MLXLocalMetadataState

    public init(expected: MLXModelMetadata, localState: MLXLocalMetadataState) {
        self.expected = expected
        self.localState = localState
    }
}

public enum MLXModelMetadataReader {
    public static func cachedReport(
        expected: MLXModelMetadata = DiagnosticConfiguration.mlxMetadata,
        cacheDirectory: URL = DiagnosticConfiguration.mlxCacheDirectory
    ) -> MLXMetadataReport {
        guard let repository = Repo.ID(rawValue: expected.modelID) else {
            return MLXMetadataReport(expected: expected, localState: .unreadable("Identifiant de modèle invalide."))
        }
        let cache = HubCache(cacheDirectory: cacheDirectory)
        guard let configURL = cache.cachedFilePath(
            repo: repository,
            kind: .model,
            revision: expected.revision,
            filename: "config.json"
        ) else {
            return MLXMetadataReport(expected: expected, localState: .notCached)
        }

        guard hasVerifiedWeights(expected: expected, cache: cache, repository: repository) else {
            return MLXMetadataReport(
                expected: expected,
                localState: .unreadable(
                    "Le téléchargement des poids est incomplet ou leur intégrité n’a pas encore été vérifiée."
                )
            )
        }

        do {
            let data = try Data(contentsOf: configURL, options: .mappedIfSafe)
            let local = try JSONDecoder().decode(MLXLocalModelMetadata.self, from: data)
            let differences = differences(between: expected, and: local)
            return MLXMetadataReport(
                expected: expected,
                localState: differences.isEmpty ? .matches(local) : .differs(local, differences: differences)
            )
        } catch {
            return MLXMetadataReport(
                expected: expected,
                localState: .unreadable("config.json est présent mais illisible ou incomplet.")
            )
        }
    }

    public static func verifyDownloadedWeights(
        expected: MLXModelMetadata,
        snapshotDirectory: URL,
        cacheDirectory: URL = DiagnosticConfiguration.mlxCacheDirectory
    ) throws {
        guard let expectedSize = expected.weightFileSize,
              let expectedSHA256 = expected.weightSHA256 else {
            return
        }
        let weightsURL = snapshotDirectory.appending(path: "model.safetensors")
            .resolvingSymlinksInPath()
        let values = try weightsURL.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey])
        guard values.isRegularFile == true, Int64(values.fileSize ?? -1) == expectedSize else {
            throw MLXModelIntegrityError.invalidSize(
                expected: expectedSize,
                actual: Int64(values.fileSize ?? -1)
            )
        }
        let actualSHA256 = try sha256(of: weightsURL)
        guard actualSHA256.caseInsensitiveCompare(expectedSHA256) == .orderedSame else {
            throw MLXModelIntegrityError.invalidChecksum
        }
        try writeIntegrityMarker(expected: expected, cacheDirectory: cacheDirectory)
    }

    private static func hasVerifiedWeights(
        expected: MLXModelMetadata,
        cache: HubCache,
        repository: Repo.ID
    ) -> Bool {
        guard let expectedSize = expected.weightFileSize,
              let expectedSHA256 = expected.weightSHA256 else {
            return true
        }
        guard let cachedWeightsURL = cache.cachedFilePath(
            repo: repository,
            kind: .model,
            revision: expected.revision,
            filename: "model.safetensors"
        ) else {
            return false
        }
        let weightsURL = cachedWeightsURL.resolvingSymlinksInPath()
        guard
        let values = try? weightsURL.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey]),
        values.isRegularFile == true,
        Int64(values.fileSize ?? -1) == expectedSize,
        let marker = try? Data(contentsOf: integrityMarkerURL(expected: expected, cacheDirectory: cache.cacheDirectory)),
        String(decoding: marker, as: UTF8.self) == expectedSHA256.lowercased() else {
            return false
        }
        return true
    }

    private static func writeIntegrityMarker(
        expected: MLXModelMetadata,
        cacheDirectory: URL
    ) throws {
        let markerURL = integrityMarkerURL(expected: expected, cacheDirectory: cacheDirectory)
        try FileManager.default.createDirectory(
            at: markerURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        guard let checksum = expected.weightSHA256 else { return }
        try Data(checksum.lowercased().utf8).write(to: markerURL, options: .atomic)
    }

    private static func integrityMarkerURL(
        expected: MLXModelMetadata,
        cacheDirectory: URL
    ) -> URL {
        cacheDirectory
            .appending(path: ".palieria-integrity", directoryHint: .isDirectory)
            .appending(path: expected.modelID.replacingOccurrences(of: "/", with: "--"), directoryHint: .isDirectory)
            .appending(path: "\(expected.revision).sha256")
    }

    private static func sha256(of url: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var hasher = SHA256()
        while let data = try handle.read(upToCount: 4 * 1_024 * 1_024), !data.isEmpty {
            hasher.update(data: data)
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    public static func differences(
        between expected: MLXModelMetadata,
        and local: MLXLocalModelMetadata
    ) -> [String] {
        var values: [String] = []
        if local.architecture != expected.architecture { values.append("architecture") }
        if local.contextLength != expected.contextLength { values.append("fenêtre de contexte") }
        if local.quantizationBits != expected.quantizationBits { values.append("quantification") }
        if local.quantizationGroupSize != expected.quantizationGroupSize { values.append("groupe de quantification") }
        if local.vocabularySize != expected.vocabularySize { values.append("vocabulaire") }
        return values
    }
}

public extension MLXLocalMetadataState {
    var isInstalled: Bool {
        switch self {
        case .notCached: false
        case .matches, .differs: true
        case .unreadable: false
        }
    }
}

public enum MLXModelIntegrityError: LocalizedError, Sendable {
    case invalidSize(expected: Int64, actual: Int64)
    case invalidChecksum

    public var errorDescription: String? {
        switch self {
        case .invalidSize(let expected, let actual):
            "Poids MLX incomplets (\(actual) octets reçus sur \(expected))."
        case .invalidChecksum:
            "L’empreinte SHA-256 des poids MLX ne correspond pas au modèle attendu."
        }
    }
}
