import Foundation
import Observation
import PDFKit

public enum ImportedDocumentKind: String, Sendable, Equatable {
    case text = "Texte"
    case pdf = "PDF"
}

public struct ImportedDocument: Sendable, Equatable {
    public let name: String
    public let sourceURL: URL
    public let kind: ImportedDocumentKind
    public let byteCount: Int
    public let text: String

    public init(name: String, sourceURL: URL, kind: ImportedDocumentKind, byteCount: Int, text: String) {
        self.name = name
        self.sourceURL = sourceURL
        self.kind = kind
        self.byteCount = byteCount
        self.text = text
    }
}

public enum DocumentImportError: Error, LocalizedError, Sendable, Equatable {
    case unsupportedType
    case unreadable
    case unsupportedTextEncoding
    case emptyDocument
    case pdfWithoutText

    public var errorDescription: String? {
        switch self {
        case .unsupportedType: "Choisissez un fichier TXT ou PDF."
        case .unreadable: "Le fichier ne peut pas être lu."
        case .unsupportedTextEncoding: "Le texte n’est ni en UTF-8 ni dans un encodage Unicode reconnu."
        case .emptyDocument: "Le document texte est vide."
        case .pdfWithoutText: "Ce PDF ne contient aucun texte extractible. Il s’agit peut-être d’un scan nécessitant une reconnaissance optique (OCR)."
        }
    }
}

public struct DocumentTextExtractor: Sendable {
    public init() {}

    public func extract(from url: URL) throws -> ImportedDocument {
        let didAccess = url.startAccessingSecurityScopedResource()
        defer { if didAccess { url.stopAccessingSecurityScopedResource() } }
        guard let values = try? url.resourceValues(forKeys: [.fileSizeKey, .nameKey]),
              let data = try? Data(contentsOf: url) else {
            throw DocumentImportError.unreadable
        }
        let fileExtension = url.pathExtension.lowercased()
        let text: String
        let kind: ImportedDocumentKind
        switch fileExtension {
        case "txt", "text", "md":
            kind = .text
            guard let decoded = Self.decodeText(data) else { throw DocumentImportError.unsupportedTextEncoding }
            text = decoded
        case "pdf":
            kind = .pdf
            guard let document = PDFDocument(data: data) else { throw DocumentImportError.unreadable }
            guard let extracted = document.string else { throw DocumentImportError.pdfWithoutText }
            text = extracted
        default:
            throw DocumentImportError.unsupportedType
        }
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw kind == .pdf ? DocumentImportError.pdfWithoutText : DocumentImportError.emptyDocument
        }
        return ImportedDocument(
            name: values.name ?? url.lastPathComponent,
            sourceURL: url,
            kind: kind,
            byteCount: values.fileSize ?? data.count,
            text: text
        )
    }

    private static func decodeText(_ data: Data) -> String? {
        if let value = String(data: data, encoding: .utf8) { return value }
        if let value = String(data: data, encoding: .utf16) { return value }
        if let value = String(data: data, encoding: .utf16LittleEndian) { return value }
        return String(data: data, encoding: .utf16BigEndian)
    }
}

public struct DocumentModeEngine: Sendable {
    public let descriptor: EngineDescriptor
    public let executor: any PromptExecuting
    public let tokenizer: (any TextTokenizing)?

    public init(
        descriptor: EngineDescriptor,
        executor: any PromptExecuting,
        tokenizer: (any TextTokenizing)?
    ) {
        self.descriptor = descriptor
        self.executor = executor
        self.tokenizer = tokenizer
    }
}

public struct DocumentTokenBreakdown: Sendable, Equatable {
    public let document: TokenMeasurement
    public let question: TokenMeasurement
    public let template: TokenMeasurement
    public let completePrompt: TokenMeasurement
    public let outputReserve: Int
    public let contextWindow: TokenMeasurement

    public var occupied: Int { completePrompt.count + outputReserve }
    public var remaining: Int { max(0, contextWindow.count - occupied) }
    public var overflow: Int { max(0, occupied - contextWindow.count) }
    public var usageFraction: Double {
        guard contextWindow.count > 0 else { return 0 }
        return Double(occupied) / Double(contextWindow.count)
    }
}

@MainActor
@Observable
public final class DocumentModeStore {
    public var question = "D'après ce texte, dans quel délai l'administration doit-elle communiquer ces informations, et quelle sanction encourt-elle si la mention manque ?"
    public var usesAnchoring = false
    public var selectedEngineID: String
    public var maximumOutputTokens = 256
    public private(set) var document: ImportedDocument?
    public private(set) var breakdown: DocumentTokenBreakdown?
    public private(set) var execution: PromptExecution?
    public private(set) var streamingResponse = ""
    public private(set) var importError: String?
    public private(set) var analysisError: String?
    public private(set) var isAnalyzing = false
    public private(set) var isRunning = false
    public let engines: [EngineDescriptor]
    public let anchoringTechnique: PromptTechniqueDefinition?

    @ObservationIgnored private let configuredEngines: [DocumentModeEngine]
    @ObservationIgnored private var activeTask: Task<Void, Never>?

