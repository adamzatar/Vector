//
//  CreatePushAttempt.swift
//  Vector2FA
//

import Fluent

struct CreatePushAttempt: AsyncMigration {
    func prepare(on database: Database) async throws {
        try await database.schema("push_attempts")
            .id()
            .field("challengeID", .uuid, .references("challenges", "id"))
            .field("deviceID", .uuid, .required, .references("devices", "id"))
            .field("apnsID", .string)
            .field("status", .string)
            .field("errorReason", .string)
            .field("createdAt", .datetime)
            .create()
    }

    func revert(on database: Database) async throws {
        try await database.schema("push_attempts").delete()
    }
}
