//
//  Account.swift
//  Vector2FA
//
//  Represents a login identity (email + optional password).
//  - Distinct from `User` which is more of an app profile.
//  - Supports passwordless login via EmailOTP, or password-based login if hash is set.
//  - Linked 1:1 with User.
//
import Vapor
import Fluent

final class Account: Model, Content, @unchecked Sendable {
    static let schema = "accounts"

    // MARK: - Fields

    @ID(key: .id) var id: UUID?

    /// Email address = unique login identifier.
    @Field(key: "email") var email: String

    /// Optional password hash (bcrypt). Nil means passwordless-only account.
    @OptionalField(key: "passwordHash") var passwordHash: String?

    /// Whether this account is active (disabled = soft block).
    @Field(key: "isActive") var isActive: Bool

    /// Optional reference to a user profile (1:1).
    @OptionalParent(key: "userID") var user: User?

    /// Timestamps for auditing.
    @Timestamp(key: "createdAt", on: .create) var createdAt: Date?
    @Timestamp(key: "updatedAt", on: .update) var updatedAt: Date?

    // MARK: - Init

    init() {
        self.isActive = true
    }

    init(
        id: UUID? = nil,
        email: String,
        passwordHash: String? = nil,
        isActive: Bool = true,
        userID: UUID? = nil
    ) {
        self.id = id
        self.email = email.lowercased()
        self.passwordHash = passwordHash
        self.isActive = isActive
        self.$user.id = userID
    }

    // MARK: - Convenience

    /// Returns true if this account can use password auth (hash exists).
    var hasPassword: Bool { passwordHash != nil }
}
