import PalierKit
import SwiftUI

struct DiagnosticIntroduction: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("AVANT LA DÉMONSTRATION")
                .font(.caption.weight(.semibold)).tracking(1.5)
                .foregroundStyle(.teal)
            Text("Tout commence ici.")
                .font(.system(size: 32, weight: .bold, design: .rounded))
            Text("Vérifiez votre environnement et la disponibilité des moteurs Apple et MLX.")
                .font(.title3).foregroundStyle(.secondary)
        }
    }
}

struct MachineDiagnosticCard: View {
    let machine: MachineDiagnostic
    let helpRouter: DiagnosticHelpRouter

    var body: some View {
        DiagnosticCard {
            HStack(spacing: 22) {
                Image(systemName: "desktopcomputer").font(.largeTitle).foregroundStyle(.teal)
                metric("SYSTÈME", value: "macOS \(machine.macOSVersion)")
                Divider().frame(height: 32)
                metric("PUCE", value: machine.chip)
                Divider().frame(height: 32)
                metric("MÉMOIRE", value: "\(machine.memoryGB) Go")
                Spacer(minLength: 0)
                DiagnosticHelpButton(topic: .machine, router: helpRouter)
            }
        }
    }

    private func metric(_ title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title).font(.system(size: 10, weight: .semibold))
                .tracking(1).foregroundStyle(.secondary)
            Text(value).font(.callout.weight(.medium))
        }
    }
}

struct AppleDiagnosticCard: View {
    let status: AppleModelStatus?
    let state: ProbeState
    let canTest: Bool
    let helpRouter: DiagnosticHelpRouter
    let startTest: () -> Void

    var body: some View {
        DiagnosticCard {
            VStack(alignment: .leading, spacing: 16) {
                DiagnosticCardHeader(
                    title: "Modèle Apple", subtitle: "Foundation Models · intégré à macOS",
                    symbol: "apple.logo", badge: status?.isAvailable == true ? "Disponible" : "Indisponible",
                    badgeSymbol: status?.isAvailable == true ? "checkmark.circle.fill" : "exclamationmark.circle.fill",
                    color: status?.isAvailable == true ? .teal : .orange,
                    helpTopic: .apple,
                    helpRouter: helpRouter
                )
                if let status {
                    Text(status.message).font(.callout)
                        .foregroundStyle(status.isAvailable ? Color.secondary : Color.orange)
                        .textSelection(.enabled)
                    HStack(spacing: 20) {
                        Label("\(status.contextSize.formatted()) tokens de contexte", systemImage: "rectangle.stack")
                        Label(status.supportsFrench ? "Français pris en charge" : "Français non pris en charge",
                              systemImage: status.supportsFrench ? "checkmark.bubble" : "exclamationmark.bubble")
                    }
                    .font(.callout).foregroundStyle(.secondary)
                    DisclosureGroup("\(status.languages.count) langues prises en charge") {
                        Text(status.languages.joined(separator: " · "))
                            .font(.callout).foregroundStyle(.secondary).textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading).padding(.top, 6)
                    }
                    .font(.callout)
                } else {
                    ProgressView("Lecture de l’état du modèle Apple…")
                }
                Divider()
                HStack {
                    Button("Tester le modèle Apple", systemImage: "play.fill", action: startTest)
                        .buttonStyle(.borderedProminent).disabled(!canTest)
                        .accessibilityIdentifier("testApple")
                    Spacer()
                    Text("Une phrase courte, en français").font(.caption).foregroundStyle(.secondary)
                    DiagnosticHelpButton(topic: .measurements, router: helpRouter)
                }
                ProbeOutput(state: state, prompt: DiagnosticConfiguration.applePrompt, source: .apple)
            }
        }
    }
}

struct PrivateCloudComputeDiagnosticCard: View {
    let status: PrivateCloudComputeStatus?
    let helpRouter: DiagnosticHelpRouter

