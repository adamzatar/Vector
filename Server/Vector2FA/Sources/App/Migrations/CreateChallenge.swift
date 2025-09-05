//
//  CreateChallenge.swift
//  Vector2FA
//
//  Schema for `challenges` table matching the `Challenge` model.
//

import Fluent

struct CreateChallenge: Migration {
    func prepare(on db: Database) -> EventLoopFuture<Void> {
        db.schema("challenges")
            .id() // UUID "id"
            // Relations
            .field("userID", .uuid, .required, .references("users", "id", onDelete: .cascade))
            .field("deviceID", .uuid, .references("devices", "id", onDelete: .setNull))
            // Data
            .field("nonce", .data, .required)
            .field("expiresAt", .datetime, .required)
            .field("used", .bool, .required, .sql(.default(false)))
            // Optional idempotency key (for client retry dedupe)
            .field("idempotencyKey", .string)
            // Constraints only (no .index(...))
            // NOTE: DBs allow multiple NULLs in UNIQUE; when key present, it must be unique per user.
            .unique(on: "userID", "idempotencyKey", name: "uq_challenges_user_key")
            .create()
    }

    func revert(on db: Database) -> EventLoopFuture<Void> {
        db.schema("challenges").delete()
    }
}
