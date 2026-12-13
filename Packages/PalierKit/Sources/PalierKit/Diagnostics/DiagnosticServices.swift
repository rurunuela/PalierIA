import Foundation

public protocol MachineDiagnosticProviding: Sendable {
    func current() -> MachineDiagnostic
}

public struct LiveMachineDiagnosticProvider: MachineDiagnosticProviding {
    public init() {}

    public func current() -> MachineDiagnostic {
        MachineDiagnostic.current()
    }
}

public protocol AppleDiagnosticProviding: Sendable {
    func status() -> AppleModelStatus
    func run() async throws -> DiagnosticResult
}

public struct LiveAppleDiagnosticProvider: AppleDiagnosticProviding {
    public init() {}

    public func status() -> AppleModelStatus {
        AppleDiagnostic.status()
    }

    public func run() async throws -> DiagnosticResult {
        try await AppleDiagnostic.run()
    }
}

public protocol PrivateCloudComputeDiagnosticProviding: Sendable {
    func status() -> PrivateCloudComputeStatus
}

public struct LivePrivateCloudComputeDiagnosticProvider: PrivateCloudComputeDiagnosticProviding {
    public init() {}

    public func status() -> PrivateCloudComputeStatus {
        PrivateCloudComputeDiagnostic.status()
    }
}

public protocol MLXDiagnosticProviding: Sendable {
    func run(
        model: MLXModelProfile,
        progress: @escaping @Sendable (Double) -> Void,
        ready: @escaping @MainActor @Sendable () -> Void
    ) async throws -> DiagnosticResult
    func unload() async
}

extension MLXDiagnostic: MLXDiagnosticProviding {}

public protocol MLXMetadataProviding: Sendable {
    func report(for model: MLXModelProfile) -> MLXMetadataReport
}

public struct LiveMLXMetadataProvider: MLXMetadataProviding {
    public init() {}

    public func report(for model: MLXModelProfile) -> MLXMetadataReport {
        MLXModelMetadataReader.cachedReport(expected: model.metadata)
    }
}

public protocol MLXModelSelectionPersisting: Sendable {
    func selectedModelID() -> String?
    func saveSelectedModelID(_ id: String)
}

public final class UserDefaultsMLXModelSelection: MLXModelSelectionPersisting, @unchecked Sendable {
    private let defaults: UserDefaults
    private let key: String

    public init(defaults: UserDefaults = .standard, key: String = "selectedMLXModelID") {
        self.defaults = defaults
        self.key = key
    }

    public func selectedModelID() -> String? {
        defaults.string(forKey: key)
    }

    public func saveSelectedModelID(_ id: String) {
        defaults.set(id, forKey: key)
    }
}
