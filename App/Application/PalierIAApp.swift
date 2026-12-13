import SwiftUI

@main
struct PalierIAApp: App {
    var body: some Scene {
        WindowGroup("Palier IA") {
            DiagnosticView()
        }
        .defaultSize(width: 1120, height: 840)

        Settings {
            SettingsView()
        }
    }
}