    public static func live() -> DocumentModeStore {
        let installed = MLXModelCatalog.installedModels()
        let values: [DocumentModeEngine] = installed.map {
            DocumentModeEngine(
                descriptor: $0.engineDescriptor,
                executor: MLXPromptExecutor(profile: $0),
                tokenizer: CachedMLXTextTokenizer(profile: $0)
            )
        } + [
            DocumentModeEngine(
                descriptor: AppleDiagnostic.status().engineDescriptor,
                executor: ApplePromptExecutor(),
                tokenizer: AppleTextTokenizer()
            )
        ]
        let technique = try? PromptTechniqueCatalogLoader().loadBundled().technique(id: "ancrage-document")
        return DocumentModeStore(engines: values, anchoringTechnique: technique)
    }

    public init(engines: [DocumentModeEngine], anchoringTechnique: PromptTechniqueDefinition?) {
        configuredEngines = engines
        self.engines = engines.map(\.descriptor)
        self.anchoringTechnique = anchoringTechnique
        selectedEngineID = engines.first?.descriptor.id ?? ""
    }

    public var selectedEngine: EngineDescriptor? { engines.first { $0.id == selectedEngineID } }
    public var sendsToThirdPartyCloud: Bool {
        guard let selectedEngine else { return false }
        if case .thirdPartyCloud = selectedEngine.dataDestination { return true }
        return false
    }
    public var assembledPrompt: String {
        guard let document else { return "" }
        if usesAnchoring, let template = anchoringTechnique?.gabarit {
            return template
                .replacingOccurrences(of: "{texte}", with: document.text)
                .replacingOccurrences(of: "{question}", with: question)
        }
        return "\(question)\n\nDocument :\n\(document.text)"
    }
    public var canRun: Bool {
        document != nil && !question.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && breakdown?.overflow == 0 && !isAnalyzing && !isRunning
            && configuredEngines.contains { $0.descriptor.id == selectedEngineID }
    }

    public func importDocument(from url: URL, extractor: DocumentTextExtractor = .init()) async {
        do {
            document = try extractor.extract(from: url)
            importError = nil
            execution = nil
            streamingResponse = ""
            await analyzeContext()
        } catch {
            document = nil
            breakdown = nil
            importError = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }

    public func setDocument(_ document: ImportedDocument) async {
        self.document = document
        importError = nil
        await analyzeContext()
    }

    public func setImportError(_ message: String) {
        importError = message
    }

    public func analyzeContext() async {
        guard !isAnalyzing,
              document != nil,
              let selected = configuredEngines.first(where: { $0.descriptor.id == selectedEngineID }) else { return }
        isAnalyzing = true
        defer { isAnalyzing = false }
        let templateText = usesAnchoring ? anchoringTemplateShell : "Document :"
        do {
            async let documentTokens = measurement(for: document?.text ?? "", tokenizer: selected.tokenizer)
            async let questionTokens = measurement(for: question, tokenizer: selected.tokenizer)
            async let templateTokens = measurement(for: templateText, tokenizer: selected.tokenizer)
            async let completeTokens = measurement(for: assembledPrompt, tokenizer: selected.tokenizer)
            breakdown = try await DocumentTokenBreakdown(
                document: documentTokens,
                question: questionTokens,
                template: templateTokens,
                completePrompt: completeTokens,
                outputReserve: maximumOutputTokens,
                contextWindow: selected.descriptor.contextWindow
            )
            analysisError = nil
        } catch {
            breakdown = nil
            analysisError = DiagnosticError.message(for: error)
        }
    }

    public func start(cloudConfirmed: Bool = false) {
        guard canRun, !sendsToThirdPartyCloud || cloudConfirmed else { return }
        activeTask = Task { [weak self] in await self?.run(cloudConfirmed: cloudConfirmed) }
    }

    public func run(cloudConfirmed: Bool = false) async {
        guard canRun,
              !sendsToThirdPartyCloud || cloudConfirmed,
              let selected = configuredEngines.first(where: { $0.descriptor.id == selectedEngineID }) else { return }
        isRunning = true
        execution = nil
        streamingResponse = ""
        defer { isRunning = false; activeTask = nil }
        do {
            let version = try PromptVersion(promptID: PromptID(rawValue: UUID()), revision: 1, content: assembledPrompt)
            execution = try await selected.executor.executeStreaming(
                prompt: version,
                settings: GenerationSettings(temperature: 0.2, maximumOutputTokens: maximumOutputTokens)
            ) { [weak self] response in self?.streamingResponse = response }
        } catch is CancellationError {
            analysisError = "Exécution annulée."
        } catch {
            analysisError = DiagnosticError.message(for: error)
        }
    }

    public func cancel() { activeTask?.cancel() }

    private var anchoringTemplateShell: String {
        guard let template = anchoringTechnique?.gabarit else { return "" }
        return template.replacingOccurrences(of: "{texte}", with: "").replacingOccurrences(of: "{question}", with: "")
    }

    private func measurement(for text: String, tokenizer: (any TextTokenizing)?) async throws -> TokenMeasurement {
        guard let tokenizer else {
            return TokenMeasurement(count: max(1, Int(ceil(Double(text.count) / 4))), accuracy: .estimated)
        }
        let report = await tokenizer.tokenize(text)
        switch report.outcome {
        case .success(let measurement, _): return measurement
        case .unavailable(let reason): throw DocumentModeError.tokenization(reason)
        }
    }
}

private enum DocumentModeError: Error, LocalizedError {
    case tokenization(String)
    var errorDescription: String? {
        switch self { case .tokenization(let reason): reason }
    }
}
