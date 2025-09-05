//
//  CreateAccount.swift
//  Vector2FA
//
//  Accounts table: one row per identity (email-first, optional user linkage).
//  NOTE: Fluent's SchemaBuilder has no `.index(...)` API. If you want DB indexes,
//  add a separate raw-SQL migration later (good for Postgres). For local SQLite,
//  skipping extra indexes is fine.
//

import Fluent

struct CreateAccount: Migration {
    func prepare(on db: Database) -> EventLoopFuture<Void> {
        db.schema("accounts")
            .id()                                      // UUID PK
            .field("email", .string, .required)        // unique (see .unique below)
            .field("passwordHash", .string)            // nullable: passwordless by default
            .field("isActive", .bool, .required)       // enforcement handled by app logic too
            .field("userID", .uuid, .references("users", "id", onDelete: .setNull))
            .field("createdAt", .datetime)
            .field("updatedAt", .datetime)
            .unique(on: "email", name: "uq_accounts_email")
            // (Indexes like `idx_accounts_userID` should be done via a raw-SQL migration.)
            .create()
    }

    func revert(on db: Database) -> EventLoopFuture<Void> {
        db.schema("accounts").delete()
    }
}
