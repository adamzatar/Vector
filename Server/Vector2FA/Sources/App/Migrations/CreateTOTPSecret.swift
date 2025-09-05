//
//  CreateTOTPSecret.swift
//  Vector2FA
//
//  Schema for `totp_secrets` table matching the `TOTPSecret` model.
//

import Fluent

struct CreateTOTPSecret: Migration {
    func prepare(on db: Database) -> EventLoopFuture<Void> {
        db.schema("totp_secrets")
            .id() // UUID primary key "id"
            .field("userID", .uuid, .required, .references("users", "id", onDelete: .cascade))
            .field("secretCiphertext", .data, .required) // ChaChaPoly-encrypted bytes
            .field("version", .int, .required)           // versioning for crypto agility
            .field("createdAt", .datetime)               // set on create
            // Keep the uniqueness constraint (supported). Remove raw indexes for now.
            .unique(on: "userID", name: "uq_totp_userID") // 1 secret per user (current design)
            .create()
    }

    func revert(on db: Database) -> EventLoopFuture<Void> {
        db.schema("totp_secrets").delete()
    }
}
