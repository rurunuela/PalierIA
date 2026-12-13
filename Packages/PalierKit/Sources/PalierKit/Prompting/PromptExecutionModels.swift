import Foundation

public enum MetricQualification: String, Sendable, Equatable {
    case exact = "exacte"
    case measured = "mesurée"
    case estimated = "estimée"
    case notProvided = "non fournie"
    case notApplicable = "non applicable"
}

public struct PromptID: RawRepresentable, Sendable, Equatable, Hashable {
    public let rawValue: UUID

    public init(rawValue: UUID) {
        self.rawValue = rawValue
    }
}

public struct PromptVersionID: RawRepresentable, Sendable, Equatable, Hashable {
    public let rawValue: UUID

    public init(rawValue: UUID) {
        self.rawValue = rawValue
    }
}

public enum PromptValidationError: Error, Sendable, Equatable {
    case emptyContent
    case invalidRevision
    case selfParent
}

public struct PromptVersion: Sendable, Equatable, Identifiable {
    public let id: PromptVersionID
    public let promptID: PromptID
    public let parentVersionID: PromptVersionID?
    public let revision: Int
    public let content: String
    public let createdAt: Date

    public init(
        id: PromptVersionID = PromptVersionID(rawValue: UUID()),
        promptID: PromptID,
        parentVersionID: PromptVersionID? = nil,
        revision: Int,
        content: String,
        createdAt: Date = Date()
    ) throws {
        let normalizedContent = content.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalizedContent.isEmpty else { throw PromptValidationError.emptyContent }
        guard revision > 0 else { throw PromptValidationError.invalidRevision }
        guard parentVersionID != id else { throw PromptValidationError.selfParent }
        self.id = id
        self.promptID = promptID
        self.parentVersionID = parentVersionID
        self.revision = revision
        self.content = normalizedContent
        self.createdAt = createdAt
    }

    public func creatingVariant(
        id: PromptVersionID = PromptVersionID(rawValue: UUID()),
        content: String,
        createdAt: Date = Date()
    ) throws -> PromptVersion {
        try PromptVersion(
            id: id,
            promptID: promptID,
            parentVersionID: self.id,
            revision: revision + 1,
            content: content,
            createdAt: createdAt
        )
    }
}

public enum ReasoningLevel: Sendable, Equatable {
    case disabled
    case low
    case medium
    case high
}

public struct GenerationSettings: Sendable, Equatable {
    public let temperature: Double?
    public let topP: Double?
    public let maximumOutputTokens: Int?
    public let seed: Int?
    public let applyChatTemplate: Bool?
    public let reasoningLevel: ReasoningLevel?
    public let requestedFormat: EngineOutputFormat

    public init(
        temperature: Double? = nil,
        topP: Double? = nil,
        maximumOutputTokens: Int? = nil,
        seed: Int? = nil,
        applyChatTemplate: Bool? = nil,
        reasoningLevel: ReasoningLevel? = nil,
        requestedFormat: EngineOutputFormat = .plainText
    ) {
        self.temperature = temperature
        self.topP = topP
        self.maximumOutputTokens = maximumOutputTokens
        self.seed = seed
        self.applyChatTemplate = applyChatTemplate
        self.reasoningLevel = reasoningLevel
        self.requestedFormat = requestedFormat
    }

    public func withMaximumOutputTokens(_ value: Int) -> GenerationSettings {
        GenerationSettings(
            temperature: temperature,
            topP: topP,
            maximumOutputTokens: value,
            seed: seed,
            applyChatTemplate: applyChatTemplate,
            reasoningLevel: reasoningLevel,
            requestedFormat: requestedFormat
        )
    }
}

public enum OutputTokenBudget {
    public static func effectiveMaximum(
        requested: Int,
        contextWindow: Int,
        inputTokens: Int
    ) -> Int {
        guard requested > 0, contextWindow > 0 else { return 0 }
        let remainingContext = max(0, contextWindow - max(0, inputTokens))
        return min(requested, remainingContext)
    }
}

public struct ExecutionTokenUsage: Sendable, Equatable {
    public let input: TokenMeasurement
    public let output: TokenMeasurement?
    public let cachedInput: TokenMeasurement?
    public let reasoning: TokenMeasurement?

    public init(
        input: TokenMeasurement,
        output: TokenMeasurement? = nil,
        cachedInput: TokenMeasurement? = nil,
        reasoning: TokenMeasurement? = nil
    ) {
        self.input = input
        self.output = output
        self.cachedInput = cachedInput
        self.reasoning = reasoning
    }
}

public struct PromptInputDetails: Sendable, Equatable {
    public let userPrompt: String
    public let userTokens: TokenMeasurement
    public let completeInputTokens: TokenMeasurement?
    public let renderedInput: String?
    public let internalRepresentationNote: String?

