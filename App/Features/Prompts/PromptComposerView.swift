import AppKit
import PalierKit
import SwiftUI
import UniformTypeIdentifiers

struct PromptComposerView: View {
    @State private var store = PromptComposerStore.live()
    @State private var importedPrefill: PromptComposerPrefill?
    @State private var isExportingAgent = false
    @State private var copyStatus: String?
    let prefill: PromptComposerPrefill?
    let consumePrefill: () -> Void

    init(prefill: PromptComposerPrefill? = nil, consumePrefill: @escaping () -> Void = {}) {
        self.prefill = prefill
        self.consumePrefill = consumePrefill
        _importedPrefill = State(initialValue: prefill)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                header
                if let importedPrefill { prefillNotice(importedPrefill) }
                howItWorks
                ForEach(store.blocks) { block in blockCard(block) }
                preview
                metrics
                agentExport
            }
            .padding(28)
            .frame(maxWidth: 1050)
            .frame(maxWidth: .infinity)
        }
        .background(.quaternary.opacity(0.3))
        .navigationTitle("Composer")
        .task(id: store.revision) {
            try? await Task.sleep(for: .milliseconds(500))
            guard !Task.isCancelled else { return }
            await store.refreshTokenCounts()
        }
        .task(id: prefill?.id) {
            guard let prefill else { return }
            store.apply(prefill)
            importedPrefill = prefill
            consumePrefill()
        }
        .fileExporter(
            isPresented: $isExportingAgent,
            document: AgentMarkdownDocument(text: agentExportValue.fullMarkdown),
            contentType: .agentMarkdown,
            defaultFilename: "instructions-agent"
        ) { result in
            copyStatus = switch result {
            case .success: "Fichier Markdown exporté."
            case .failure(let error): "Export impossible : \(error.localizedDescription)"
            }
        }
    }

    private func prefillNotice(_ prefill: PromptComposerPrefill) -> some View {
        Label(
            "Le prompt analysé a été conservé dans Tâche et la suggestion a été ajoutée au bloc sélectionné.",
            systemImage: "arrow.down.doc"
        )
        .font(.callout)
        .foregroundStyle(.secondary)
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.teal.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("Composer un prompt par blocs", systemImage: "square.stack.3d.up")
                .font(.largeTitle.bold())
            Text("Construisez le texte qui sera envoyé au modèle en combinant des ingrédients explicites.")
                .foregroundStyle(.secondary)
            Picker("Tokenizer", selection: Binding(get: { store.selectedEngineID }, set: { store.selectedEngineID = $0 })) {
                ForEach(store.engines) { Text($0.name).tag($0.id) }
            }
            .frame(maxWidth: 420)
        }
    }

    private var howItWorks: some View {
        GroupBox("Comment utiliser le Composer ?") {
            VStack(alignment: .leading, spacing: 8) {
                Label("1. Renseignez chaque bloc utile : rôle, contexte, tâche, contraintes, format et exemples.", systemImage: "square.and.pencil")
                Label("2. Désactivez ou réordonnez les blocs selon votre besoin.", systemImage: "arrow.up.arrow.down")
                Label("3. Le « Prompt réellement assemblé » est exactement le texte produit par cet écran.", systemImage: "doc.text")
                Label("4. Le tokenizer choisi compte les tokens ; aucun modèle n’est exécuté ici.", systemImage: "number")
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, 8)
        }
    }

    private func blockCard(_ block: PromptComposerBlock) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Circle().fill(Color(hex: block.colorHex)).frame(width: 14, height: 14)
                Toggle(block.name, isOn: Binding(
                    get: { store.blocks.first(where: { $0.id == block.id })?.isEnabled ?? false },
                    set: { store.setEnabled($0, for: block.id) }
                )).font(.headline)
                Spacer()
                Button("Monter", systemImage: "arrow.up") { store.move(block.id, by: -1) }.labelStyle(.iconOnly)
                Button("Descendre", systemImage: "arrow.down") { store.move(block.id, by: 1) }.labelStyle(.iconOnly)
            }
            Text(block.question).font(.callout).foregroundStyle(.secondary)
            TextEditor(text: Binding(
                get: { store.blocks.first(where: { $0.id == block.id })?.text ?? "" },
                set: { store.updateText($0, for: block.id) }
            ))
            .font(.body.monospaced())
            .frame(minHeight: 86)
            .disabled(!block.isEnabled)
        }
        .padding(16)
        .background(.background, in: RoundedRectangle(cornerRadius: 14))
        .overlay(alignment: .leading) { Color(hex: block.colorHex).frame(width: 5).clipShape(.rect(cornerRadius: 3)) }
        .opacity(block.isEnabled ? 1 : 0.55)
    }

    private var preview: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("Prompt réellement assemblé", systemImage: "doc.text.magnifyingglass").font(.title2.bold())
            Text(store.assembledPrompt.isEmpty ? "Aucun bloc actif et renseigné." : store.assembledPrompt)
                .font(.body.monospaced()).textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading).padding(16)
                .background(.background, in: RoundedRectangle(cornerRadius: 12))
        }
    }

    @ViewBuilder private var metrics: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("Comptage exact", systemImage: "number").font(.title2.bold())
            if let summary = store.tokenSummary {
                ForEach(summary.blocks) { Text("\($0.name) : \($0.count) tokens") }
                Text("Séparateurs : \(summary.separatorCount) tokens")
                if summary.boundaryAdjustment != 0 {
                    Text("Ajustement aux frontières : \(summary.boundaryAdjustment.formatted(.number.sign(strategy: .always()))) token(s)")
                }
                Text("Total du prompt : \(summary.exactTotal) tokens").font(.headline)
                if let limit = store.selectedContextWindow, let remaining = store.remainingContext {
                    ProgressView(value: Double(summary.exactTotal), total: Double(limit))
                    Text("\(remaining) tokens restent dans la fenêtre de contexte de \(limit).")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Text("Le total complet fait foi : un tokenizer peut fusionner des caractères à la frontière de deux blocs.")
                    .font(.caption).foregroundStyle(.secondary)
            } else if let error = store.tokenizationError {
                Label(error, systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
            } else if store.isTokenizing { ProgressView("Comptage…") }
        }
        .padding(16).frame(maxWidth: .infinity, alignment: .leading)
        .background(.background, in: RoundedRectangle(cornerRadius: 14))
    }

    private var agentExport: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("Exporter en instructions d’agent", systemImage: "person.crop.square.badge.plus")
                .font(.title2.bold())
            Text("Les blocs stables deviennent les instructions de l’agent ; la tâche reste un message utilisateur séparé.")
                .foregroundStyle(.secondary)
            if let notice = agentExportValue.notice {
                Label(notice, systemImage: "exclamationmark.triangle")
                    .font(.callout).foregroundStyle(.orange)
            }
            HStack(alignment: .top, spacing: 14) {
                markdownPreview("Instructions stables", text: agentExportValue.instructionsMarkdown)
                markdownPreview("Message utilisateur", text: agentExportValue.userMessageMarkdown)
            }
            HStack {
                Button("Copier les instructions", systemImage: "doc.on.doc") {
                    copy(agentExportValue.instructionsMarkdown, confirmation: "Instructions copiées.")
                }
                Button("Copier le message", systemImage: "text.bubble") {
                    copy(agentExportValue.userMessage, confirmation: "Message utilisateur copié.")
                }
                Button("Exporter le fichier .md", systemImage: "square.and.arrow.up") {
                    isExportingAgent = true
                }
                Spacer()
                if let copyStatus { Text(copyStatus).font(.caption).foregroundStyle(.secondary) }
            }
            Label("Aucun contenu n’est envoyé automatiquement vers Le Chat ou un autre service.", systemImage: "lock.shield")
                .font(.caption).foregroundStyle(.secondary)
        }
        .padding(16)
        .background(.background, in: RoundedRectangle(cornerRadius: 14))
    }

    private var agentExportValue: AgentInstructionExport {
        AgentInstructionExporter().export(blocks: store.blocks)
    }

    private func markdownPreview(_ title: String, text: String) -> some View {
        GroupBox(title) {
            ScrollView {
                Text(text)
                    .font(.body.monospaced())
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, 6)
            }
            .frame(minHeight: 180, maxHeight: 280)
        }
        .frame(maxWidth: .infinity)
    }

    private func copy(_ text: String, confirmation: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        copyStatus = confirmation
    }
}

private struct AgentMarkdownDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.agentMarkdown] }
    let text: String

    init(text: String) { self.text = text }

    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents,
              let text = String(data: data, encoding: .utf8) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        self.text = text
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: Data(text.utf8))
    }
}

private extension UTType {
    static let agentMarkdown = UTType(filenameExtension: "md", conformingTo: .plainText) ?? .plainText
}

private extension Color {
    init(hex: String) {
        let value = UInt64(hex.trimmingCharacters(in: CharacterSet(charactersIn: "#")), radix: 16) ?? 0
        self.init(red: Double((value >> 16) & 255) / 255, green: Double((value >> 8) & 255) / 255, blue: Double(value & 255) / 255)
    }
}
