//
//  Session.swift
//  Vector2FA
//
//  Server-side session record.
//  - Belongs to an Account.
//  - Holds an opaque bearer `token` (server-generated).
//  - Expires at `expiresAt`; can be revoked via boolean `revoked`.
//  - Columns match CreateSession migration.
//

import Vapor
import Fluent
import CryptoKit
import Security

final class Session: Model, Content, @unchecked Sendable {
    static let schema = "sessions"

    // MARK: Columns

    @ID(key: .id) var id: UUID?

    @Parent(key: "accountID") var account: Account

    /// Opaque bearer token (unique, base64url). Do NOT expose DB id as the token.
    @Field(key: "token") var token: String

    /// Absolute expiration timestamp.
    @Field(key: "expiresAt") var expiresAt: Date

    /// True if the session was revoked (logout, admin kill, rotation, etc).
    @Field(key: "revoked") var revoked: Bool

    @Timestamp(key: "createdAt", on: .create) var createdAt: Date?

    // MARK: Init

    init() {}

    /// Create a new session that expires after `ttlSeconds` (default 30 days).
    convenience init(
        accountID: UUID,
        ttlSeconds: TimeInterval = 60 * 60 * 24 * 30
    ) {
        self.init()
        self.$account.id = accountID
        self.token = Session.generateToken()
        self.expiresAt = Date().addingTimeInterval(ttlSeconds)
        self.revoked = false
    }

    // MARK: Derived state

    var isExpired: Bool { Date() >= expiresAt }
    var isActive: Bool { !isExpired && !revoked }

    // MARK: Operations

    func revoke(on db: Database) async throws {
        self.revoked = true
        try await self.update(on: db)
    }

    // MARK: Token generation

    /// Generates a 256-bit random token and encodes as URL-safe Base64 without padding.
    static func generateToken() -> String {
        // 32 random bytes (256 bits)
        var rnd = [UInt8](repeating: 0, count: 32)
        let rc = SecRandomCopyBytes(kSecRandomDefault, rnd.count, &rnd)
        precondition(rc == errSecSuccess, "Secure RNG failed")
        let data = Data(rnd)

        // Hash to normalize and avoid leaking raw RNG; yields 32 bytes.
        let digest = SHA256.hash(data: data)
        return Self.base64url(Data(digest))
    }

    private static func base64url(_ data: Data) -> String {
        let b64 = data.base64EncodedString()
        // URL-safe, no padding
        return b64
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}
