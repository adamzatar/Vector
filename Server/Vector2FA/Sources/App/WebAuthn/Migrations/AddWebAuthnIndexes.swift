//  Sources/App/WebAuthn/Migrations/AddWebAuthnIndexes.swift
//  Vector2FA
//
//  Adds production-grade indexes for WebAuthn tables using raw SQL.
//  - Portable: runs on Postgres & SQLite (skips dialect-specific bits as needed)
//  - Create AFTER tables exist (follows CreateWebAuthn* migrations)
//
//  Indexes created:
//    webauthn_credentials
//      • idx_webauthn_credentials_account_id   (account_id)
//
//    webauthn_challenges
//      • idx_webauthn_challenges_acct_type_exp (account_id, type, expires_at)
//      • idx_webauthn_challenges_used_exp      (used, expires_at)
//      • (Postgres only) partial index on active rows:
//          idx_webauthn_challenges_active      (expires_at) WHERE used = FALSE
//
//  Revert drops the same indexes (best-effort).
//

import Fluent
import SQLKit
#if canImport(PostgresKit)
import PostgresKit
#endif

struct AddWebAuthnIndexes: Migration {
    func prepare(on db: Database) -> EventLoopFuture<Void> {
        guard let sql = db as? SQLDatabase else {
            // If we somehow don't have SQL access, just no-op.
            return db.eventLoop.makeSucceededFuture(())
        }

        var statements: [SQLQueryString] = [
            // Credentials: list-by-account is common → index account_id
            "CREATE INDEX IF NOT EXISTS idx_webauthn_credentials_account_id ON webauthn_credentials (account_id)",

            // Challenges: housekeeping / lookups by account+type and expiry
            "CREATE INDEX IF NOT EXISTS idx_webauthn_challenges_acct_type_exp ON webauthn_challenges (account_id, type, expires_at)",

            // Challenges: global scans for cleanup (used/expired)
            "CREATE INDEX IF NOT EXISTS idx_webauthn_challenges_used_exp ON webauthn_challenges (used, expires_at)"
        ]

        // Postgres-only partial index for “active” challenges (used = false).
        #if canImport(PostgresKit)
        if db is PostgresDatabase {
            statements.append(
                "CREATE INDEX IF NOT EXISTS idx_webauthn_challenges_active ON webauthn_challenges (expires_at) WHERE used = FALSE"
            )
        }
        #endif

        return statements
            .map { sql.raw($0).run() }
            .flatten(on: db.eventLoop)
    }

    func revert(on db: Database) -> EventLoopFuture<Void> {
        guard let sql = db as? SQLDatabase else {
            return db.eventLoop.makeSucceededFuture(())
        }

        var drops: [SQLQueryString] = [
            "DROP INDEX IF EXISTS idx_webauthn_credentials_account_id",
            "DROP INDEX IF EXISTS idx_webauthn_challenges_acct_type_exp",
            "DROP INDEX IF EXISTS idx_webauthn_challenges_used_exp"
        ]

        #if canImport(PostgresKit)
        if db is PostgresDatabase {
            drops.append("DROP INDEX IF EXISTS idx_webauthn_challenges_active")
        }
        #endif

        return drops
            .map { sql.raw($0).run() }
            .flatten(on: db.eventLoop)
    }
}
