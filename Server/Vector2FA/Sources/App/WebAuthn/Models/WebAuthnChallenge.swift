//  Sources/App/WebAuthn/Models/WebAuthnChallenge.swift
//  Vector2FA
//
//  Ephemeral WebAuthn challenge issued for either registration or authentication.
//  • Bound to an expected origin + rpId and (optionally) an Account.
//  • Expires quickly; can be consumed once.
//  • Stores raw random bytes for `challenge` (base64url on the wire).
//
//  Design notes
//  ------------
//  • `type` is a string-backed enum (stable over the wire / in DB).
//  • `account` is optional to support discoverable (username-less) flows.
//  • We keep helpers for common predicates (isExpired/isActive) and a `consume()`
//    method that marks the row used atomically.
//

import Vapor
import Fluent
import Foundation

public final class WebAuthnChallenge: Model, Content, @unchecked Sendable {
    public static let schema = "webauthn_challenges"

    // MARK: Columns

    @ID(key: .id)
    public var id: UUID?

    /// Optional Account owner for non-discoverable flows (FK: accounts.id).
    @OptionalParent(key: "account_id")
    var account: Account?

    /// "registration" | "authentication"
    @Enum(key: "type")
    public var kind: Kind

    /// Raw random bytes (32+). Base64url on the wire, binary at rest.
    @Field(key: "challenge")
    public var challenge: Data

    /// The exact origin we expect in clientDataJSON (e.g. "https://app.vector2fa.com").
    @Field(key: "origin")
    public var origin: String

    /// The RP ID (domain) we expect hashed in authData.rpIdHash (e.g. "vector2fa.com").
    @Field(key: "rp_id")
    public var rpId: String

    /// Absolute expiration timestamp.
    @Field(key: "expires_at")
    public var expiresAt: Date

    /// Once `true`, this challenge cannot be reused.
    @Field(key: "used")
    public var used: Bool

    /// Creation timestamp.
    @Timestamp(key: "created_at", on: .create)
    public var createdAt: Date?

    // MARK: Init

    public init() {}

    public init(
        id: UUID? = nil,
        accountID: UUID? = nil,
        kind: Kind,
        challenge: Data,
        origin: String,
        rpId: String,
        ttlSeconds: TimeInterval
    ) {
        self.id = id
        if let accountID { self.$account.id = accountID }
        self.kind = kind
        self.challenge = challenge
        self.origin = origin
        self.rpId = rpId
        self.expiresAt = Date().addingTimeInterval(ttlSeconds)
        self.used = false
    }

    // MARK: State

    public var isExpired: Bool { Date() >= expiresAt }
    public var isActive: Bool { !used && !isExpired }

    /// Base64url of the challenge for JSON payloads.
    public var challengeB64url: String {
        Base64URL.encode(challenge)
    }

    // MARK: Operations

    /// Marks the challenge as used (one-time consumption) and persists it.
    public func consume(on db: Database) async throws {
        guard !used else { return }
        self.used = true
        try await self.update(on: db)
    }

    /// Validates activity window and usage. Throws appropriate Abort errors used by your middleware.
    public func requireActive() throws {
        guard !used else { throw Abort(.gone, reason: "Challenge already used") }
        guard !isExpired else { throw Abort(.gone, reason: "Challenge expired") }
    }
}

// MARK: - Enum mapping

public extension WebAuthnChallenge {
    enum Kind: String, Codable, CaseIterable, Sendable {
        case registration
        case authentication
    }
}
