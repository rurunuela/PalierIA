import Foundation
import Observation

struct EnginePreference: Identifiable, Equatable {
    let id: String
    let name: String
    let detail: String
    let isTechnicallyAvailable: Bool
    var isEnabled: Bool
}

protocol EnginePreferencesStoring: Sendable {
    func enabledEngineIDs() -> Set<String>?
    func saveEnabledEngineIDs(_ ids: Set<String>)
    func defaultEngineID() -> String?
    func saveDefaultEngineID(_ id: String?)
    func monthlyBudget() -> Double?
    func saveMonthlyBudget(_ value: Double?)
    func inputPrice() -> Double
    func outputPrice() -> Double
    func savePrices(input: Double, output: Double)
}

struct UserDefaultsEnginePreferences: EnginePreferencesStoring, @unchecked Sendable {
    private let defaults: UserDefaults
    private let prefix = "engine-settings."

    init(defaults: UserDefaults = .standard) { self.defaults = defaults }

    func enabledEngineIDs() -> Set<String>? {
        guard let values = defaults.stringArray(forKey: prefix + "enabled") else { return nil }
        return Set(values)
    }

    func saveEnabledEngineIDs(_ ids: Set<String>) {
        defaults.set(ids.sorted(), forKey: prefix + "enabled")
    }

    func defaultEngineID() -> String? { defaults.string(forKey: prefix + "default") }

    func saveDefaultEngineID(_ id: String?) { defaults.set(id, forKey: prefix + "default") }

    func monthlyBudget() -> Double? {
        guard defaults.object(forKey: prefix + "monthly-budget") != nil else { return nil }
        return defaults.double(forKey: prefix + "monthly-budget")
    }

    func saveMonthlyBudget(_ value: Double?) { defaults.set(value, forKey: prefix + "monthly-budget") }

    func inputPrice() -> Double { defaults.double(forKey: prefix + "mistral-input-price") }
    func outputPrice() -> Double { defaults.double(forKey: prefix + "mistral-output-price") }

    func savePrices(input: Double, output: Double) {
        defaults.set(input, forKey: prefix + "mistral-input-price")
        defaults.set(output, forKey: prefix + "mistral-output-price")
    }
}

@MainActor
@Observable
final class EngineSettingsStore {
    var engines: [EnginePreference] = []
    var defaultEngineID = ""
    var monthlyBudget: Double?
    var inputPrice = 0.0
    var outputPrice = 0.0
    var pendingAPIKey = ""
    private(set) var hasStoredAPIKey = false
    private(set) var keyStatus = "Aucune clé enregistrée"
    private(set) var isTestingKey = false

    private let preferences: any EnginePreferencesStoring
    private let keyStore: any APIKeyStoring
    private let client: MistralAPIClient

    init(
        preferences: any EnginePreferencesStoring = UserDefaultsEnginePreferences(),
        keyStore: any APIKeyStoring = KeychainAPIKeyStore.shared,
        client: MistralAPIClient = MistralAPIClient()
    ) {
        self.preferences = preferences
        self.keyStore = keyStore
        self.client = client
        load()
    }

    var enabledAndAvailableEngines: [EnginePreference] {
        engines.filter { $0.isEnabled && $0.isTechnicallyAvailable }
    }

    func setEnabled(_ enabled: Bool, for id: String) {
        guard let index = engines.firstIndex(where: { $0.id == id }) else { return }
        engines[index].isEnabled = enabled
        preferences.saveEnabledEngineIDs(Set(engines.filter(\.isEnabled).map(\.id)))
        repairDefaultEngineIfNeeded()
    }

    func selectDefault(_ id: String) {
        guard enabledAndAvailableEngines.contains(where: { $0.id == id }) else { return }
        defaultEngineID = id
        preferences.saveDefaultEngineID(id)
    }

    func saveBudgetAndPrices() {
        preferences.saveMonthlyBudget(monthlyBudget)
        preferences.savePrices(input: inputPrice, output: outputPrice)
    }

    func saveAPIKey() {
        let normalized = pendingAPIKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalized.isEmpty else {
            keyStatus = "Saisissez une clé avant de l’enregistrer."
            return
        }
        do {
            try keyStore.save(normalized)
            pendingAPIKey = ""
            hasStoredAPIKey = true
            keyStatus = "Clé enregistrée dans le Trousseau."
        } catch {
            pendingAPIKey = ""
            keyStatus = error.localizedDescription
        }
    }

    func deleteAPIKey() {
        do {
            try keyStore.delete()
            pendingAPIKey = ""
            hasStoredAPIKey = false
            keyStatus = "Clé supprimée."
        } catch {
            keyStatus = error.localizedDescription
        }
    }

    func testAPIKey() async {
        guard !isTestingKey else { return }
        let candidate = pendingAPIKey.trimmingCharacters(in: .whitespacesAndNewlines)
        let apiKey: String?
        do { apiKey = candidate.isEmpty ? try keyStore.read() : candidate }
        catch {
            keyStatus = error.localizedDescription
            return
        }
        guard let apiKey, !apiKey.isEmpty else {
            keyStatus = "Aucune clé à tester."
            return
        }

        isTestingKey = true
        defer { isTestingKey = false }
        do {
            let models = try await client.models(apiKey: apiKey)
            keyStatus = "Clé valide · \(models.count) modèle(s) accessible(s)."
        } catch is CancellationError {
            keyStatus = "Test annulé."
        } catch {
            keyStatus = error.localizedDescription
        }
    }

    private func load() {
        let known = Self.knownEngines
        let enabled = preferences.enabledEngineIDs() ?? Set(known.map(\.id))
        engines = known.map {
            var value = $0
            value.isEnabled = enabled.contains(value.id)
            return value
        }
        defaultEngineID = preferences.defaultEngineID() ?? "apple.foundation-model.on-device"
        monthlyBudget = preferences.monthlyBudget()
        inputPrice = preferences.inputPrice()
        outputPrice = preferences.outputPrice()
        do {
            hasStoredAPIKey = try keyStore.containsKey()
            keyStatus = hasStoredAPIKey ? "Clé enregistrée dans le Trousseau." : "Aucune clé enregistrée"
        } catch {
            keyStatus = error.localizedDescription
        }
        repairDefaultEngineIfNeeded()
    }

    private func repairDefaultEngineIfNeeded() {
        guard !enabledAndAvailableEngines.contains(where: { $0.id == defaultEngineID }) else { return }
        defaultEngineID = enabledAndAvailableEngines.first?.id ?? ""
        preferences.saveDefaultEngineID(defaultEngineID.isEmpty ? nil : defaultEngineID)
    }

    private static let knownEngines = [
        EnginePreference(id: "mlx.local", name: "MLX local", detail: "Modèles installés sur ce Mac", isTechnicallyAvailable: true, isEnabled: true),
        EnginePreference(id: "apple.foundation-model.on-device", name: "Apple sur l’appareil", detail: "Apple Intelligence locale", isTechnicallyAvailable: true, isEnabled: true),
        EnginePreference(id: "apple.foundation-model.private-cloud-compute", name: "Apple cloud privé", detail: "Disponible selon macOS et l’appareil", isTechnicallyAvailable: false, isEnabled: true),
        EnginePreference(id: "mistral.api", name: "Mistral API", detail: "Cloud Mistral · nécessite une clé", isTechnicallyAvailable: true, isEnabled: true)
    ]
}
