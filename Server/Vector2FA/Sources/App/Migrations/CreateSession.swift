//
//  CreateSession.swift
//  Vector2FA
//
//  Server-side sessions with opaque tokens.
//  NOTE: Token is unique. Add additional indexes via raw SQL if you want.
//

import Fluent

struct CreateSession: Migration {
    func prepare(on db: Database) -> EventLoopFuture<Void> {
        db.schema("sessions")
            .id()
            .field("accountID", .uuid, .required, .references("accounts", "id", onDelete: .cascade))
            .field("token", .string, .required)       // opaque bearer token
            .field("expiresAt", .datetime, .required) // absolute expiry
            .field("revoked", .bool, .required)       // matches Session.revoked
            .field("createdAt", .datetime)
            .unique(on: "token", name: "uq_sessions_token")
            // Extra composite index (accountID, expiresAt) can be added in a raw-SQL migration.
            .create()
    }

    func revert(on db: Database) -> EventLoopFuture<Void> {
        db.schema("sessions").delete()
    }
}
