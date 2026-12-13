import Foundation

public enum MeasurementAccuracy: Sendable, Equatable {
    case exact
    case estimated
}

public struct TokenMeasurement: Sendable, Equatable {
    public let count: Int
    public let accuracy: MeasurementAccuracy

    public init(count: Int, accuracy: MeasurementAccuracy) {
        self.count = count
        self.accuracy = accuracy
    }
}

public struct DiagnosticResult: Sendable, Equatable {
    public let response: String
    public let promptTokens: TokenMeasurement
    public let generatedTokens: TokenMeasurement?
    public let duration: Duration
    public let loadingDuration: Duration?
    public let timeToFirstToken: Duration?
    public let model: DiagnosticModelReference?

    public init(
        response: String,
        promptTokens: Int,
        promptTokenAccuracy: MeasurementAccuracy = .exact,
        generatedTokens: Int? = nil,
        generatedTokenAccuracy: MeasurementAccuracy = .exact,
        duration: Duration,
        loadingDuration: Duration? = nil,
        timeToFirstToken: Duration? = nil,
        model: DiagnosticModelReference? = nil
    ) throws {
        guard !response.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw DiagnosticError.emptyResponse
        }
        self.response = response.trimmingCharacters(in: .whitespacesAndNewlines)
        self.promptTokens = TokenMeasurement(count: promptTokens, accuracy: promptTokenAccuracy)
        self.generatedTokens = generatedTokens.map {
            TokenMeasurement(count: $0, accuracy: generatedTokenAccuracy)
        }
        self.duration = duration
        self.loadingDuration = loadingDuration
        self.timeToFirstToken = timeToFirstToken
        self.model = model
    }
}

public typealias DiagnosticModelReference = EngineReference

public enum ProbeState: Sendable, Equatable {
    case idle
    case downloading(Double)
    case loading(Double)
    case generating
    case success(DiagnosticResult)
    case failure(String)

    public var isRunning: Bool {
        switch self {
        case .downloading, .loading, .generating: true
        default: false
        }
    }
}

public enum DiagnosticError: LocalizedError, Sendable, Equatable {
    case appleUnavailable(String)
    case networkUnavailable
    case modelNotDownloaded
    case emptyResponse
    case cancelled
    case operationFailed(String)

    public var errorDescription: String? {
        switch self {
        case .appleUnavailable(let reason):
            reason
        case .networkUnavailable:
            "Connexion réseau indisponible. Connectez ce Mac à Internet, puis relancez le test MLX."
        case .modelNotDownloaded:
            "Le modèle MLX n’est pas téléchargé. Une connexion Internet est nécessaire au premier essai."
        case .emptyResponse:
            "Le modèle n’a renvoyé aucun texte. Relancez le test."
        case .cancelled:
            "Test annulé. Vous pouvez le relancer."
        case .operationFailed(let detail):
            "Le test a échoué : \(detail)"
        }
    }

    public static func message(for error: any Error) -> String {
        if error is CancellationError {
            return DiagnosticError.cancelled.localizedDescription
        }
        if let diagnosticError = error as? DiagnosticError {
            return diagnosticError.localizedDescription
        }
        let nativeError = error as NSError
        if error.localizedDescription.localizedCaseInsensitiveContains("embed_token")
            && error.localizedDescription.localizedCaseInsensitiveContains("not found") {
            return "Les poids d’embedding du modèle sont absents ou incompatibles avec le chargeur utilisé. Purgez ce modèle dans Diagnostic, puis téléchargez de nouveau sa révision figée."
        }
        if nativeError.domain == NSCocoaErrorDomain,
           nativeError.code == NSFileReadNoSuchFileError {
            return DiagnosticError.modelNotDownloaded.localizedDescription
        }
        if nativeError.domain == NSURLErrorDomain {
            switch nativeError.code {
            case NSURLErrorCancelled:
                return DiagnosticError.cancelled.localizedDescription
            case NSURLErrorNotConnectedToInternet, NSURLErrorNetworkConnectionLost,
                 NSURLErrorCannotFindHost, NSURLErrorCannotConnectToHost,
                 NSURLErrorDNSLookupFailed, NSURLErrorTimedOut:
                return DiagnosticError.networkUnavailable.localizedDescription
            default:
                break
            }
        }
        if let underlying = nativeError.userInfo[NSUnderlyingErrorKey] as? NSError,
           underlying.domain == NSURLErrorDomain {
            return message(for: underlying)
        }
        return DiagnosticError.operationFailed(error.localizedDescription).localizedDescription
    }
}

public enum DiagnosticFormatting {
    public static func duration(_ duration: Duration) -> String {
        let components = duration.components
        let seconds = Double(components.seconds) + Double(components.attoseconds) / 1e18
        return seconds.formatted(
            .number.locale(Locale(identifier: "fr_FR")).precision(.fractionLength(2))
        ) + " s"
    }

    public static func downloadSize(_ bytes: Int64) -> String {
        let megabytes = Double(bytes) / 1_000_000
        return megabytes.formatted(
            .number.locale(Locale(identifier: "fr_FR")).precision(.fractionLength(0))
        ) + " Mo"
    }

    public static func parameterCount(_ count: Int) -> String {
        let millions = Double(count) / 1_000_000
        return millions.formatted(
            .number.locale(Locale(identifier: "fr_FR")).precision(.fractionLength(0))
        ) + " millions"
    }

    public static func quantization(bits: Int, groupSize: Int) -> String {
        "\(bits) bits · groupe \(groupSize)"
    }
}
