import Observation
import SwiftUI

@MainActor
@Observable
final class ProjectionModeStore {
    private(set) var isEnabled: Bool
    private let defaults: UserDefaults
    private let key: String

    init(defaults: UserDefaults = .standard, key: String = "presentation.projection-mode") {
        self.defaults = defaults
        self.key = key
        isEnabled = defaults.bool(forKey: key)
    }

    func setEnabled(_ enabled: Bool) {
        isEnabled = enabled
        defaults.set(enabled, forKey: key)
    }

    func toggle() { setEnabled(!isEnabled) }

    func effectiveDynamicTypeSize(current: DynamicTypeSize) -> DynamicTypeSize {
        isEnabled ? max(current, .xxLarge) : current
    }
}

private struct ProjectionModeEnvironmentKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    var projectionModeEnabled: Bool {
        get { self[ProjectionModeEnvironmentKey.self] }
        set { self[ProjectionModeEnvironmentKey.self] = newValue }
    }
}
