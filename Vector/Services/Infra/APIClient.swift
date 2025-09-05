//
//  APIClient.swift
//  Vector
//
//  Thin, typed wrapper over URLSession for Vector2FA backend.
//  - Matches the integration spec you provided.
//  - Handles bearer auth, idempotency headers, JSON encoding/decoding,
//    and unified APIError decoding.
//  - Central place to tweak base URL & timeouts.
//

import Foundation

// MARK: - Models from the spec (duplicated here so this file is drop-in)
// If you already have these elsewhere, remove this block and import them.

struct SessionInfo: Decodable { let id: UUID; let expiresAt: Date }
struct AccountInfo: Decodable { let id: UUID; let email: String }

struct EmailStartRequest: Encodable { let email: String }
struct EmailStartResponse: Decodable { let status: String; let cooldownSeconds: Int }
struct EmailVerifyRequest: Encodable { let email: String; let code: String }
struct EmailVerifyResponse: Decodable { let token: String; let session: SessionInfo; let account: AccountInfo }

struct DeviceRegisterRequest: Encodable {
    let userID: UUID
    let apnsToken: String
    let pubKeyDER: String
    let modelHash: String
    let osHash: String
    let deviceCheckToken: String?
}
struct DeviceResponse: Decodable {
    let id: UUID, userID: UUID
    let apnsToken: String
    let trustLevel: Int
    let dcScore: Int?
    let createdAt: Date?
    let lastSeenAt: Date?
}

struct BeginAuthRequest: Encodable { let userID: UUID }
struct ChallengeStub: Decodable { let id: UUID; let userID: UUID; let deviceID: UUID; let expiresAt: Date }
struct ChallengeDetails: Decodable { let challengeID: UUID; let userID: UUID; let nonceB64: String }
struct ApproveRequest: Encodable { let challengeID: UUID; let deviceID: UUID; let signatureDER: String }
struct ChallengeStatusResponse: Decodable {
    enum State: String, Decodable { case pending, approved, expired }
    let state: State
}

struct TOTPSetupRequest: Encodable { let userID: UUID; let secretBase32: String }
struct TOTPVerifyRequest: Encodable { let userID: UUID; let code: String }
struct TOTPVerifyResponse: Decodable { let valid: Bool; let skew: Int? }

enum VaultItemType: String, Codable { case totp, password, note }
struct VaultItem: Decodable { let id: UUID; let type: VaultItemType; let issuer: String?; let account: String?; let createdAt: Date }
struct VaultListResponse: Decodable { let items: [VaultItem] }

struct APIError: Decodable, Error {
    let error: String
    let message: String
    let details: [String:String]?
    let requestId: String?
}

// MARK: - APIClient

public final class APIClient {
    public struct Config {
        public var baseURL: URL
        public var timeout: TimeInterval = 20
        public init(baseURL: URL, timeout: TimeInterval = 20) {
            self.baseURL = baseURL
            self.timeout = timeout
        }
    }

    public enum Auth {
        case none
        case bearer(token: String)
    }

    private let config: Config
    private let session: URLSession

    // Supply auth per-call (preferred) or set a default here if you want.
    public init(config: Config, session: URLSession? = nil) {
        self.config = config
        if let session { self.session = session }
        else {
            let conf = URLSessionConfiguration.ephemeral
            conf.timeoutIntervalForRequest = config.timeout
            conf.timeoutIntervalForResource = max(30, config.timeout)
            conf.waitsForConnectivity = true
            self.session = URLSession(configuration: conf)
        }
    }

    // MARK: - Helpers

    private let jsonEncoder: JSONEncoder = {
        let enc = JSONEncoder()
        enc.outputFormatting = [.withoutEscapingSlashes]
        return enc
    }()

    private let jsonDecoder: JSONDecoder = {
        let dec = JSONDecoder()
        // ISO-8601 Zulu
        dec.dateDecodingStrategy = .iso8601
        return dec
    }()

