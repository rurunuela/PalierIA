#if DEBUG
import SwiftUI

/// Static data-only screens used to create the public technical documentation.
struct DocumentationDashboardPreview: View {
    var body: some View {
        NavigationSplitView {
            List(selection: .constant("diagnostic")) {
                Section("FOUNDATIONS") {
                    Label("Diagnostic", systemImage: "stethoscope")
                        .tag("diagnostic")
                    Label("Tokens", systemImage: "textformat.abc")
                        .tag("tokens")
                    Label("Context window", systemImage: "rectangle.3.group")
                        .tag("context")
                }

                Section("PROMPT LAB") {
                    Label("Prompt composer", systemImage: "square.and.pencil")
                    Label("A/B comparison", systemImage: "rectangle.split.2x1")
                }
            }
            .navigationTitle("Palier IA")
        } detail: {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    DocumentationScreenHeader(
                        title: "Your Mac at a glance",
                        subtitle: "Check the local capabilities before running an on-device model."
                    )

                    HStack(spacing: 16) {
                        DocumentationMetricCard(
                            title: "Apple Intelligence",
                            value: "Available",
                            systemImage: "apple.intelligence",
                            tint: .teal
                        )
                        DocumentationMetricCard(
                            title: "MLX runtime",
                            value: "Ready",
                            systemImage: "cpu",
                            tint: .indigo
                        )
                        DocumentationMetricCard(
                            title: "Memory",
                            value: "16 GB",
                            systemImage: "memorychip",
                            tint: .orange
                        )
                    }

                    GroupBox("Local-first workflow") {
                        Text("Prompts and answers stay on this Mac unless you explicitly select a cloud engine.")
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .padding(32)
                .frame(maxWidth: 960, alignment: .leading)
            }
            .navigationTitle("Diagnostic")
        }
        .frame(width: 1_180, height: 760)
    }
}

struct DocumentationPromptPreview: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            DocumentationScreenHeader(
                title: "Compose a prompt",
                subtitle: "Build an instruction from explicit, inspectable blocks."
            )

            HStack(alignment: .top, spacing: 20) {
                GroupBox("Instruction") {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Explain the difference between a token and a word.")
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Divider()
                        Label("French · concise · educational", systemImage: "slider.horizontal.3")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .padding(4)
                }

                GroupBox("Execution") {
                    VStack(alignment: .leading, spacing: 12) {
                        Label("Local MLX model", systemImage: "cpu")
                        Label("Temperature 0.4", systemImage: "thermometer.medium")
                        Button("Run preview", systemImage: "play.fill") {}
                            .buttonStyle(.borderedProminent)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(4)
                }
                .frame(width: 280)
            }

            GroupBox("Prepared prompt") {
                Text("You are a clear and friendly teacher. Explain the difference between a token and a word in French, using a short example.")
                    .font(.body.monospaced())
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(4)
            }
        }
        .padding(32)
        .frame(width: 1_180, height: 760, alignment: .topLeading)
    }
}

struct DocumentationMetricCard: View {
    let title: LocalizedStringKey
    let value: LocalizedStringKey
    let systemImage: String
    let tint: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Image(systemName: systemImage)
                .font(.title2)
                .foregroundStyle(tint)
            Text(value)
                .font(.title3.weight(.semibold))
            Text(title)
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, minHeight: 116, alignment: .leading)
        .padding()
        .background(tint.opacity(0.10), in: RoundedRectangle(cornerRadius: 16))
    }
}

struct DocumentationScreenHeader: View {
    let title: LocalizedStringKey
    let subtitle: LocalizedStringKey

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.largeTitle.bold())
            Text(subtitle)
                .font(.title3)
                .foregroundStyle(.secondary)
        }
    }
}

#Preview("Documentation dashboard") {
    DocumentationDashboardPreview()
}

#Preview("Documentation prompt composition") {
    DocumentationPromptPreview()
}
#endif
