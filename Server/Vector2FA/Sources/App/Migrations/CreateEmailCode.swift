//
//  CreateEmailCode.swift
//  Vector2FA
//
//  Migration to create the `email_codes` table.
//  Stores ephemeral login codes sent via email.
//

import Fluent

struct CreateEmailCode: Migration {
    func prepare(on db: Database) -> EventLoopFuture<Void> {
        db.schema("email_codes")
            .id()
            .field("email", .string, .required)
            .field("code", .string, .required)
            .field("expiresAt", .datetime, .required)
            .field("used", .bool, .required, .sql(.default(false)))
            // No non-unique indexes; add later via raw SQL if needed
            .create()
    }

    func revert(on db: Database) -> EventLoopFuture<Void> {
        db.schema("email_codes").delete()
    }
}