    private func buildRequest(
        method: String,
        path: String,
        queryItems: [URLQueryItem]? = nil,
        body: (any Encodable)? = nil,
        auth: Auth,
        idempotencyKey: String? = nil
    ) throws -> URLRequest {
        var url = config.baseURL
        // Ensure single slash joining
        let cleanPath = path.hasPrefix("/") ? String(path.dropFirst()) : path
        url.appendPathComponent(cleanPath, conformingTo: .url)

        if let queryItems, !queryItems.isEmpty {
            var comps = URLComponents(url: url, resolvingAgainstBaseURL: false)
            comps?.queryItems = queryItems
            url = comps?.url ?? url
        }

        var req = URLRequest(url: url)
        req.httpMethod = method
        req.setValue("application/json; charset=utf-8", forHTTPHeaderField: "Content-Type")
        req.setValue("application/json", forHTTPHeaderField: "Accept")

        switch auth {
        case .none: break
        case .bearer(let token):
            req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }

        if let idempotencyKey {
            // backend accepts "X-Idempotency-Key" or "Idempotency-Key" — send both for safety
            req.setValue(idempotencyKey, forHTTPHeaderField: "X-Idempotency-Key")
            req.setValue(idempotencyKey, forHTTPHeaderField: "Idempotency-Key")
        }

        if let body {
            req.httpBody = try jsonEncoder.encode(AnyEncodable(body))
        }
        return req
    }

    private func send<T: Decodable>(_ req: URLRequest, expecting: T.Type) async throws -> T {
        let (data, resp) = try await session.data(for: req)
        guard let http = resp as? HTTPURLResponse else {
            throw URLError(.badServerResponse)
        }

        // 2XX → decode
        if (200..<300).contains(http.statusCode) {
            if T.self == EmptyResponse.self {
                // swift complains otherwise; allow decoding into EmptyResponse
                return EmptyResponse() as! T
            }
            return try jsonDecoder.decode(T.self, from: data)
        }

        // Attempt to decode unified APIError; fall back to plain text
        if let apiError = try? jsonDecoder.decode(APIError.self, from: data) {
            throw apiError
        }
        let text = String(data: data, encoding: .utf8) ?? ""
        throw NSError(domain: "APIClient", code: http.statusCode, userInfo: [NSLocalizedDescriptionKey: text])
    }

    // Simple marker for 204/empty bodies
    public struct EmptyResponse: Decodable {}

    // AnyEncodable wrapper for dynamic Encodable
    private struct AnyEncodable: Encodable {
        private let encodeFunc: (Encoder) throws -> Void
        init(_ wrapped: Encodable) { self.encodeFunc = wrapped.encode }
        func encode(to encoder: Encoder) throws { try encodeFunc(encoder) }
    }
}

// MARK: - Endpoints