    var body: some View {
        DiagnosticCard {
            VStack(alignment: .leading, spacing: 16) {
                DiagnosticCardHeader(
                    title: "Apple Intelligence cloud", subtitle: "Private Cloud Compute · serveur privé Apple",
                    symbol: "cloud", badge: status?.state == .available ? "Disponible" : status?.state == .requiresMacOS27 ? "macOS 27 requis" : "Indisponible",
                    badgeSymbol: status?.state == .available ? "checkmark.circle.fill" : "exclamationmark.circle.fill",
                    color: status?.state == .available ? .teal : .orange,
                    helpTopic: .privateCloudCompute,
                    helpRouter: helpRouter
                )
                if let status {
                    Text(status.message).font(.callout)
                        .foregroundStyle(status.isAvailable ? Color.secondary : Color.orange)
                        .textSelection(.enabled)
                    Label("Détection uniquement · aucune requête envoyée", systemImage: "eye")
                        .font(.caption).foregroundStyle(.secondary)
                } else {
                    ProgressView("Lecture de l’état de Private Cloud Compute…")
                }
            }
        }
    }
}

struct MLXDiagnosticCard: View {
    let state: ProbeState
    let models: [MLXModelProfile]
    let reports: [MLXMetadataReport]
    let storageReports: [String: MLXModelCache.StorageReport]
    let physicalMemoryBytes: UInt64
    let selectedModelID: String
    let loadedModelID: String?
    let canTest: Bool
    let cacheOperationError: String?
    let cacheOperationMessage: String?
    let helpRouter: DiagnosticHelpRouter
    let testModel: (String) -> Void
    let downloadModel: (MLXModelProfile) -> Void
    let purgeModel: (MLXModelProfile) -> Void
    let cancelOperation: () -> Void

