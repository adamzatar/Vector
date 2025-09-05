//
//  User.swift
//  Vector2FA
//
//  Represents an end user in the 2FA system.
//  - Each user may own multiple devices (trusted or not).
//  - Each user may have TOTP secrets.
//  - We keep `status` so accounts can be disabled without deleting rows.
//

import Vapor
import Fluent

final class User: Model, Content, @unchecked Sendable {
    static let schema = "users"

    // MARK: - Fields

    @ID(key: .id) var id: UUID?

    /// Optional Apple user identifier (for Sign in with Apple, etc.)
    @Field(key: "appleUserID") var appleUserID: String?

    /// Optional username (future local login)
    @Field(key: "username") var username: String?

    /// Account status: "active", "disabled", "deleted"
    @Field(key: "status") var status: String

    @Timestamp(key: "createdAt", on: .create) var createdAt: Date?

    // MARK: - Relations

    @Children(for: \.$user) var devices: [Device]
    @Children(for: \.$user) var challenges: [Challenge]
    @Children(for: \.$user) var totpSecrets: [TOTPSecret]

    // MARK: - Init

    init() {
        self.status = "active"
    }

    init(id: UUID? = nil, appleUserID: String? = nil, username: String? = nil, status: String = "active") {
        self.id = id
        self.appleUserID = appleUserID
        self.username = username
        self.status = status
    }
}
