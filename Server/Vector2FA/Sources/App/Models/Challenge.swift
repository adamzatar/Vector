//  Challenge.swift
//  Vector2FA
//
//  Represents a single authentication challenge.
//  - Belongs to a User; optionally tied to a Device that should approve it
//  - Carries a random nonce
//  - Expires after a TTL and can be marked "used" once approved
//  - Supports idempotent creation via `idempotencyKey`
//

import Vapor
import Fluent

public final class Challenge: Model, Content, @unchecked Sendable {
    public static let schema = "challenges"

    // MARK: - Fields

    @ID(key: .id) public var id: UUID?

    @Parent(key: "userID") var user: User

    /// The device expected to approve this challenge (optional for fallback flows).
    @OptionalParent(key: "deviceID") var device: Device?

    /// Random nonce to be signed by the device (DER-verified server-side).
    @Field(key: "nonce") var nonce: Data

    /// Absolute expiration timestamp.
    @Field(key: "expiresAt") var expiresAt: Date

    /// Whether this challenge has been consumed/approved.
    @Field(key: "used") var used: Bool

    /// Optional idempotency key to dedupe client retries on /auth/begin.
    @OptionalField(key: "idempotencyKey") var idempotencyKey: String?

    // MARK: - Init

    public init() {}

    /// Create a new challenge that expires after `ttl` seconds.
    public init(
        userID: UUID,
        deviceID: UUID?,
        nonce: Data,
        ttl: TimeInterval = 60,
        idempotencyKey: String? = nil
    ) {
        self.$user.id = userID
        self.$device.id = deviceID
        self.nonce = nonce
        self.expiresAt = Date().addingTimeInterval(ttl)
        self.used = false
        self.idempotencyKey = idempotencyKey
    }

    // MARK: - Convenience

    /// True if now ≥ expiresAt.
    var isExpired: Bool { Date() >= expiresAt }

    /// Marks this challenge as used and persists the change.
    func markUsed(on db: Database) async throws {
        used = true
        try await self.update(on: db)
    }
}
