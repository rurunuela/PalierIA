import Foundation

enum AppModePreference {
    static let trainerModeKey = "navigation.trainer-mode"
}

enum AppDestination: String, CaseIterable, Hashable, Identifiable {
    case diagnostic
    case macCapability
    case tokens
    case context
    case composer
    case staircase
    case abComparison
    case promptAnalysis
    case document
    case mirror
    case comparison
    case nonDeterminism
    case underHood
    case quantization
    case localVision
    case mistralCloud
    case demoOperator

    var id: Self { self }

    var title: LocalizedStringResource {
        switch self {
        case .diagnostic: "Diagnostic"
        case .macCapability: "Mon Mac peut-il ?"
        case .tokens: "Tokens"
        case .context: "Contexte"
        case .composer: "Composer"
        case .staircase: "Escalier"
        case .abComparison: "Comparaison A/B"
        case .promptAnalysis: "Analyser"
        case .document: "Document"
        case .mirror: "Miroir"
        case .comparison: "Comparateur"
        case .nonDeterminism: "Non-déterminisme"
        case .underHood: "Sous le capot"
        case .quantization: "Quantification"
        case .localVision: "Vision locale"
        case .mistralCloud: "Mistral API"
        case .demoOperator: "Régie des démos"
        }
    }

    var systemImage: String {
        switch self {
        case .diagnostic: "stethoscope"
        case .macCapability: "laptopcomputer.and.arrow.down"
        case .tokens: "text.word.spacing"
        case .context: "rectangle.split.3x1"
        case .composer: "square.stack.3d.up"
        case .staircase: "stairs"
        case .abComparison: "rectangle.split.2x1"
        case .promptAnalysis: "text.magnifyingglass"
        case .document: "doc.text.magnifyingglass"
        case .mirror: "arrow.left.arrow.right"
        case .comparison: "square.split.2x1"
        case .nonDeterminism: "repeat"
        case .underHood: "gauge.with.dots.needle.67percent"
        case .quantization: "square.stack.3d.up"
        case .localVision: "photo.on.rectangle.angled"
        case .mistralCloud: "cloud"
        case .demoOperator: "checklist"
        }
    }

    var isTrainerOnly: Bool {
        switch self {
        case .staircase, .mirror, .demoOperator:
            true
        default:
            false
        }
    }
}

struct AppNavigationSection: Identifiable, Equatable {
    let id: String
    let title: LocalizedStringResource
    let destinations: [AppDestination]

    static let discoverySections = [
        AppNavigationSection(id: "my-mac", title: "MON MAC", destinations: [.diagnostic, .macCapability]),
        AppNavigationSection(id: "understand", title: "COMPRENDRE", destinations: [.tokens, .context, .nonDeterminism, .underHood, .quantization]),
        AppNavigationSection(id: "compare", title: "COMPARER", destinations: [.comparison, .abComparison, .mistralCloud]),
        AppNavigationSection(id: "build", title: "CONSTRUIRE", destinations: [.composer, .promptAnalysis, .document]),
        AppNavigationSection(id: "multimodal", title: "MULTIMODAL", destinations: [.localVision])
    ]

    static let trainerSection = AppNavigationSection(
        id: "trainer",
        title: "FORMATEUR",
        destinations: [.staircase, .mirror, .demoOperator]
    )

    static func visibleSections(trainerModeEnabled: Bool) -> [AppNavigationSection] {
        trainerModeEnabled ? discoverySections + [trainerSection] : discoverySections
    }
}
