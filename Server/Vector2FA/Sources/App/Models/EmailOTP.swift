//
//  EmailOTP.swift
//  Vector2FA
//
//  Time‑boxed one‑time code used for email-based sign-in.
//  - Belongs to an Account
//  - 6-digit numeric `code`
//  - Expires at `expiresAt`
//  - Can be consumed once (`consumedAt`)
//  - Tracks `attempts` to throttle brute force
//

import Vapor
import Fluent

final class EmailOTP: Model, Content, @unchecked Sendable {
    static let schema = "email_otps"

    // MARK: Columns

    @ID(key: .id) var id: UUID?

    /// The account this OTP belongs to.
    @Parent(key: "accountID") var account: Account

    /// 6-digit numeric string.
    @Field(key: "code") var code: String

    /// Absolute expiration timestamp.
    @Field(key: "expiresAt") var expiresAt: Date

    /// When set, this OTP has been consumed and is no longer valid.
    @OptionalField(key: "consumedAt") var consumedAt: Date?

    /// Number of verification attempts. Increment to rate-limit brute force.
    @Field(key: "attempts") var attempts: Int

    /// Optional metadata (for audit/abuse detection).
    @OptionalField(key: "ipAddress") var ipAddress: String?
    @OptionalField(key: "userAgent") var userAgent: String?

    @Timestamp(key: "createdAt", on: .create) var createdAt: Date?

    // MARK: Init

    init() {}

    /// Create a new OTP with default TTL (10 minutes).
    convenience init(accountID: UUID, ttlSeconds: TimeInterval = 10 * 60, ip: String? = nil, ua: String? = nil) {
        self.init()
        self.$account.id = accountID
        self.code = Self.generate6Digit()
        self.expiresAt = Date().addingTimeInterval(ttlSeconds)
        self.consumedAt = nil
        self.attempts = 0
        self.ipAddress = ip
        self.userAgent = ua
    }

    // MARK: Derived state

    var isExpired: Bool { Date() >= expiresAt }
    var isConsumed: Bool { consumedAt != nil }
    var isActive: Bool { !isExpired && !isConsumed }

    // MARK: Operations

    func markConsumed(on db: Database) async throws {
        self.consumedAt = Date()
        try await self.update(on: db)
    }

    /// Increments attempts and persists.
    func bumpAttempts(on db: Database) async throws {
        self.attempts &+= 1
        try await self.update(on: db)
    }

    // MARK: Code generation / policy

    /// Generates a 6‑digit numeric string (000000–999999).
    static func generate6Digit() -> String {
        let n = Int.random(in: 0..<1_000_000)
        return String(format: "%06d", n)
    }
}