    var body: some View {
        DiagnosticCard {
            VStack(alignment: .leading, spacing: 16) {
                DiagnosticCardHeader(
                    title: "Catalogue MLX", subtitle: "MLX Swift LM \(DiagnosticConfiguration.mlxVersion) · Apple Silicon",
                    symbol: "cpu", badge: "\(installedCount)/\(models.count) installés", badgeSymbol: "internaldrive", color: .teal,
                    helpTopic: .mlx, helpRouter: helpRouter
                )
                Text("Tous les modèles connus sont présentés ici. Le téléchargement, le test et la purge restent des actions explicites par modèle.")
                    .font(.callout).foregroundStyle(.secondary)
                if let cacheOperationError {
                    Label(cacheOperationError, systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                }
                if let cacheOperationMessage {
                    Label(cacheOperationMessage, systemImage: "checkmark.circle.fill")
                        .foregroundStyle(.teal)
                }
                VStack(spacing: 12) {
                    ForEach(models) { model in
                        let report = reports.first { $0.expected.modelID == model.id }
                        MLXCatalogRow(
                            model: model,
                            report: report,
                            storage: storageReports[model.id],
                            physicalMemoryBytes: physicalMemoryBytes,
                            state: model.id == selectedModelID ? state : .idle,
                            isLoaded: model.id == loadedModelID,
                            canAct: canTest,
                            test: { testModel(model.id) },
                            download: { downloadModel(model) },
                            purge: { purgeModel(model) },
                            cancel: cancelOperation
                        )
                    }
                }
            }
        }
    }

    private var installedCount: Int {
        reports.count { $0.localState.isInstalled }
    }
}

private struct MLXCatalogRow: View {
    let model: MLXModelProfile
    let report: MLXMetadataReport?
    let storage: MLXModelCache.StorageReport?
    let physicalMemoryBytes: UInt64
    let state: ProbeState
    let isLoaded: Bool
    let canAct: Bool
    let test: () -> Void
    let download: () -> Void
    let purge: () -> Void
    let cancel: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(model.name).font(.headline)
                    if isLoaded { status("Chargé", symbol: "memorychip.fill", color: .teal) }
                    if isInstalled {
                        status("Installé", symbol: "internaldrive.fill", color: .secondary)
                    } else {
                        status("Non installé", symbol: "icloud.and.arrow.down", color: .orange)
                    }
                }
                Text(model.metadata.modelID).font(.caption.monospaced()).foregroundStyle(.secondary)
                    .textSelection(.enabled)
                Text("\(model.metadata.architecture) · \(DiagnosticFormatting.parameterCount(model.metadata.parameterCount)) de paramètres · \(modalityTitle)")
                    .font(.caption).foregroundStyle(.secondary)
                libraryFacts
                Text(model.recommendedUse).font(.caption)
                Text(model.limitations).font(.caption).foregroundStyle(.secondary)
                if let report {
                    DisclosureGroup("Détails techniques") {
                        MLXMetadataDetails(report: report).padding(.top, 8)
                    }
                    .font(.caption)
                }
                ProbeOutput(
                    state: state,
                    prompt: DiagnosticConfiguration.mlxPrompt,
                    source: .mlx,
                    approximateDownloadBytes: model.metadata.approximateDownloadBytes
                )
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 8) {
                if state.isRunning {
                    Button("Annuler", systemImage: "stop.circle", role: .cancel, action: cancel)
                        .buttonStyle(.borderedProminent)
                } else if isInstalled {
                    Button("Tester MLX", systemImage: "play.fill", action: test)
                        .buttonStyle(.borderedProminent).disabled(!canAct)
                    Button("Purger", systemImage: "trash", role: .destructive, action: purge)
                        .disabled(!canAct)
                } else {
                    Button("Tester MLX", systemImage: "play.fill", action: test)
                        .buttonStyle(.bordered)
                        .disabled(true)
                        .help("Téléchargez d’abord ce modèle.")
                    Button("Télécharger", systemImage: "arrow.down.circle", action: download)
                        .buttonStyle(.borderedProminent).disabled(!canAct)
                }
            }
        }
        .padding(12)
        .background(.secondary.opacity(0.045), in: RoundedRectangle(cornerRadius: 10))
    }

    private var isInstalled: Bool { report?.localState.isInstalled == true }

    private var modalityTitle: String {
        switch model.modality {
        case .text: "Texte"
        case .visionLanguage: "Texte et vision"
        }
    }

    private var libraryFacts: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text("Quantification : \(DiagnosticFormatting.quantization(bits: model.metadata.quantizationBits, groupSize: model.metadata.quantizationGroupSize)) · Licence : \(licenseTitle)")
            Text("Téléchargement annoncé : \(DiagnosticFormatting.downloadSize(model.metadata.approximateDownloadBytes)) · Occupation réelle : \(occupiedSizeTitle)")
            if let storage {
                let fits = storage.isEstimatedToFit(physicalMemoryBytes: physicalMemoryBytes)
                Label(
                    "Mémoire nécessaire estimée : \(DiagnosticFormatting.downloadSize(storage.estimatedMemoryBytes)) · \(fits ? "devrait tenir sur ce Mac" : "risque de dépasser la mémoire confortable de ce Mac")",
                    systemImage: fits ? "checkmark.circle" : "exclamationmark.triangle"
                )
                .foregroundStyle(fits ? .teal : .orange)
            }
        }
        .font(.caption)
        .foregroundStyle(.secondary)
    }

    private var occupiedSizeTitle: String {
        guard let occupiedBytes = storage?.occupiedBytes else { return "non installé" }
        return DiagnosticFormatting.downloadSize(occupiedBytes)
    }

    private var licenseTitle: String {
        let license = model.metadata.license.trimmingCharacters(in: .whitespacesAndNewlines)
        return license.isEmpty ? "Inconnue" : license
    }

    private func status(_ title: String, symbol: String, color: Color) -> some View {
        Label(title, systemImage: symbol).font(.caption2.weight(.medium)).foregroundStyle(color)
    }
}

