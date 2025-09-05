//
//  CreateEmailOTP.swift
//  Vector2FA
//
//  Ephemeral email OTPs tied to an Account.
//  NOTE: No `.index(...)` on SchemaBuilder. Add raw-SQL indexes later if needed.
//

import Fluent

struct CreateEmailOTP: Migration {
    func prepare(on db: Database) -> EventLoopFuture<Void> {
        db.schema("email_otps")
            .id()
            .field("accountID", .uuid, .required, .references("accounts", "id", onDelete: .cascade))
            .field("code", .string, .required)            // 6-digit string
            .field("expiresAt", .datetime, .required)
            .field("consumedAt", .datetime)
            .field("attempts", .int, .required)
            .field("ipAddress", .string)
            .field("userAgent", .string)
            .field("createdAt", .datetime)
            // For speedups add raw-SQL indexes later on (accountID, expiresAt).
            .create()
    }

    func revert(on db: Database) -> EventLoopFuture<Void> {
        db.schema("email_otps").delete()
    }
}
