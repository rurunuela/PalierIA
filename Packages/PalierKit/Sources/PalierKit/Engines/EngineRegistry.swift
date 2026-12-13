import Observation

public struct EngineRegistrySnapshot: Sendable {
    public let executors: [any PromptExecuting]
    public let unavailableEngines: [EngineDescriptor]

    public init(
        executors: [any PromptExecuting],
        unavailableEngines: [EngineDescriptor] = []
    ) {
        self.executors = executors
        self.unavailableEngines = unavailableEngines
    }
}

@MainActor
@Observable
public final class EngineRegistry {
    public private(set) var executors: [any PromptExecuting] = []
    public private(set) var unavailableEngines: [EngineDescriptor] = []
    @ObservationIgnored private let snapshotProvider: @MainActor () -> EngineRegistrySnapshot

    public var descriptors: [EngineDescriptor] {
        executors.map(\.descriptor) + unavailableEngines
    }

    public init(snapshotProvider: @escaping @MainActor () -> EngineRegistrySnapshot) {
        self.snapshotProvider = snapshotProvider
        refresh()
    }

    public convenience init(
        executors: [any PromptExecuting],
        unavailableEngines: [EngineDescriptor] = []
    ) {
        self.init {
            EngineRegistrySnapshot(
                executors: executors,
                unavailableEngines: unavailableEngines
            )
        }
    }

    public func refresh() {
        let snapshot = snapshotProvider()
        executors = snapshot.executors
        unavailableEngines = snapshot.unavailableEngines
    }

    public func executor(id: String) -> (any PromptExecuting)? {
        executors.first { $0.descriptor.id == id }
    }

    public func descriptors(supporting capability: EngineCapability) -> [EngineDescriptor] {
        descriptors.filter { $0.capabilities.supports(capability) }
    }
}
