import Foundation
import Testing
@testable import PalierKit

@Test func appleOnDeviceDescriptorKeepsDataLocal() {
    let status = AppleModelStatus(
        isAvailable: true,
        message: "Disponible",
        contextSize: 4_096,
        languages: ["français"],
        supportsFrench: true
    )

    let engine = status.engineDescriptor

    #expect(engine.id == "apple.foundation-model.on-device")
    #expect(engine.kind == .appleOnDevice)
    #expect(engine.state == .ready)
    #expect(engine.dataDestination == .device)
    #expect(engine.contextWindow == TokenMeasurement(count: 4_096, accuracy: .exact))
    #expect(engine.capabilities.structuredOutput)
    #expect(engine.pricing == nil)
}

@Test(arguments: [
    (PrivateCloudComputeState.requiresMacOS27, EngineOperationalState.unavailable(.operatingSystemTooOld(minimumVersion: "27"))),
    (.available, .ready),
    (.deviceNotEligible, .unavailable(.deviceNotEligible)),
    (.systemNotReady, .unavailable(.systemNotReady)),
    (.unavailable, .unavailable(.unknown))
])
func privateCloudDescriptorMapsAvailability(
    state: PrivateCloudComputeState,
    expected: EngineOperationalState
) {
    let engine = PrivateCloudComputeStatus(state: state).engineDescriptor

    #expect(engine.state == expected)
    #expect(engine.kind == .applePrivateCloud)
    #expect(engine.dataDestination == .applePrivateCloud)
    #expect(engine.contextWindow == TokenMeasurement(count: 32_768, accuracy: .exact))
    #expect(engine.capabilities.reasoning)
}

@Test func mlxDescriptorKeepsPinnedModelIdentity() {
    let model = MLXModelCatalog.defaultModel
    let engine = model.engineDescriptor

    #expect(engine.reference == EngineReference(id: model.id, revision: model.metadata.revision))
    #expect(engine.kind == .mlxLocal)
    #expect(engine.state == .available)
    #expect(engine.dataDestination == .device)
    #expect(engine.contextWindow.count == model.metadata.contextLength)
    #expect(!engine.capabilities.images)
    #expect(engine.capabilities.supports(.streaming))
    #expect(engine.capabilities.supports(.tokenization))
    #expect(engine.capabilities.supports(.logits))
    #expect(engine.capabilities.supports(.topP))
}

@Test func optionalPricingIsExplicitlyDated() {
    let date = Date(timeIntervalSince1970: 1_800_000_000)
    let pricing = EnginePricing(
        currencyCode: "USD",
        inputPerMillionTokens: 1.25,
        outputPerMillionTokens: 5,
        effectiveDate: date
    )

    #expect(pricing.currencyCode == "USD")
    #expect(pricing.inputPerMillionTokens == 1.25)
    #expect(pricing.outputPerMillionTokens == 5)
    #expect(pricing.effectiveDate == date)
}

@MainActor
@Test func engineRegistryRefreshesAndFiltersExplicitCapabilities() {
    var executors: [any PromptExecuting] = [
        RegistryTestExecutor(id: "first", capabilities: [.streaming])
    ]
    let registry = EngineRegistry(snapshotProvider: {
        EngineRegistrySnapshot(executors: executors)
    })

    #expect(registry.descriptors(supporting: .streaming).map(\.id) == ["first"])
    #expect(registry.descriptors(supporting: .logits).isEmpty)

    executors = [RegistryTestExecutor(id: "second", capabilities: [.vision])]
    registry.refresh()

    #expect(registry.descriptors.map(\.id) == ["second"])
    #expect(registry.executor(id: "second") != nil)
}

private struct RegistryTestExecutor: PromptExecuting {
    let descriptor: EngineDescriptor

    init(id: String, capabilities: Set<EngineCapability>) {
        descriptor = EngineDescriptor(
            reference: EngineReference(id: id),
            name: id,
            kind: .mlxLocal,
            state: .ready,
            contextWindow: TokenMeasurement(count: 1_024, accuracy: .exact),
            dataDestination: .device,
            capabilities: EngineCapabilities(
                reasoning: false,
                images: false,
                structuredOutput: false,
                supported: capabilities
            ),
            recommendedFormats: [.plainText]
        )
    }

    func execute(prompt: PromptVersion, settings: GenerationSettings) async throws -> PromptExecution {
        throw CancellationError()
    }
}
