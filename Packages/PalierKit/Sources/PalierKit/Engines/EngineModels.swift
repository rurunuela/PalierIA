import Foundation

public struct EngineReference: Sendable, Equatable, Hashable, Identifiable {
    public let id: String
    public let revision: String?

    public init(id: String, revision: String? = nil) {
        self.id = id
        self.revision = revision
    }
}

public enum EngineKind: Sendable, Equatable {
    case appleOnDevice
    case applePrivateCloud
    case mlxLocal
    case thirdPartyCloud(provider: String)
}

public enum EngineDataDestination: Sendable, Equatable {
    case device
    case applePrivateCloud
    case thirdPartyCloud(provider: String)
}

public enum EngineUnavailabilityReason: Sendable, Equatable {
    case operatingSystemTooOld(minimumVersion: String)
    case deviceNotEligible
    case systemNotReady
    case modelNotInstalled
    case systemUnavailable
    case unknown
}

public enum EngineOperationalState: Sendable, Equatable {
    case available
    case ready
    case unavailable(EngineUnavailabilityReason)
}

public enum EngineCapability: String, Sendable, CaseIterable, Hashable {
    case streaming
    case tokenization
    case logits
    case temperature
    case topP
    case seed
    case outputTokenLimit
    case systemPrompt
    case chatTemplate
    case vision
    case reasoning
    case structuredOutput
    case tools
    case exactTokenMetrics
    case performanceMetrics
}

public struct EngineCapabilities: Sendable, Equatable {
    public let reasoning: Bool
    public let images: Bool
    public let structuredOutput: Bool
    public let supported: Set<EngineCapability>

    public init(
        reasoning: Bool,
        images: Bool,
        structuredOutput: Bool
    ) {
        self.init(
            reasoning: reasoning,
            images: images,
            structuredOutput: structuredOutput,
            supported: []
        )
    }

    public init(
        reasoning: Bool,
        images: Bool,
        structuredOutput: Bool,
        supported: Set<EngineCapability>
    ) {
        self.reasoning = reasoning
        self.images = images
        self.structuredOutput = structuredOutput
        var resolved = supported
        if reasoning { resolved.insert(.reasoning) }
        if images { resolved.insert(.vision) }
        if structuredOutput { resolved.insert(.structuredOutput) }
        self.supported = resolved
    }

    public func supports(_ capability: EngineCapability) -> Bool {
        supported.contains(capability)
    }
}

public enum EngineOutputFormat: Sendable, Equatable {
    case plainText
    case markdown
    case json
    case structured
}

public struct EnginePricing: Sendable, Equatable {
    public let currencyCode: String
    public let inputPerMillionTokens: Decimal
    public let outputPerMillionTokens: Decimal
    public let effectiveDate: Date

    public init(
        currencyCode: String,
        inputPerMillionTokens: Decimal,
        outputPerMillionTokens: Decimal,
        effectiveDate: Date
    ) {
        self.currencyCode = currencyCode
        self.inputPerMillionTokens = inputPerMillionTokens
        self.outputPerMillionTokens = outputPerMillionTokens
        self.effectiveDate = effectiveDate
    }
}

public struct EngineDescriptor: Sendable, Equatable, Identifiable {
    public let reference: EngineReference
    public let name: String
    public let kind: EngineKind
    public let state: EngineOperationalState
    public let contextWindow: TokenMeasurement
    public let dataDestination: EngineDataDestination
    public let capabilities: EngineCapabilities
    public let recommendedFormats: [EngineOutputFormat]
    public let pricing: EnginePricing?

    public var id: String { reference.id }

    public init(
        reference: EngineReference,
        name: String,
        kind: EngineKind,
        state: EngineOperationalState,
        contextWindow: TokenMeasurement,
        dataDestination: EngineDataDestination,
        capabilities: EngineCapabilities,
        recommendedFormats: [EngineOutputFormat],
        pricing: EnginePricing? = nil
    ) {
        self.reference = reference
        self.name = name
        self.kind = kind
        self.state = state
        self.contextWindow = contextWindow
        self.dataDestination = dataDestination
        self.capabilities = capabilities
        self.recommendedFormats = recommendedFormats
        self.pricing = pricing
    }
}

public extension AppleModelStatus {
    var engineDescriptor: EngineDescriptor {
        EngineDescriptor(
            reference: EngineReference(id: "apple.foundation-model.on-device"),
            name: "Modèle Apple local",
            kind: .appleOnDevice,
            state: isAvailable ? .ready : .unavailable(.systemUnavailable),
            contextWindow: TokenMeasurement(count: contextSize, accuracy: .exact),
            dataDestination: .device,
            capabilities: EngineCapabilities(
                reasoning: false,
                images: false,
                structuredOutput: true,
                supported: [.streaming, .tokenization, .temperature, .outputTokenLimit, .structuredOutput, .exactTokenMetrics, .performanceMetrics]
            ),
            recommendedFormats: [.plainText, .structured]
        )
    }
}

public extension PrivateCloudComputeStatus {
    var engineDescriptor: EngineDescriptor {
        EngineDescriptor(
            reference: EngineReference(id: "apple.foundation-model.private-cloud-compute"),
            name: "Private Cloud Compute",
            kind: .applePrivateCloud,
            state: operationalState,
            contextWindow: TokenMeasurement(count: 32_768, accuracy: .exact),
            dataDestination: .applePrivateCloud,
            capabilities: EngineCapabilities(
                reasoning: true,
                images: false,
                structuredOutput: true,
                supported: [.streaming, .reasoning, .outputTokenLimit, .structuredOutput, .exactTokenMetrics, .performanceMetrics]
            ),
            recommendedFormats: [.plainText, .structured]
        )
    }

    private var operationalState: EngineOperationalState {
        switch state {
        case .requiresMacOS27:
            .unavailable(.operatingSystemTooOld(minimumVersion: "27"))
        case .available:
            .ready
        case .deviceNotEligible:
            .unavailable(.deviceNotEligible)
        case .systemNotReady:
            .unavailable(.systemNotReady)
        case .unavailable:
            .unavailable(.unknown)
        }
    }
}

public extension MLXModelProfile {
    var engineDescriptor: EngineDescriptor {
        EngineDescriptor(
            reference: EngineReference(id: id, revision: metadata.revision),
            name: name,
            kind: .mlxLocal,
            state: .available,
            contextWindow: TokenMeasurement(count: metadata.contextLength, accuracy: .exact),
            dataDestination: .device,
            capabilities: EngineCapabilities(
                reasoning: name.localizedCaseInsensitiveContains("reasoning"),
                images: modality == .visionLanguage,
                structuredOutput: false,
                supported: mlxCapabilities
            ),
            recommendedFormats: [.plainText]
        )
    }

    private var mlxCapabilities: Set<EngineCapability> {
        var capabilities: Set<EngineCapability> = [
            .streaming, .tokenization, .logits, .temperature, .topP, .seed, .outputTokenLimit,
            .exactTokenMetrics, .performanceMetrics
        ]
        if supportsChatTemplate { capabilities.insert(.chatTemplate) }
        if modality == .visionLanguage { capabilities.insert(.vision) }
        if name.localizedCaseInsensitiveContains("reasoning") { capabilities.insert(.reasoning) }
        return capabilities
    }
}
