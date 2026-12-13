import Foundation
import HuggingFace
import MLXLMCommon
import OSLog
import Tokenizers

private let mlxDownloadLogger = Logger(subsystem: "fr.hubosoft.PalierIA", category: "MLXDownload")

struct HuggingFaceDownloader: MLXLMCommon.Downloader {
    let client: HubClient
    let expectedMetadata: MLXModelMetadata?
    let maximumDownloadAttempts: Int

    init(
        client: HubClient,
        expectedMetadata: MLXModelMetadata? = nil,
        maximumDownloadAttempts: Int = 3
    ) {
        self.client = client
        self.expectedMetadata = expectedMetadata
        self.maximumDownloadAttempts = max(1, maximumDownloadAttempts)
    }

    func download(
        id: String,
        revision: String?,
        matching patterns: [String],
        useLatest: Bool,
        progressHandler: @escaping @Sendable (Progress) -> Void
    ) async throws -> URL {
        guard let repository = Repo.ID(rawValue: id) else {
            throw DiagnosticError.operationFailed("L’identifiant du modèle MLX est invalide.")
        }
        let resolvedRevision = revision ?? "main"
        if !useLatest,
           let cached = try? await client.downloadSnapshot(
               of: repository,
               revision: resolvedRevision,
               matching: patterns,
               localFilesOnly: true
           ) {
            try Task.checkCancellation()
            do {
                try await verifyIntegrity(of: cached)
                return cached
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                // Never expose a corrupt or truncated weight file as an installed model.
                try? FileManager.default.removeItem(
                    at: cached.appending(path: "model.safetensors")
                )
            }
        }
        try Task.checkCancellation()
        let snapshot: URL
        if let expectedMetadata,
           expectedMetadata.weightFileSize != nil,
           client.cache != nil {
            snapshot = try await ChunkedModelWeightDownloader(
                client: client,
                expectedSize: expectedMetadata.weightFileSize!,
                maximumAttempts: maximumDownloadAttempts
            ).download(
                repository: repository,
                revision: resolvedRevision,
                progressHandler: progressHandler
            )
        } else {
            snapshot = try await DownloadRetryPolicy.run(
                maximumAttempts: maximumDownloadAttempts
            ) { attempt in
                if attempt > 1 {
                    progressHandler(Progress(totalUnitCount: 1))
                }
                return try await client.downloadSnapshot(
                    of: repository,
                    revision: resolvedRevision,
                    matching: patterns,
                    progressHandler: { @MainActor update in progressHandler(update) }
                )
            }
        }
        try await verifyIntegrity(of: snapshot)
        return snapshot
    }

    private func verifyIntegrity(of snapshot: URL) async throws {
        guard let expectedMetadata else { return }
        let cacheDirectory = client.cache?.cacheDirectory ?? DiagnosticConfiguration.mlxCacheDirectory
        try await Task.detached {
            try MLXModelMetadataReader.verifyDownloadedWeights(
                expected: expectedMetadata,
                snapshotDirectory: snapshot,
                cacheDirectory: cacheDirectory
            )
        }.value
    }
}

private struct ChunkedModelWeightDownloader: Sendable {
    let client: HubClient
    let expectedSize: Int64
    let maximumAttempts: Int