private struct MLXMetadataDetails: View {
    let report: MLXMetadataReport

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Grid(alignment: .leading, horizontalSpacing: 28, verticalSpacing: 12) {
                GridRow {
                    metric("CONTEXTE", "\(report.expected.contextLength.formatted()) tokens")
                    metric(
                        "QUANTIFICATION",
                        DiagnosticFormatting.quantization(
                            bits: report.expected.quantizationBits,
                            groupSize: report.expected.quantizationGroupSize
                        )
                    )
                    metric("VOCABULAIRE", "\(report.expected.vocabularySize.formatted()) tokens")
                }
                GridRow {
                    metric("ARCHITECTURE", report.expected.architecture)
                    metric("LANGUE PRINCIPALE", report.expected.primaryLanguage)
                    metric("LICENCE", report.expected.license)
                }
            }
            localValidation
            DisclosureGroup("Identifiant et révision vérifiés") {
                VStack(alignment: .leading, spacing: 6) {
                    Text(report.expected.modelID)
                    Text(report.expected.revision)
                }
                .font(.caption.monospaced())
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
                .padding(.top, 6)
            }
            .font(.callout)
        }
        .padding(14)
        .background(.secondary.opacity(0.055), in: RoundedRectangle(cornerRadius: 12))
    }

    private var localValidation: some View {
        Group {
            switch report.localState {
            case .notCached:
                Label(
                    "Valeurs de référence vérifiées pour la révision figée. Le fichier local sera validé après le premier téléchargement.",
                    systemImage: "checkmark.seal"
                )
                .foregroundStyle(.secondary)
            case .matches:
                Label(
                    "config.json lu dans le cache local : les valeurs correspondent à la révision attendue.",
                    systemImage: "checkmark.circle.fill"
                )
                .foregroundStyle(.teal)
            case .differs(let local, let differences):
                VStack(alignment: .leading, spacing: 5) {
                    Label(
                        "Le config.json local diffère : \(differences.joined(separator: ", ")).",
                        systemImage: "exclamationmark.triangle.fill"
                    )
                    Text(localSummary(local)).font(.caption)
                }
                .foregroundStyle(.orange)
            case .unreadable(let message):
                Label(message, systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
            }
        }
        .font(.callout)
    }

    private func metric(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.system(size: 10, weight: .semibold))
                .tracking(1).foregroundStyle(.secondary)
            Text(value).font(.callout.weight(.medium)).textSelection(.enabled)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func localSummary(_ local: MLXLocalModelMetadata) -> String {
        "Local : \(local.architecture) · \(local.contextLength) tokens · \(local.quantizationBits) bits/groupe \(local.quantizationGroupSize) · vocabulaire \(local.vocabularySize)"
    }
}

struct DiagnosticCard<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        content.padding(22)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.background, in: RoundedRectangle(cornerRadius: 18))
            .overlay { RoundedRectangle(cornerRadius: 18).strokeBorder(.primary.opacity(0.07)) }
    }
}

private struct DiagnosticCardHeader: View {
    let title: String
    let subtitle: String
    let symbol: String
    let badge: String
    let badgeSymbol: String
    let color: Color
    let helpTopic: DiagnosticHelpTopic
    let helpRouter: DiagnosticHelpRouter

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: symbol).font(.title2).foregroundStyle(.teal)
                .frame(width: 42, height: 42)
                .background(.teal.opacity(0.09), in: RoundedRectangle(cornerRadius: 12))
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.title3.weight(.semibold))
                Text(subtitle).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Label(badge, systemImage: badgeSymbol)
                .font(.caption.weight(.medium)).foregroundStyle(color)
                .padding(.horizontal, 10).padding(.vertical, 6)
                .background(color.opacity(0.09), in: Capsule())
            DiagnosticHelpButton(topic: helpTopic, router: helpRouter)
        }
    }
}
