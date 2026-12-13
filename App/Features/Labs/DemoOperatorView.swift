import PalierKit
import SwiftUI

struct DemoOperatorView: View {
    @AppStorage("demo-operator-checklist") private var completedChecklist = ""

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                header
                checklist
                ForEach(DemoOperatorGuide.scenarios) { scenario in
                    scenarioCard(scenario)
                }
            }
            .padding(28)
            .frame(maxWidth: 1050)
            .frame(maxWidth: .infinity)
        }
        .background(.quaternary.opacity(0.3))
        .navigationTitle("Régie des démos")
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("Régie du module 2", systemImage: "checklist")
                .font(.largeTitle.bold())
            Text("Fiches hors ligne D9 à D14 : entrées exactes, réglages, déroulé, observations et repli.")
                .foregroundStyle(.secondary)
            Label("Les médias de secours ne sont pas embarqués : leur emplacement attendu est documenté sans donnée réelle d’usager.", systemImage: "externaldrive")
                .font(.callout).foregroundStyle(.secondary)
        }
    }

    private var checklist: some View {
        GroupBox("Préparation la veille") {
            VStack(alignment: .leading, spacing: 10) {
                ForEach(Array(DemoOperatorGuide.preparationChecklist.enumerated()), id: \.offset) { index, item in
                    Toggle(item, isOn: checklistBinding(index))
                }
            }
            .padding(.top, 8)
        }
    }

    private func scenarioCard(_ scenario: DemoOperatorScenario) -> some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 14) {
                Text(scenario.objective).font(.headline)
                Label(scenario.tool, systemImage: "wrench.and.screwdriver")
                guideSection("Réglages", values: scenario.settings)
                guideSection("Entrées exactes", values: scenario.exactInputs, monospaced: true)
                guideSection("Déroulé", values: scenario.steps, numbered: true)
                guideSection("À observer", values: scenario.observations)
                if !scenario.palierFunctions.isEmpty {
                    guideSection("Fonctions Palier", values: scenario.palierFunctions)
                }
                VStack(alignment: .leading, spacing: 5) {
                    Label("Repli", systemImage: "lifepreserver.fill").font(.headline).foregroundStyle(.orange)
                    Text(scenario.fallback)
                    Text(scenario.fallbackAssetLocation).font(.caption.monospaced()).foregroundStyle(.secondary)
                }
            }
            .padding(.top, 8)
        } label: {
            HStack {
                Text("\(scenario.id) — \(scenario.title)").font(.title2.bold())
                Spacer()
                Text(scenario.duration).foregroundStyle(.secondary)
            }
        }
        .accessibilityIdentifier("demo-scenario-\(scenario.id)")
    }

    private func guideSection(
        _ title: String,
        values: [String],
        numbered: Bool = false,
        monospaced: Bool = false
    ) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title).font(.headline)
            ForEach(Array(values.enumerated()), id: \.offset) { index, value in
                Text("\(numbered ? "\(index + 1)." : "•") \(value)")
                    .font(monospaced ? .body.monospaced() : .body)
                    .textSelection(.enabled)
            }
        }
    }

    private func checklistBinding(_ index: Int) -> Binding<Bool> {
        Binding(
            get: { completedIndexes.contains(index) },
            set: { enabled in
                var values = completedIndexes
                if enabled { values.insert(index) } else { values.remove(index) }
                completedChecklist = values.sorted().map(String.init).joined(separator: ",")
            }
        )
    }

    private var completedIndexes: Set<Int> {
        Set(completedChecklist.split(separator: ",").compactMap { Int($0) })
    }
}
