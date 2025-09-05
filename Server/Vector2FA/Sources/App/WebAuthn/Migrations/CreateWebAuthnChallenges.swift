//  Sources/App/WebAuthn/Migrations/CreateWebAuthnChallenges.swift
//  Vector2FA
//
//  webauthn_challenges
//  -------------------
//  Ephemeral storage for WebAuthn challenges issued by the RP.
//   • account_id (nullable): known during registration-by-account or
//     “directed” authentication; NULL for discoverable login flows.
//   • type: "registration" | "authentication" (string; validated in code)
//   • challenge: raw random bytes (wire uses base64url; at-rest is binary)
//   • origin: expected origin bound at issuance (e.g., https://app.vector2fa.com)
//   • rp_id: relying party ID bound at issuance (e.g., vector2fa.com)
//   • expires_at: absolute expiry (short TTL; e.g., 5 minutes)
//   • used: set TRUE on first successful consumption; prevents replay
//   • created_at: set by model via @Timestamp(on: .create)
//
//  Portability note
//  ----------------
//  We intentionally skip creating secondary indexes here because the
//  cross-driver `SchemaBuilder.index(...)` helpers aren’t available in all
//  Fluent versions. If you want DB indexes (recommended in prod), add a
//  follow-up raw SQL migration for Postgres.
//
//  Register in Application/Migrations+App.swift:
//      app.migrations.add(CreateWebAuthnChallenges())
//

import Foundation
import Fluent

struct CreateWebAuthnChallenges: Migration {
    func prepare(on db: Database) -> EventLoopFuture<Void> {
        db.schema("webauthn_challenges")
            .id() // UUID primary key "id"

            // Optional FK → accounts(id); NULL for discoverable flows.
            .field("account_id", .uuid, .references("accounts", "id", onDelete: .cascade))

            // Challenge kind: "registration" | "authentication" (validated in service/model)
            .field("type", .string, .required)

            // Raw challenge bytes (≈32 bytes)
            .field("challenge", .data, .required)

            // Origin bound at issuance (scheme/host/port)
            .field("origin", .string, .required)

            // RP ID bound at issuance (e.g., "vector2fa.com")
            .field("rp_id", .string, .required)

            // Absolute expiration
            .field("expires_at", .datetime, .required)

            // Replay guard
            .field("used", .bool, .required)

            // Created timestamp (app populates via @Timestamp(on: .create))
            .field("created_at", .datetime)

            .create()
    }

    func revert(on db: Database) -> EventLoopFuture<Void> {
        db.schema("webauthn_challenges").delete()
    }
}
