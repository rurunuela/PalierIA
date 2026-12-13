import PalierKit
import SwiftUI

enum ProbeSource {
    case apple
    case mlx

    var measurementNote: String {
        switch self {
        case .apple:
            "Tokens du prompt mesurés avec tokenCount(for:). Durée : comptage et réponse."
        case .mlx:
            "Tokens du prompt complet, gabarit de conversation compris."
        }
    }
}

struct ProbeOutput: View {
    let state: ProbeState
    let prompt: String
    let source: ProbeSource
    var approximateDownloadBytes: Int64? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            switch state {
            case .idle:
                EmptyView()
            case .downloading(let fraction):
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text(ProbePresentation.title(for: state))
                        Spacer()
                        Text(fraction.formatted(.percent.precision(.fractionLength(1)))).monospacedDigit()
                    }
                    ProgressView(value: fraction, total: 1)
                    if let approximateDownloadBytes {
                        Text("\(DiagnosticFormatting.downloadSize(Int64(Double(approximateDownloadBytes) * fraction))) reçus sur environ \(DiagnosticFormatting.downloadSize(approximateDownloadBytes))")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .font(.callout)
            case .loading(let fraction):
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text(ProbePresentation.title(for: state))
                        Spacer()
                        Text(fraction.formatted(.percent.precision(.fractionLength(1))))
                            .monospacedDigit()
                    }
                    ProgressView(value: fraction, total: 1)
                    Text("Le modèle est lu depuis le cache local. Aucun téléchargement réseau.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .font(.callout)
            case .generating:
                HStack(spacing: 10) {
                    ProgressView().controlSize(.small)
                    Text(ProbePresentation.title(for: state)).font(.callout)
                }
            case .failure(let message):
                Label(message, systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.orange).font(.callout).textSelection(.enabled)
            case .success(let result):
                VStack(alignment: .leading, spacing: 12) {
                    Label("Le modèle a répondu", systemImage: "checkmark.circle.fill")
                        .font(.caption.weight(.semibold)).foregroundStyle(.teal)
                    Text(result.response).font(.system(size: 17)).lineSpacing(4)
                        .textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
                    HStack(spacing: 18) {
                        Label("\(result.promptTokens.count) tokens de prompt", systemImage: "text.alignleft")
                        Label(DiagnosticFormatting.duration(result.duration), systemImage: "stopwatch")
                        if let generatedTokens = result.generatedTokens {
                            Text("\(generatedTokens.count) tokens générés")
                        }
                    }
                    .font(.caption).foregroundStyle(.secondary)
                    if let loading = result.loadingDuration {
                        Text("Téléchargement et chargement : \(DiagnosticFormatting.duration(loading)) · génération mesurée séparément.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Text(source.measurementNote).font(.caption).foregroundStyle(.secondary)
                }
                .padding(16)
                .background(.teal.opacity(0.045), in: RoundedRectangle(cornerRadius: 12))
            }
            if state != .idle {
                DisclosureGroup("Voir le prompt envoyé") {
                    Text(prompt).font(.callout).foregroundStyle(.secondary)
                        .textSelection(.enabled).padding(.top, 4)
                }
                .font(.caption)
            }
        }
    }
}

enum ProbePresentation {
    static func title(for state: ProbeState) -> String {
        switch state {
        case .idle: "En attente"
        case .downloading: "Téléchargement du modèle…"
        case .loading: "Chargement du modèle depuis le disque…"
        case .generating: "Génération de la réponse…"
        case .success: "Test réussi"
        case .failure: "Test échoué"
        }
    }
}
