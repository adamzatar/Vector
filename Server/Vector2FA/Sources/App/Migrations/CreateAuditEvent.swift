//
//  CreateAuditEvent.swift
//  Vector2FA
//

import Fluent

struct CreateAuditEvent: AsyncMigration {
    func prepare(on db: Database) async throws {
        try await db.schema("audit_events")
            .id()
            .field("accountID", .uuid, .references("accounts", "id", onDelete: .setNull))
            .field("deviceID", .uuid, .references("devices", "id", onDelete: .setNull))
            .field("eventType", .string, .required)
            .field("message", .string, .required)
            .field("createdAt", .datetime, .required)
            .create()
    }

    func revert(on db: Database) async throws {
        try await db.schema("audit_events").delete()
    }
}