    public init(
        userPrompt: String,
        userTokens: TokenMeasurement,
        completeInputTokens: TokenMeasurement? = nil,
        renderedInput: String? = nil,
        internalRepresentationNote: String? = nil
    ) {
        self.userPrompt = userPrompt
        self.userTokens = userTokens
        self.completeInputTokens = completeInputTokens
        self.renderedInput = renderedInput
        self.internalRepresentationNote = internalRepresentationNote
    }

    public var templateTokens: Int? {
        guard let completeInputTokens else { return nil }
        return max(0, completeInputTokens.count - userTokens.count)
    }

    public var preparedSegments: [PreparedPromptSegment] {
        guard let renderedInput else { return [] }
        return PreparedPromptSegmenter.segments(in: renderedInput, userPrompt: userPrompt)
    }
}

public enum PreparedPromptSegmentKind: String, Sendable, Equatable {
    case system
    case user
    case template
    case generation
}

public struct PreparedPromptSegment: Sendable, Equatable, Identifiable {
    public let id: Int
    public let kind: PreparedPromptSegmentKind
    public let text: String

    public init(id: Int, kind: PreparedPromptSegmentKind, text: String) {
        self.id = id
        self.kind = kind
        self.text = text
    }
}

public enum PreparedPromptSegmenter {
    private static let systemOpeningMarkers = ["[SYSTEM_PROMPT]", "<|system|>"]
    private static let systemClosingMarkers = ["[/SYSTEM_PROMPT]"]
    private static let generationMarkers = ["<|assistant|>", "[ASSISTANT]"]
    private static let templateMarkers = [
        "[INST]", "[/INST]", "<s>", "</s>", "<|begin_of_text|>",
        "<|end_of_text|>", "<|start_header_id|>", "<|end_header_id|>", "<|eot_id|>"
    ]

    public static func segments(in renderedInput: String, userPrompt: String) -> [PreparedPromptSegment] {
        guard !renderedInput.isEmpty else { return [] }
        let userRange = userPrompt.isEmpty ? nil : renderedInput.range(of: userPrompt)
        var cursor = renderedInput.startIndex
        var isInsideSystem = false
        var values: [(PreparedPromptSegmentKind, String)] = []

        while cursor < renderedInput.endIndex {
            if let userRange, cursor == userRange.lowerBound {
                append((.user, String(renderedInput[userRange])), to: &values)
                cursor = userRange.upperBound
                continue
            }

            if let marker = marker(at: cursor, in: renderedInput) {
                let kind: PreparedPromptSegmentKind = generationMarkers.contains(marker) ? .generation : .template
                append((kind, marker), to: &values)
                if systemOpeningMarkers.contains(marker) { isInsideSystem = true }
                if systemClosingMarkers.contains(marker) { isInsideSystem = false }
                cursor = renderedInput.index(cursor, offsetBy: marker.count)
                continue
            }

            let nextBoundary = nextBoundary(after: cursor, in: renderedInput, userRange: userRange)
            let text = String(renderedInput[cursor..<nextBoundary])
            append((isInsideSystem ? .system : .template, text), to: &values)
            cursor = nextBoundary
        }

        return values.enumerated().map { index, value in
            PreparedPromptSegment(id: index, kind: value.0, text: value.1)
        }
    }

    private static var allMarkers: [String] {
        (systemOpeningMarkers + systemClosingMarkers + generationMarkers + templateMarkers)
            .sorted { $0.count > $1.count }
    }

    private static func marker(at index: String.Index, in text: String) -> String? {
        allMarkers.first { text[index...].hasPrefix($0) }
    }

    private static func nextBoundary(
        after index: String.Index,
        in text: String,
        userRange: Range<String.Index>?
    ) -> String.Index {
        var nearest = text.endIndex
        if let userRange, userRange.lowerBound > index {
            nearest = userRange.lowerBound
        }
        for marker in allMarkers {
            if let range = text[index...].range(of: marker), range.lowerBound < nearest {
                nearest = range.lowerBound
            }
        }
        return nearest
    }

    private static func append(
        _ value: (PreparedPromptSegmentKind, String),
        to values: inout [(PreparedPromptSegmentKind, String)]
    ) {
        guard !value.1.isEmpty else { return }
        if let last = values.last, last.0 == value.0 {
            values[values.count - 1].1 += value.1
        } else {
            values.append(value)
        }
    }
}

public struct ReasoningContent: Sendable, Equatable {
    public let reasoning: String?
    public let answer: String

    public init(reasoning: String?, answer: String) {
        self.reasoning = reasoning
        self.answer = answer
    }

    public static func parse(_ text: String) -> ReasoningContent {
        for markers in [("<think>", "</think>"), ("<analysis>", "</analysis>")] {
            guard let opening = text.range(of: markers.0),
                  let closing = text.range(of: markers.1, range: opening.upperBound..<text.endIndex) else {
                continue
            }
            let reasoning = String(text[opening.upperBound..<closing.lowerBound])
                .trimmingCharacters(in: .whitespacesAndNewlines)
            var answer = text
            answer.removeSubrange(opening.lowerBound..<closing.upperBound)
            return ReasoningContent(
                reasoning: reasoning.isEmpty ? nil : reasoning,
                answer: answer.trimmingCharacters(in: .whitespacesAndNewlines)
            )
        }
        return ReasoningContent(reasoning: nil, answer: text)
    }
}

