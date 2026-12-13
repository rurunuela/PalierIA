import PalierKit
import SwiftUI

struct ResourceDiagnosticCard: View {
    let snapshot: ResourceSnapshot
    let mlxStart: ResourceSnapshot?
    let mlxEnd: ResourceSnapshot?
    let mlxResult: DiagnosticResult?
    let thermalConditionWorsened: Bool
    let helpRouter: DiagnosticHelpRouter

    var body: some View {
        DiagnosticCard {
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 12) {
                    Image(systemName: "gauge.with.dots.needle.50percent")
                        .font(.title2).foregroundStyle(.teal)
                        .frame(width: 42, height: 42)
                        .background(.teal.opacity(0.09), in: RoundedRectangle(cornerRadius: 12))
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Ressources et performances").font(.title3.weight(.semibold))
                        Text("Signaux publics macOS · aucune fréquence estimée")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Label(ResourcePresentation.healthTitle(snapshot.health),
                          systemImage: ResourcePresentation.healthSymbol(snapshot.health))
                        .font(.caption.weight(.medium))
                        .foregroundStyle(ResourcePresentation.healthColor(snapshot.health))
                        .padding(.horizontal, 10).padding(.vertical, 6)
                        .background(
                            ResourcePresentation.healthColor(snapshot.health).opacity(0.09),
                            in: Capsule()
                        )
                    DiagnosticHelpButton(topic: .resources, router: helpRouter)
                }

                Grid(alignment: .leading, horizontalSpacing: 28, verticalSpacing: 12) {
                    GridRow {
                        metric("ÉTAT THERMIQUE", ResourcePresentation.thermalTitle(snapshot.thermalLevel))
                        metric("MÉMOIRE DE L’APP", ResourceFormatting.bytes(snapshot.processMemoryBytes))
                        metric("MÉMOIRE DU MAC", ResourceFormatting.bytes(snapshot.physicalMemoryBytes))
                    }
                    GridRow {
                        metric("CHARGE CPU DE L’APP", snapshot.processCPUPercent.map(ResourceFormatting.percent) ?? "Échantillonnage…")
                        metric("CŒURS ACTIFS", "\(snapshot.activeProcessorCount) sur \(snapshot.processorCount)")
                        metric("PRESSION MÉMOIRE", ResourcePresentation.pressureTitle(snapshot.memoryPressure))
                    }
                }

                HStack(spacing: 18) {
                    Label(
                        snapshot.lowPowerModeEnabled ? "Économie d’énergie activée" : "Économie d’énergie désactivée",
                        systemImage: snapshot.lowPowerModeEnabled ? "battery.25percent" : "battery.100percent"
                    )
                    if let throughput = mlxResult?.generatedTokensPerSecond {
                        Label(ResourceFormatting.tokensPerSecond(throughput), systemImage: "speedometer")
                    }
                }
                .font(.callout).foregroundStyle(.secondary)

                if let mlxStart, let mlxEnd {
                    Divider()
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Dernier test MLX").font(.headline)
                        Text("Mémoire de l’app : \(ResourceFormatting.bytes(mlxStart.processMemoryBytes)) → \(ResourceFormatting.bytes(mlxEnd.processMemoryBytes))")
                        Text("État thermique : \(ResourcePresentation.thermalTitle(mlxStart.thermalLevel)) → \(ResourcePresentation.thermalTitle(mlxEnd.thermalLevel))")
                        if thermalConditionWorsened {
                            Label(
                                "La condition thermique s’est dégradée pendant le test. Laissez refroidir le Mac ou choisissez un modèle plus léger.",
                                systemImage: "thermometer.high"
                            )
                            .foregroundStyle(.orange)
                        }
                    }
                    .font(.callout)
                }

                if snapshot.health != .normal {
                    Label(ResourcePresentation.advice(snapshot), systemImage: "lightbulb")
                        .font(.callout).foregroundStyle(.orange)
                }
            }
        }
    }

    private func metric(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.system(size: 10, weight: .semibold))
                .tracking(1).foregroundStyle(.secondary)
            Text(value).font(.callout.weight(.medium)).monospacedDigit()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

enum ResourcePresentation {
    static func healthTitle(_ health: ResourceHealth) -> String {
        switch health {
        case .normal: "Normal"
        case .vigilance: "Vigilance"
        case .degraded: "Dégradé"
        }
    }

    static func healthSymbol(_ health: ResourceHealth) -> String {
        switch health {
        case .normal: "checkmark.circle.fill"
        case .vigilance: "exclamationmark.circle.fill"
        case .degraded: "exclamationmark.triangle.fill"
        }
    }

    static func healthColor(_ health: ResourceHealth) -> Color {
        switch health {
        case .normal: .teal
        case .vigilance, .degraded: .orange
        }
    }

    static func thermalTitle(_ level: ThermalLevel) -> String {
        switch level {
        case .nominal: "Nominal"
        case .fair: "Élevé"
        case .serious: "Sérieux"
        case .critical: "Critique"
        }
    }

    static func pressureTitle(_ pressure: MemoryPressureLevel) -> String {
        switch pressure {
        case .unknown: "En attente d’un événement"
        case .normal: "Normale"
        case .warning: "Avertissement"
        case .critical: "Critique"
        }
    }

    static func advice(_ snapshot: ResourceSnapshot) -> String {
        if snapshot.thermalLevel >= .serious {
            return "Laissez refroidir le Mac avant une nouvelle génération longue."
        }
        if snapshot.memoryPressure >= .warning {
            return "Fermez les applications gourmandes ou choisissez un modèle plus léger."
        }
        if snapshot.lowPowerModeEnabled {
            return "Désactivez le mode économie d’énergie pour mesurer les performances maximales."
        }
        return "Le nombre de cœurs actifs est réduit ; interprétez le débit avec prudence."
    }
}