public extension APIClient {
    // Health
    func health() async throws -> String {
        // Returns plain text "ok" — decode as String via Data->String
        var req = try buildRequest(method: "GET", path: "/health", auth: .none)
        // Accept text for this one
        req.setValue("text/plain", forHTTPHeaderField: "Accept")
        let (data, resp) = try await session.data(for: req)
        guard let http = resp as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw URLError(.badServerResponse)
        }
        return String(data: data, encoding: .utf8) ?? "ok"
    }

    // MARK: Account / Sessions
    func startEmail(_ body: EmailStartRequest, idemKey: String?) async throws -> EmailStartResponse {
        let req = try buildRequest(method: "POST", path: "/auth/email/start", body: body, auth: .none, idempotencyKey: idemKey)
        return try await send(req, expecting: EmailStartResponse.self)
    }

    struct EmailVerifyResult: Decodable {
        let token: String
        let session: SessionInfo
        let account: AccountInfo
    }

    func verifyEmail(_ body: EmailVerifyRequest) async throws -> EmailVerifyResult {
        let req = try buildRequest(method: "POST", path: "/auth/email/verify", body: body, auth: .none)
        return try await send(req, expecting: EmailVerifyResult.self)
    }

    func logout(token: String) async throws {
        let req = try buildRequest(method: "POST", path: "/auth/logout", auth: .bearer(token: token))
        _ = try await send(req, expecting: EmptyResponse.self)
    }

    // MARK: Device
    func registerDevice(_ body: DeviceRegisterRequest, token: String, idemKey: String?) async throws -> DeviceResponse {
        let req = try buildRequest(method: "POST", path: "/device/register", body: body, auth: .bearer(token: token), idempotencyKey: idemKey)
        return try await send(req, expecting: DeviceResponse.self)
    }

    func listDevices(token: String) async throws -> [DeviceResponse] {
        let req = try buildRequest(method: "GET", path: "/devices", auth: .bearer(token: token))
        return try await send(req, expecting: [DeviceResponse].self)
    }

    func deleteDevice(id: UUID, token: String) async throws {
        let req = try buildRequest(method: "DELETE", path: "/devices/\(id.uuidString)", auth: .bearer(token: token))
        _ = try await send(req, expecting: EmptyResponse.self)
    }

    // MARK: Challenge (Push)
    func beginAuth(_ body: BeginAuthRequest, token: String, idemKey: String?) async throws -> ChallengeStub {
        let req = try buildRequest(method: "POST", path: "/auth/begin", body: body, auth: .bearer(token: token), idempotencyKey: idemKey)
        return try await send(req, expecting: ChallengeStub.self)
    }

    func getChallengeDetails(id: UUID) async throws -> ChallengeDetails {
        let req = try buildRequest(method: "GET", path: "/auth/challenge/\(id.uuidString)", auth: .none)
        return try await send(req, expecting: ChallengeDetails.self)
    }

    func approve(_ body: ApproveRequest) async throws {
        let req = try buildRequest(method: "POST", path: "/auth/approve", body: body, auth: .none)
        _ = try await send(req, expecting: EmptyResponse.self)
    }

    func getChallengeStatus(id: UUID) async throws -> ChallengeStatusResponse {
        let req = try buildRequest(method: "GET", path: "/auth/challenge/\(id.uuidString)/status", auth: .none)
        return try await send(req, expecting: ChallengeStatusResponse.self)
    }

    // MARK: TOTP
    func totpSetup(_ body: TOTPSetupRequest, token: String, idemKey: String?) async throws {
        let req = try buildRequest(method: "POST", path: "/totp/setup", body: body, auth: .bearer(token: token), idempotencyKey: idemKey)
        _ = try await send(req, expecting: EmptyResponse.self)
    }

    func totpVerify(_ body: TOTPVerifyRequest, token: String) async throws -> TOTPVerifyResponse {
        let req = try buildRequest(method: "POST", path: "/totp/verify", body: body, auth: .bearer(token: token))
        return try await send(req, expecting: TOTPVerifyResponse.self)
    }

    // MARK: Me / Profile
    struct MeResponse: Decodable { let account: AccountInfo; let devices: [DeviceResponse] }
    func me(token: String) async throws -> MeResponse {
        let req = try buildRequest(method: "GET", path: "/me", auth: .bearer(token: token))
        return try await send(req, expecting: MeResponse.self)
    }

    // MARK: Vault (optional sync)
    func listVaultItems(token: String) async throws -> VaultListResponse {
        let req = try buildRequest(method: "GET", path: "/vault/items", auth: .bearer(token: token))
        return try await send(req, expecting: VaultListResponse.self)
    }

    struct VaultCreateResponse: Decodable { let item: VaultItem }
    func createVaultItem<T: Encodable>(body: T, token: String) async throws -> VaultCreateResponse {
        let req = try buildRequest(method: "POST", path: "/vault/items", body: body, auth: .bearer(token: token))
        return try await send(req, expecting: VaultCreateResponse.self)
    }

    func deleteVaultItem(id: UUID, token: String) async throws {
        let req = try buildRequest(method: "DELETE", path: "/vault/items/\(id)", auth: .bearer(token: token))
        _ = try await send(req, expecting: EmptyResponse.self)
    }
}

// MARK: - Defaults & Convenience

public extension APIClient {
    static var devBaseURL: URL { URL(string: "http://localhost:8080")! }

    static func makeDev() -> APIClient {
        APIClient(config: .init(baseURL: devBaseURL))
    }
}
