import Foundation

public enum DiagnosticConfiguration {
    public static let mlxVersion = "3.32.3"
    public static let modelID = "mlx-community/SmolLM-135M-Instruct-4bit"
    public static let modelRevision = "642e06afe3fab57fd6cc518637c471af0a569e1e"
    public static let approximateDownloadBytes: Int64 = 79_000_000
    public static let mlxCacheDirectory = URL.cachesDirectory
        .appending(path: "PalierIA/HuggingFace", directoryHint: .isDirectory)
    public static let mlxMetadata = MLXModelMetadata(
        modelID: modelID,
        revision: modelRevision,
        architecture: "LlamaForCausalLM",
        contextLength: 2_048,
        parameterCount: 135_000_000,
        quantizationBits: 4,
        quantizationGroupSize: 64,
        vocabularySize: 49_152,
        approximateDownloadBytes: approximateDownloadBytes,
        weightFileSize: 75_789_919,
        weightSHA256: "e91560ee24b13eee6ddeb14879d728a90780053d69057b15ff199ccadfcfe33b",
        primaryLanguage: "Anglais",
        license: "Apache 2.0"
    )
    public static let applePrompt = "Dis bonjour à un groupe qui découvre l’intelligence artificielle, en une courte phrase en français."
    public static let mlxPrompt = "Say hello to a group learning about artificial intelligence in one short sentence."
}