    func download(
        repository: Repo.ID,
        revision: String,
        progressHandler: @escaping @Sendable (Progress) -> Void
    ) async throws -> URL {
        mlxDownloadLogger.info(
            "Downloading MLX metadata for \(repository.description, privacy: .public) at revision \(revision, privacy: .public)"
        )
        let snapshot = try await client.downloadSnapshot(
            of: repository,
            revision: revision,
            matching: ["*.json", "*.txt", "*.tiktoken", "tokenizer.model"],
            progressHandler: nil
        )
        mlxDownloadLogger.info(
            "MLX metadata ready for \(repository.description, privacy: .public); starting weights"
        )
        let destination = snapshot.appending(path: "model.safetensors")
        let temporary = snapshot.appending(path: ".model.safetensors.partial")
        let manifest = snapshot.appending(path: ".model.safetensors.partial.json")
        let sourceURL = HubClient.defaultHost
            .appending(path: repository.description)
            .appending(path: "resolve")
            .appending(path: revision)
            .appending(path: "model.safetensors")
        let writer = try ChunkedFileWriter(
            destination: temporary,
            manifestURL: manifest,
            totalBytes: expectedSize,
            progressHandler: progressHandler
        )
        let resumedRangeCount = await writer.completedRangeCount
        mlxDownloadLogger.info(
            "Starting MLX weights download for \(repository.description, privacy: .public), \(expectedSize) bytes, \(resumedRangeCount) ranges already cached"
        )
        do {
            try await downloadRanges(from: sourceURL, writer: writer)
            try await writer.close()
        } catch {
            mlxDownloadLogger.error(
                "MLX weights download failed for \(repository.description, privacy: .public): \(error.localizedDescription, privacy: .public)"
            )
            await writer.closeIgnoringErrors()
            throw error
        }
        try Task.checkCancellation()
        if FileManager.default.fileExists(atPath: destination.path) {
            _ = try FileManager.default.replaceItemAt(destination, withItemAt: temporary)
        } else {
            try FileManager.default.moveItem(at: temporary, to: destination)
        }
        try? FileManager.default.removeItem(at: manifest)
        mlxDownloadLogger.info("Completed MLX weights download for \(repository.description, privacy: .public)")
        return snapshot
    }

    private func downloadRanges(from sourceURL: URL, writer: ChunkedFileWriter) async throws {
        let chunkSize = ChunkDownloadManifest.chunkSize
        var ranges: [Range<Int64>] = []
        var start: Int64 = 0
        while start < expectedSize {
            ranges.append(start ..< min(start + chunkSize, expectedSize))
            start += chunkSize
        }
        try await withThrowingTaskGroup(of: Void.self) { group in
            var nextIndex = 0
            var activeCount = 0
            while nextIndex < ranges.count && activeCount < 2 {
                let range = ranges[nextIndex]
                nextIndex += 1
                if await writer.requiresDownload(range) {
                    group.addTask { try await download(range, from: sourceURL, into: writer) }
                    activeCount += 1
                }
            }
            while try await group.next() != nil {
                activeCount -= 1
                while nextIndex < ranges.count {
                    let range = ranges[nextIndex]
                    nextIndex += 1
                    if await writer.requiresDownload(range) {
                        group.addTask { try await download(range, from: sourceURL, into: writer) }
                        activeCount += 1
                        break
                    }
                }
            }
        }
    }

    private func download(
        _ range: Range<Int64>,
        from sourceURL: URL,
        into writer: ChunkedFileWriter
    ) async throws {
        let rangeIndex = range.lowerBound / ChunkDownloadManifest.chunkSize
        mlxDownloadLogger.debug(
            "Downloading MLX range \(rangeIndex) (\(range.lowerBound)-\(range.upperBound - 1))"
        )
        let data: Data = try await DownloadRetryPolicy.run(
            maximumAttempts: maximumAttempts
        ) { attempt in
            if attempt > 1 {
                mlxDownloadLogger.warning("Retrying MLX range \(rangeIndex), attempt \(attempt)")
            }
            var request = URLRequest(url: sourceURL)
            request.timeoutInterval = 180
            request.setValue("bytes=\(range.lowerBound)-\(range.upperBound - 1)", forHTTPHeaderField: "Range")
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse,
                  http.statusCode == 206,
                  data.count == range.count else {
                mlxDownloadLogger.error(
                    "Invalid HTTP response for MLX range \(rangeIndex): status \((response as? HTTPURLResponse)?.statusCode ?? -1), bytes \(data.count)/\(range.count)"
                )
                throw URLError(.badServerResponse)
            }
            return data
        }
        try await writer.write(data, at: range.lowerBound)
        mlxDownloadLogger.debug("Completed MLX range \(rangeIndex), \(data.count) bytes")
    }
}