public struct ExecutionTiming: Sendable, Equatable {
    public let timeToFirstToken: Duration?
    public let generation: Duration
    public let loading: Duration?

    public init(
        timeToFirstToken: Duration? = nil,
        generation: Duration,
        loading: Duration? = nil
    ) {
        self.timeToFirstToken = timeToFirstToken
        self.generation = generation
        self.loading = loading
    }

    public var total: Duration {
        (loading ?? .zero) + generation
    }
}

public struct CloudExecutionMetrics: Sendable, Equatable {
    public let provider: String
    public let estimatedCost: Decimal?
    public let currencyCode: String?
    public let rateLimitHeaders: [String: String]
    public let retryAfter: String?
    public let includesNetworkTime: Bool

    public init(
        provider: String,
        estimatedCost: Decimal? = nil,
        currencyCode: String? = nil,
        rateLimitHeaders: [String: String] = [:],
        retryAfter: String? = nil,
        includesNetworkTime: Bool = true
    ) {
        self.provider = provider
        self.estimatedCost = estimatedCost
        self.currencyCode = currencyCode
        self.rateLimitHeaders = rateLimitHeaders
        self.retryAfter = retryAfter
        self.includesNetworkTime = includesNetworkTime
    }
}

public struct ExecutionResourceMetrics: Sendable, Equatable {
    public let memoryBeforeBytes: UInt64
    public let memoryAfterBytes: UInt64
    public let peakMemoryBytes: UInt64?
    public let thermalBefore: ThermalLevel
    public let thermalAfter: ThermalLevel

    public init(
        memoryBeforeBytes: UInt64,
        memoryAfterBytes: UInt64,
        peakMemoryBytes: UInt64? = nil,
        thermalBefore: ThermalLevel,
        thermalAfter: ThermalLevel
    ) {
        self.memoryBeforeBytes = memoryBeforeBytes
        self.memoryAfterBytes = memoryAfterBytes
        self.peakMemoryBytes = peakMemoryBytes
        self.thermalBefore = thermalBefore
        self.thermalAfter = thermalAfter
    }
}

public struct PromptExecution: Sendable, Equatable, Identifiable {
    public let id: UUID
    public let promptVersionID: PromptVersionID
    public let engine: EngineReference
    public let settings: GenerationSettings
    public let response: String
    public let tokens: ExecutionTokenUsage
    public let inputDetails: PromptInputDetails?
    public let timing: ExecutionTiming
    public let cloudMetrics: CloudExecutionMetrics?
    public let resourceMetrics: ExecutionResourceMetrics?
    public let executedAt: Date

    public var reachedOutputLimit: Bool {
        guard let limit = settings.maximumOutputTokens,
              limit > 0,
              let output = tokens.output else { return false }
        return output.count >= limit
    }

    public init(
        id: UUID = UUID(),
        promptVersionID: PromptVersionID,
        engine: EngineReference,
        settings: GenerationSettings,
        response: String,
        tokens: ExecutionTokenUsage,
        inputDetails: PromptInputDetails? = nil,
        timing: ExecutionTiming,
        cloudMetrics: CloudExecutionMetrics? = nil,
        resourceMetrics: ExecutionResourceMetrics? = nil,
        executedAt: Date = Date()
    ) throws {
        let normalizedResponse = response.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalizedResponse.isEmpty else { throw DiagnosticError.emptyResponse }
        self.id = id
        self.promptVersionID = promptVersionID
        self.engine = engine
        self.settings = settings
        self.response = normalizedResponse
        self.tokens = tokens
        self.inputDetails = inputDetails
        self.timing = timing
        self.cloudMetrics = cloudMetrics
        self.resourceMetrics = resourceMetrics
        self.executedAt = executedAt
    }

    public init(
        id: UUID = UUID(),
        promptVersionID: PromptVersionID,
        engine: EngineReference,
        settings: GenerationSettings,
        diagnosticResult: DiagnosticResult,
        inputDetails: PromptInputDetails? = nil,
        resourceMetrics: ExecutionResourceMetrics? = nil,
        executedAt: Date = Date()
    ) throws {
        try self.init(
            id: id,
            promptVersionID: promptVersionID,
            engine: engine,
            settings: settings,
            response: diagnosticResult.response,
            tokens: ExecutionTokenUsage(
                input: diagnosticResult.promptTokens,
                output: diagnosticResult.generatedTokens
            ),
            inputDetails: inputDetails,
            timing: ExecutionTiming(
                timeToFirstToken: diagnosticResult.timeToFirstToken,
                generation: diagnosticResult.duration,
                loading: diagnosticResult.loadingDuration
            ),
            resourceMetrics: resourceMetrics,
            executedAt: executedAt
        )
    }
}
