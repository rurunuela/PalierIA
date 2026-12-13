import Foundation
import FoundationModels

public struct AppleModelStatus: Sendable, Equatable {
    public let isAvailable: Bool
    public let message: String
    public let contextSize: Int
    public let languages: [String]
    public let supportsFrench: Bool

    public init(
        isAvailable: Bool,
        message: String,
        contextSize: Int,
        languages: [String],
        supportsFrench: Bool
    ) {
        self.isAvailable = isAvailable
        self.message = message
        self.contextSize = contextSize
        self.languages = languages
        self.supportsFrench = supportsFrench
    }
}

public enum AppleDiagnostic {
    public static func availabilityMessage(
        for availability: SystemLanguageModel.Availability
    ) -> String {
        switch availability {
        case .available:
            "Le modèle Apple est prêt à répondre sur ce Mac."
        case .unavailable(let reason):
            switch reason {
            case .deviceNotEligible:
                "Ce Mac n’est pas compatible avec Apple Intelligence."
            case .appleIntelligenceNotEnabled:
                "Apple Intelligence est désactivé. Activez-le dans Réglages Système > Apple Intelligence et Siri."
            case .modelNotReady:
                "Le modèle Apple n’est pas encore téléchargé ou prêt. Vérifiez Apple Intelligence dans Réglages Système."
            @unknown default:
                "Le modèle Apple est indisponible pour une raison non reconnue."
            }
        }
    }

    public static func status() -> AppleModelStatus {
        let model = SystemLanguageModel.default
        let frenchLocale = Locale(identifier: "fr_FR")
        let languages = model.supportedLanguages.map { language in
            let identifier = language.minimalIdentifier
            return frenchLocale.localizedString(forIdentifier: identifier) ?? identifier
        }.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
        return AppleModelStatus(
            isAvailable: model.isAvailable,
            message: availabilityMessage(for: model.availability),
            contextSize: model.contextSize,
            languages: languages,
            supportsFrench: model.supportsLocale(Locale(identifier: "fr_FR"))
        )
    }

    public static func run() async throws -> DiagnosticResult {
        let model = SystemLanguageModel.default
        guard model.isAvailable else {
            throw DiagnosticError.appleUnavailable(availabilityMessage(for: model.availability))
        }
        let prompt = DiagnosticConfiguration.applePrompt
        let clock = ContinuousClock()
        let start = clock.now
        let tokens = try await model.tokenCount(for: prompt)
        try Task.checkCancellation()
        let session = LanguageModelSession(model: model)
        let response = try await session.respond(
            to: prompt,
            options: GenerationOptions(temperature: 0.2, maximumResponseTokens: 96)
        )
        try Task.checkCancellation()
        return try DiagnosticResult(
            response: response.content,
            promptTokens: tokens,
            duration: start.duration(to: clock.now)
        )
    }
}
