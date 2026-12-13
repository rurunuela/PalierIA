import AppKit
import Foundation
import PDFKit
import Testing
@testable import PalierKit

@Suite("Mode document")
@MainActor
struct DocumentModeTests {
    @Test("Un TXT UTF-8 est extrait sans altération")
    func extractsText() throws {
        let url = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString).appendingPathExtension("txt")
        let original = "Été — texte exact\nDeuxième ligne."
        try original.write(to: url, atomically: true, encoding: .utf8)
        defer { try? FileManager.default.removeItem(at: url) }

        let document = try DocumentTextExtractor().extract(from: url)
        #expect(document.text == original)
        #expect(document.kind == .text)
    }

    @Test("Un PDF texte restitue son contenu")
    func extractsPDFText() throws {
        let textView = NSTextView(frame: NSRect(x: 0, y: 0, width: 500, height: 300))
        textView.string = "Article test : contenu extractible."
        let data = textView.dataWithPDF(inside: textView.bounds)
        let url = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString).appendingPathExtension("pdf")
        try data.write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }

        let document = try DocumentTextExtractor().extract(from: url)
        #expect(document.text.contains("contenu extractible"))
        #expect(document.kind == .pdf)
    }

    @Test("Les documents vides et PDF sans texte sont refusés")
    func rejectsEmptyDocuments() throws {
        let textURL = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString).appendingPathExtension("txt")
        try "  \n".write(to: textURL, atomically: true, encoding: .utf8)
        defer { try? FileManager.default.removeItem(at: textURL) }
        #expect(throws: DocumentImportError.emptyDocument) {
            try DocumentTextExtractor().extract(from: textURL)
        }

        let pdfURL = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString).appendingPathExtension("pdf")
        try #require(PDFDocument().dataRepresentation()).write(to: pdfURL)
        defer { try? FileManager.default.removeItem(at: pdfURL) }
        #expect(throws: DocumentImportError.pdfWithoutText) {
            try DocumentTextExtractor().extract(from: pdfURL)
        }
    }

    @Test("Le budget distingue les composants et bloque tout dépassement")
    func detectsOverflow() async throws {
        let store = makeStore(context: 20)
        await store.setDocument(sampleDocument(text: String(repeating: "x", count: 30)))
        store.maximumOutputTokens = 10
        await store.analyzeContext()

        let budget = try #require(store.breakdown)
        #expect(budget.document.count == 30)
        #expect(budget.overflow > 0)
        #expect(!store.canRun)
    }

    @Test("Le gabarit d’ancrage peut être activé et retiré sans changer le document")
    func togglesAnchoring() async throws {
        let store = makeStore()
        let document = sampleDocument(text: "Le texte de référence.")
        await store.setDocument(document)
        let freePrompt = store.assembledPrompt
        store.usesAnchoring = true
        await store.analyzeContext()

        #expect(store.document == document)
        #expect(store.assembledPrompt != freePrompt)
        #expect(store.assembledPrompt.contains("Non précisé dans le document"))
        #expect(store.assembledPrompt.contains("Le texte de référence."))
    }

    @Test("Un moteur tiers n’est jamais appelé sans confirmation cloud")
    func cloudRequiresConfirmation() async {
        let recorder = DocumentExecutorRecorder()
        let store = makeStore(destination: .thirdPartyCloud(provider: "Test"), recorder: recorder)
        await store.setDocument(sampleDocument(text: "Document public."))

        await store.run(cloudConfirmed: false)
        #expect(await recorder.calls == 0)
        await store.run(cloudConfirmed: true)
        #expect(await recorder.calls == 1)
    }

    private func makeStore(
        context: Int = 4_096,
        destination: EngineDataDestination = .device,
        recorder: DocumentExecutorRecorder = .init()
    ) -> DocumentModeStore {
        let descriptor = EngineDescriptor(
            reference: .init(id: "document-test"),
            name: "Test",
            kind: destination == .device ? .mlxLocal : .thirdPartyCloud(provider: "Test"),
            state: .ready,
            contextWindow: .init(count: context, accuracy: .exact),
            dataDestination: destination,
            capabilities: .init(reasoning: false, images: false, structuredOutput: false),
            recommendedFormats: [.plainText]
        )
        let executor = DocumentTestExecutor(descriptor: descriptor, recorder: recorder)
        let technique = try? PromptTechniqueCatalogLoader().loadBundled().technique(id: "ancrage-document")
        return DocumentModeStore(
            engines: [.init(descriptor: descriptor, executor: executor, tokenizer: DocumentCharacterTokenizer())],
            anchoringTechnique: technique
        )
    }

    private func sampleDocument(text: String) -> ImportedDocument {
        .init(name: "source.txt", sourceURL: URL(filePath: "/tmp/source.txt"), kind: .text, byteCount: text.utf8.count, text: text)
    }
}

private struct DocumentCharacterTokenizer: TextTokenizing {
    let engine = EngineReference(id: "document-test")
    let engineName = "Test"
    func tokenize(_ text: String) async -> TokenizationReport {
        .init(
            engine: engine,
            engineName: engineName,
            characterCount: text.count,
            outcome: .success(measurement: .init(count: text.count, accuracy: .exact), pieces: nil)
        )
    }
}

private actor DocumentExecutorRecorder {
    private(set) var calls = 0
    func record() { calls += 1 }
}

private struct DocumentTestExecutor: PromptExecuting {
    let descriptor: EngineDescriptor
    let recorder: DocumentExecutorRecorder
    func execute(prompt: PromptVersion, settings: GenerationSettings) async throws -> PromptExecution {
        await recorder.record()
        throw CancellationError()
    }
}