struct ChunkDownloadManifest: Codable, Sendable, Equatable {
    static let chunkSize: Int64 = 2 * 1_024 * 1_024

    let totalBytes: Int64
    let chunkSize: Int64
    var completedRangeIndexes: Set<Int64>

    func contains(_ range: Range<Int64>) -> Bool {
        range.lowerBound % chunkSize == 0
            && range.upperBound <= totalBytes
            && completedRangeIndexes.contains(range.lowerBound / chunkSize)
    }
}

actor ChunkedFileWriter {
    private let handle: FileHandle
    private let manifestURL: URL
    private let totalBytes: Int64
    private let progressHandler: @Sendable (Progress) -> Void
    private var manifest: ChunkDownloadManifest
    private var completedBytes: Int64

    var completedRangeCount: Int { manifest.completedRangeIndexes.count }

    init(
        destination: URL,
        manifestURL: URL,
        totalBytes: Int64,
        progressHandler: @escaping @Sendable (Progress) -> Void
    ) throws {
        try FileManager.default.createDirectory(
            at: destination.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        let existingManifest = try? JSONDecoder().decode(
            ChunkDownloadManifest.self,
            from: Data(contentsOf: manifestURL)
        )
        let canResume = existingManifest?.totalBytes == totalBytes
            && existingManifest?.chunkSize == ChunkDownloadManifest.chunkSize
            && FileManager.default.fileExists(atPath: destination.path)
        if !canResume {
            try? FileManager.default.removeItem(at: destination)
            try? FileManager.default.removeItem(at: manifestURL)
            FileManager.default.createFile(atPath: destination.path, contents: nil)
        }
        handle = try FileHandle(forWritingTo: destination)
        try handle.truncate(atOffset: UInt64(totalBytes))
        self.manifestURL = manifestURL
        self.totalBytes = totalBytes
        self.progressHandler = progressHandler
        manifest = canResume ? existingManifest! : ChunkDownloadManifest(
            totalBytes: totalBytes,
            chunkSize: ChunkDownloadManifest.chunkSize,
            completedRangeIndexes: []
        )
        completedBytes = manifest.completedRangeIndexes.reduce(into: 0) { result, index in
            let offset = index * ChunkDownloadManifest.chunkSize
            result += min(ChunkDownloadManifest.chunkSize, max(0, totalBytes - offset))
        }
        let update = Progress(totalUnitCount: totalBytes)
        update.completedUnitCount = min(completedBytes, totalBytes)
        progressHandler(update)
        let resumedBytes = completedBytes
        let expectedBytes = totalBytes
        let privatePath = destination.path
        mlxDownloadLogger.info(
            "Opened MLX partial file at \(privatePath, privacy: .private(mask: .hash)); resuming at \(resumedBytes)/\(expectedBytes) bytes"
        )
    }

    func requiresDownload(_ range: Range<Int64>) -> Bool {
        !manifest.contains(range)
    }

    func write(_ data: Data, at offset: Int64) throws {
        try handle.seek(toOffset: UInt64(offset))
        try handle.write(contentsOf: data)
        try handle.synchronize()
        let rangeIndex = offset / manifest.chunkSize
        guard manifest.completedRangeIndexes.insert(rangeIndex).inserted else { return }
        completedBytes += Int64(data.count)
        try persistManifest()
        let update = Progress(totalUnitCount: totalBytes)
        update.completedUnitCount = min(completedBytes, totalBytes)
        progressHandler(update)
    }

    func close() throws {
        try handle.synchronize()
        try handle.close()
    }

    func closeIgnoringErrors() {
        try? handle.close()
    }

    private func persistManifest() throws {
        let data = try JSONEncoder().encode(manifest)
        try data.write(to: manifestURL, options: .atomic)
    }
}

enum DownloadRetryPolicy {
    static func run<Value: Sendable>(
        maximumAttempts: Int,
        delay: Duration = .seconds(1),
        shouldRetry: @escaping @Sendable (any Error) -> Bool = isTransientNetworkError,
        operation: @escaping @Sendable (_ attempt: Int) async throws -> Value
    ) async throws -> Value {
        var attempt = 1
        while true {
            do {
                return try await operation(attempt)
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                guard attempt < max(1, maximumAttempts), shouldRetry(error) else {
                    throw error
                }
                attempt += 1
                if delay > .zero {
                    try await Task.sleep(for: delay)
                }
            }
        }
    }

    static func isTransientNetworkError(_ error: any Error) -> Bool {
        let value = error as NSError
        if value.domain == NSURLErrorDomain,
           transientCodes.contains(URLError.Code(rawValue: value.code)) {
            return true
        }
        if let underlying = value.userInfo[NSUnderlyingErrorKey] as? any Error,
           isTransientNetworkError(underlying) {
            return true
        }
        if let underlying = value.userInfo[NSMultipleUnderlyingErrorsKey] as? [any Error] {
            return underlying.contains(where: isTransientNetworkError)
        }
        return false
    }

    private static let transientCodes: Set<URLError.Code> = [
        .timedOut,
        .cannotFindHost,
        .cannotConnectToHost,
        .dnsLookupFailed,
        .networkConnectionLost,
        .notConnectedToInternet,
        .badServerResponse,
        .resourceUnavailable,
        .internationalRoamingOff,
        .callIsActive,
        .dataNotAllowed
    ]
}

enum MLXModelDownloadIntegration {
    static func download(
        profile: MLXModelProfile,
        cacheDirectory: URL,
        progressHandler: @escaping @Sendable (Progress) -> Void = { _ in }
    ) async throws -> URL {
        let client = HubClient(
            host: HubClient.defaultHost,
            bearerToken: nil,
            cache: HubCache(cacheDirectory: cacheDirectory)
        )
        return try await HuggingFaceDownloader(
            client: client,
            expectedMetadata: profile.metadata,
            maximumDownloadAttempts: 3
        ).download(
            id: profile.id,
            revision: profile.metadata.revision,
            matching: ["*.json", "*.jinja", "*.safetensors", "tokenizer.model"],
            useLatest: false,
            progressHandler: progressHandler
        )
    }
}

struct HuggingFaceTokenizerLoader: MLXLMCommon.TokenizerLoader {
    func load(from directory: URL) async throws -> any MLXLMCommon.Tokenizer {
        let tokenizer = try await AutoTokenizer.from(modelFolder: directory)
        return HuggingFaceTokenizer(tokenizer: tokenizer)
    }
}

private struct HuggingFaceTokenizer: MLXLMCommon.Tokenizer {
    let tokenizer: any Tokenizers.Tokenizer

    func encode(text: String, addSpecialTokens: Bool) -> [Int] {
        tokenizer.encode(text: text, addSpecialTokens: addSpecialTokens)
    }

    func decode(tokenIds: [Int], skipSpecialTokens: Bool) -> String {
        tokenizer.decode(tokens: tokenIds, skipSpecialTokens: skipSpecialTokens)
    }

    func convertTokenToId(_ token: String) -> Int? {
        tokenizer.convertTokenToId(token)
    }

    func convertIdToToken(_ id: Int) -> String? {
        tokenizer.convertIdToToken(id)
    }

    var bosToken: String? { tokenizer.bosToken }
    var eosToken: String? { tokenizer.eosToken }
    var unknownToken: String? { tokenizer.unknownToken }

    func applyChatTemplate(
        messages: [[String: any Sendable]],
        tools: [[String: any Sendable]]?,
        additionalContext: [String: any Sendable]?
    ) throws -> [Int] {
        do {
            return try tokenizer.applyChatTemplate(
                messages: messages, tools: tools, additionalContext: additionalContext
            )
        } catch Tokenizers.TokenizerError.missingChatTemplate {
            throw MLXLMCommon.TokenizerError.missingChatTemplate
        }
    }
}
