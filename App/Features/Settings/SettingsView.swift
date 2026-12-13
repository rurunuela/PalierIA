import SwiftUI

struct SettingsView: View {
    @State private var store = EngineSettingsStore()
    @AppStorage(AppModePreference.trainerModeKey) private var trainerModeEnabled = false

    var body: some View {
        TabView {
            Tab("Moteurs", systemImage: "cpu") {
                EnginesSettingsForm(store: store)
            }
            Tab("Application", systemImage: "slider.horizontal.3") {
                Form {
                    Section("Interface") {
                        Toggle("Mode Formateur", isOn: $trainerModeEnabled)
                            .accessibilityIdentifier("trainer-mode-toggle")
                        Text("Ajoute les outils de régie, l’Escalier, le Miroir et le mode projection. Les écrans de découverte restent disponibles.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .formStyle(.grouped)
            }
        }
        .frame(width: 620, height: 620)
    }
}

private struct EnginesSettingsForm: View {
    @Bindable var store: EngineSettingsStore

    var body: some View {
        Form {
            EngineAvailabilitySection(store: store)
            MistralCredentialSection(store: store)
            MistralBudgetSection(store: store)
        }
        .formStyle(.grouped)
    }
}

private struct EngineAvailabilitySection: View {
    @Bindable var store: EngineSettingsStore

    var body: some View {
        Section("Moteurs") {
            ForEach(store.engines) { engine in
                Toggle(isOn: Binding(
                    get: { engine.isEnabled },
                    set: { store.setEnabled($0, for: engine.id) }
                )) {
                    VStack(alignment: .leading) {
                        Text(engine.name)
                        Text(engine.detail)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .disabled(!engine.isTechnicallyAvailable)
            }

            Picker("Moteur par défaut", selection: Binding(
                get: { store.defaultEngineID },
                set: { store.selectDefault($0) }
            )) {
                ForEach(store.enabledAndAvailableEngines) { engine in
                    Text(engine.name).tag(engine.id)
                }
            }
        }
    }
}

private struct MistralCredentialSection: View {
    @Bindable var store: EngineSettingsStore

    var body: some View {
        Section("Clé API Mistral") {
            SecureField("Nouvelle clé ou clé de remplacement", text: $store.pendingAPIKey)
                .textContentType(.password)

            Text(store.keyStatus)
                .font(.caption)
                .foregroundStyle(.secondary)

            HStack {
                Button("Enregistrer") { store.saveAPIKey() }
                    .disabled(store.pendingAPIKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                Button(store.isTestingKey ? "Test en cours…" : "Tester la clé") {
                    Task { await store.testAPIKey() }
                }
                .disabled(store.isTestingKey || (!store.hasStoredAPIKey && store.pendingAPIKey.isEmpty))
                if store.hasStoredAPIKey {
                    Button("Supprimer", role: .destructive) { store.deleteAPIKey() }
                }
            }

            Text("La clé est stockée dans le Trousseau macOS et n’est jamais réaffichée.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}

private struct MistralBudgetSection: View {
    @Bindable var store: EngineSettingsStore

    var body: some View {
        Section("Estimation locale Mistral") {
            TextField("Budget mensuel facultatif (€)", value: $store.monthlyBudget, format: .number)
            TextField("Entrée par million de tokens (€)", value: $store.inputPrice, format: .number)
            TextField("Sortie par million de tokens (€)", value: $store.outputPrice, format: .number)
            Button("Enregistrer les estimations") { store.saveBudgetAndPrices() }
            Text("Ces valeurs sont locales et indicatives : elles ne représentent pas le quota officiel du compte Mistral.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}
