import Foundation
import FoundationModels

public enum PrivateCloudComputeState: Sendable, Equatable {
    case requiresMacOS27
    case available
    case deviceNotEligible
    case systemNotReady
    case unavailable
}

public struct PrivateCloudComputeStatus: Sendable, Equatable {
    public let state: PrivateCloudComputeState

    public init(state: PrivateCloudComputeState) {
        self.state = state
    }

    public var isAvailable: Bool {
        state == .available
    }

    public var message: String {
        switch state {
        case .requiresMacOS27:
            "Private Cloud Compute requiert macOS 27 ou une version ultérieure."
        case .available:
            "Private Cloud Compute est prêt. Aucune donnée n’a été envoyée pendant ce diagnostic."
        case .deviceNotEligible:
            "Ce Mac ne permet pas d’utiliser Private Cloud Compute."
        case .systemNotReady:
            "Private Cloud Compute n’est pas encore prêt sur ce Mac."
        case .unavailable:
            "Private Cloud Compute est indisponible pour une raison non reconnue."
        }
    }
}

public enum PrivateCloudComputeDiagnostic {
    public static func status() -> PrivateCloudComputeStatus {
        guard #available(macOS 27.0, *) else {
            return PrivateCloudComputeStatus(state: .requiresMacOS27)
        }

        let model = PrivateCloudComputeLanguageModel()
        switch model.availability {
        case .available:
            return PrivateCloudComputeStatus(state: .available)
        case .unavailable(.deviceNotEligible):
            return PrivateCloudComputeStatus(state: .deviceNotEligible)
        case .unavailable(.systemNotReady):
            return PrivateCloudComputeStatus(state: .systemNotReady)
        case .unavailable:
            return PrivateCloudComputeStatus(state: .unavailable)
        }
    }
}
