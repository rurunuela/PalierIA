// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "PalierKit",
    platforms: [.macOS("26.4")],
    products: [.library(name: "PalierKit", targets: ["PalierKit"])],
    dependencies: [
        .package(
            url: "https://github.com/ml-explore/mlx-swift-lm",
            exact: "3.32.3",
            traits: []
        ),
        .package(
            url: "https://github.com/huggingface/swift-huggingface",
            exact: "0.9.0",
            traits: ["Xet"]
        ),
        .package(url: "https://github.com/huggingface/swift-transformers", exact: "1.3.0")
    ],
    targets: [
        .target(
            name: "PalierKit",
            dependencies: [
                .product(name: "MLXLLM", package: "mlx-swift-lm"),
                .product(name: "MLXVLM", package: "mlx-swift-lm"),
                .product(name: "MLXLMCommon", package: "mlx-swift-lm"),
                .product(name: "HuggingFace", package: "swift-huggingface"),
                .product(name: "Tokenizers", package: "swift-transformers")
            ],
            resources: [.process("Resources")],
            linkerSettings: [
                .linkedFramework("FoundationModels"),
                .linkedFramework("PDFKit")
            ]
        ),
        .testTarget(name: "PalierKitTests", dependencies: ["PalierKit"])
    ],
    swiftLanguageModes: [.v6]
)
