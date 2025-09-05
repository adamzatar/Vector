//  Sources/App/Migrations/CreateUser.swift
//  Vector2FA
//
//  Purpose
//  -------
//  Initial migration for the `users` table. This is the root identity entity
//  for device registrations. In a passwordless system like Vector2FA, users may
//  exist without an account record until they are paired with an email identity.
//
//  Notes
//  -----
//  - Keep this table minimal. Only attributes that are intrinsic to a "user"
//    (not account/email-specific) belong here.
//  - Application logic may evolve toward making `accounts` the primary identity;
//    in that case `users` can remain as a legacy / device anchor entity.
//

import Fluent

struct CreateUser: AsyncMigration {
    func prepare(on database: Database) async throws {
        try await database.schema("users")
            .id() // default UUID primary key "id"
            .field("appleUserID", .string)
            .field("username", .string, .sql(.default("guest")))
            .field("status", .string, .required) // e.g., "active", "disabled"
            .field("createdAt", .datetime)
            .field("updatedAt", .datetime)
            .unique(on: "appleUserID") // if Apple Sign In is used, enforce uniqueness
            .create()
    }

    func revert(on database: Database) async throws {
        try await database.schema("users").delete()
    }
}
