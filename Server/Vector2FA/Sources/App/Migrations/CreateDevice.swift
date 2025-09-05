//
//  CreateDevice.swift
//  Vector2FA
//
//  Schema for `devices` table matching `Device` model.
//

import Fluent

struct CreateDevice: Migration {
    func prepare(on db: Database) -> EventLoopFuture<Void> {
        db.schema("devices")
            .id() // UUID "id"
            .field("userID", .uuid, .required, .references("users", "id", onDelete: .cascade))
            .field("pubKeyDER", .data, .required)      // DER-encoded P256 public key
            .field("apnsToken", .string, .required)    // iOS device token
            .field("modelHash", .string, .required)
            .field("osHash", .string, .required)
            .field("trustLevel", .int, .required)      // 0/1 now; extensible
            .field("dcScore", .int, .required)
            .field("createdAt", .datetime)
            .field("lastSeenAt", .datetime)
            // Constraints only
            .unique(on: "apnsToken", name: "uq_devices_apnsToken")
            .create()
    }

    func revert(on db: Database) -> EventLoopFuture<Void> {
        db.schema("devices").delete()
    }
}
