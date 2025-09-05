//  Sources/App/WebAuthn/Migrations/CreateWebAuthnCredentials.swift
//  Vector2FA
//
//  webauthn_credentials
//  --------------------
//  Stores an account’s passkey (WebAuthn) credential metadata:
//   • credential_id (raw binary; UNIQUE)
//   • public_key_cose (raw COSE_Key bytes; store verbatim)
//   • alg (COSE alg; e.g., -7 for ES256)
//   • aaguid (optional)
//   • sign_count (monotonic counter for clone detection)
//   • transports (CSV string for now; can up-migrate to JSON/JSONB later)
//   • label (user-visible device name; unique per account for UX sanity)
//   • last_used_at (nullable)
//   • created_at (nullable; model’s @Timestamp writes it)
//
//  Notes
//  -----
//  • No DB-specific defaults so it works on both Postgres and SQLite.
//  • Keep credential_id UNIQUE to prevent duplicate registrations.
//  • (account_id, label) UNIQUE avoids confusing duplicate labels.
//  • If you want additional indexes, add a dedicated SQL migration later.
//
//  Register in Application/Migrations+App.swift:
//      app.migrations.add(CreateWebAuthnCredentials())
//

import Fluent

struct CreateWebAuthnCredentials: Migration {
    func prepare(on db: Database) -> EventLoopFuture<Void> {
        db.schema("webauthn_credentials")
            .id() // UUID primary key "id"

            // Foreign key → accounts(id)
            .field("account_id", .uuid, .required,
                   .references("accounts", "id", onDelete: .cascade))

            // Raw credentialId bytes (wire uses base64url; at-rest is binary)
            .field("credential_id", .data, .required)

            // Raw COSE_Key as received (store verbatim; safer & future-proof)
            .field("public_key_cose", .data, .required)

            // COSE alg identifier (e.g., -7 == ES256)
            .field("alg", .int, .required)

            // Authenticator AAGUID (some platforms may omit)
            .field("aaguid", .uuid)

            // Signature counter (BIGINT-ish; Fluent .int64 → PG BIGINT / SQLite INTEGER)
            .field("sign_count", .int64, .required)

            // Transports hint (e.g., "internal,usb,nfc,ble")
            .field("transports", .string)

            // User-visible device label (e.g., "Adam’s MacBook Pro")
            .field("label", .string)

            // Last successful assertion time
            .field("last_used_at", .datetime)

            // Created timestamp (set by model with @Timestamp(on: .create))
            .field("created_at", .datetime)

            // Constraints
            .unique(on: "credential_id", name: "uq_webauthn_credentials_credential_id")
            .unique(on: "account_id", "label", name: "uq_webauthn_credentials_account_label")

            // Finalize schema
            .create()
    }

    func revert(on db: Database) -> EventLoopFuture<Void> {
        db.schema("webauthn_credentials").delete()
    }
}
