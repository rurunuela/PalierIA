import Foundation
import Security

protocol APIKeyStoring: Sendable {
    func containsKey() throws -> Bool
    func read() throws -> String?
    func save(_ apiKey: String) throws
    func delete() throws
}

enum APIKeyStoreError: Error, LocalizedError, Equatable {
    case unexpectedStatus(OSStatus)

    var errorDescription: String? {
        switch self {
        case let .unexpectedStatus(status):
            "Le Trousseau macOS a refusé l’opération (code \(status))."
        }
    }
}

final class KeychainAPIKeyStore: APIKeyStoring, @unchecked Sendable {
    static let shared = KeychainAPIKeyStore()

    private let service: String
    private let account: String
    private let lock = NSLock()
    private var hasLoadedValue = false
    private var cachedValue: String?

    init(
        service: String = "fr.hubosoft.PalierIA.mistral-api",
        account: String = "api-key"
    ) {
        self.service = service
        self.account = account
    }

    func containsKey() throws -> Bool {
        lock.lock()
        if hasLoadedValue {
            let result = cachedValue != nil
            lock.unlock()
            return result
        }
        lock.unlock()

        var query = baseQuery
        query[kSecReturnAttributes as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        let status = SecItemCopyMatching(query as CFDictionary, nil)
        if status == errSecItemNotFound { return false }
        guard status == errSecSuccess else { throw APIKeyStoreError.unexpectedStatus(status) }
        return true
    }

    func read() throws -> String? {
        lock.lock()
        if hasLoadedValue {
            let result = cachedValue
            lock.unlock()
            return result
        }
        lock.unlock()

        var query = baseQuery
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne

        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound {
            updateCache(nil)
            return nil
        }
        guard status == errSecSuccess else { throw APIKeyStoreError.unexpectedStatus(status) }
        guard let data = result as? Data else { return nil }
        let value = String(data: data, encoding: .utf8)
        updateCache(value)
        return value
    }

    func save(_ apiKey: String) throws {
        let data = Data(apiKey.utf8)
        let updateStatus = SecItemUpdate(
            baseQuery as CFDictionary,
            [kSecValueData as String: data] as CFDictionary
        )
        if updateStatus == errSecSuccess {
            updateCache(apiKey)
            return
        }
        guard updateStatus == errSecItemNotFound else {
            throw APIKeyStoreError.unexpectedStatus(updateStatus)
        }

        var item = baseQuery
        item[kSecValueData as String] = data
        item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        let addStatus = SecItemAdd(item as CFDictionary, nil)
        guard addStatus == errSecSuccess else { throw APIKeyStoreError.unexpectedStatus(addStatus) }
        updateCache(apiKey)
    }

    func delete() throws {
        let status = SecItemDelete(baseQuery as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw APIKeyStoreError.unexpectedStatus(status)
        }
        updateCache(nil)
    }

    private var baseQuery: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
    }

    private func updateCache(_ value: String?) {
        lock.lock()
        cachedValue = value
        hasLoadedValue = true
        lock.unlock()
    }
}

protocol MistralHTTPTransport: Sendable {
    func data(for request: URLRequest) async throws -> (Data, HTTPURLResponse)
}

struct URLSessionMistralHTTPTransport: MistralHTTPTransport {
    func data(for request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let response = response as? HTTPURLResponse else {
            throw MistralAPIError.invalidResponse
        }
        return (data, response)
    }
}

struct MistralRemoteModel: Decodable, Sendable, Equatable, Identifiable {
    let id: String
    let maxContextLength: Int?

    enum CodingKeys: String, CodingKey {
        case id
        case maxContextLength = "max_context_length"
    }
}

struct MistralEventResponse: Sendable {
    let response: HTTPURLResponse
    let lines: AsyncThrowingStream<String, Error>
}

protocol MistralEventTransport: Sendable {
    func eventLines(for request: URLRequest) async throws -> MistralEventResponse
}

struct URLSessionMistralEventTransport: MistralEventTransport {
    func eventLines(for request: URLRequest) async throws -> MistralEventResponse {
        let (bytes, response) = try await URLSession.shared.bytes(for: request)
        guard let httpResponse = response as? HTTPURLResponse else {
            throw MistralAPIError.invalidResponse
        }
        let lines = AsyncThrowingStream<String, Error> { continuation in
            let task = Task {
                do {
                    for try await line in bytes.lines {
                        try Task.checkCancellation()
                        continuation.yield(line)
                    }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
        return MistralEventResponse(response: httpResponse, lines: lines)
    }
}

enum MistralAPIError: Error, LocalizedError, Equatable {
    case invalidResponse
    case authentication
    case rateLimited(retryAfter: String?)
    case server(Int)
    case request(Int)
    case incompleteStream

    var errorDescription: String? {
        switch self {
        case .invalidResponse: "Réponse Mistral illisible."
        case .authentication: "Clé refusée par Mistral."
        case let .rateLimited(retryAfter):
            if let retryAfter { "Limite Mistral atteinte. Réessayez dans \(retryAfter) seconde(s)." }
            else { "Limite Mistral atteinte. Réessayez plus tard." }
        case let .server(code): "Service Mistral indisponible (HTTP \(code))."
        case let .request(code): "Requête Mistral refusée (HTTP \(code))."
        case .incompleteStream: "Le flux Mistral s’est terminé sans métriques d’usage complètes."
        }
    }
}

struct MistralAPIClient: Sendable {
    private struct ModelsResponse: Decodable { let data: [MistralRemoteModel] }

    private let transport: any MistralHTTPTransport
    private let baseURL: URL

    init(
        transport: any MistralHTTPTransport = URLSessionMistralHTTPTransport(),
        baseURL: URL = URL(string: "https://api.mistral.ai")!
    ) {
        self.transport = transport
        self.baseURL = baseURL
    }

    func models(apiKey: String) async throws -> [MistralRemoteModel] {
        let url = baseURL.appending(path: "v1/models")
        var request = URLRequest(url: url, timeoutInterval: 15)
        request.httpMethod = "GET"
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        let (data, response) = try await transport.data(for: request)

        switch response.statusCode {
        case 200..<300:
            do { return try JSONDecoder().decode(ModelsResponse.self, from: data).data }
            catch { throw MistralAPIError.invalidResponse }
        case 401, 403: throw MistralAPIError.authentication
        case 429: throw MistralAPIError.rateLimited(retryAfter: response.value(forHTTPHeaderField: "Retry-After"))
        case 500...599: throw MistralAPIError.server(response.statusCode)
        default: throw MistralAPIError.request(response.statusCode)
        }
    }
}
