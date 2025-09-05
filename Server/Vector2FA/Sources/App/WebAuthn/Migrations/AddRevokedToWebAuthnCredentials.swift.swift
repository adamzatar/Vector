//
//  AddRevokedToWebAuthnCredentials.swift
//  Vector2FA
//
//  Adds a soft-revoke flag to webauthn_credentials and creates
//  engine-appropriate indexes.
//
//  Indexes
//  -------
//  • All engines:
//      - idx_webauthn_credentials_account_revoked (account_id, revoked)
//  • Postgres only (better selectivity, used most often):
//      - idx_webauthn_credentials_cred_revoked    (credential_id) WHERE revoked = FALSE
//      - idx_webauthn_credentials_account_active  (account_id)    WHERE revoked = FALSE
//
//  Notes
//  -----
//  • We set DEFAULT FALSE and backfill (defensive for older engines).
//  • We guard raw SQL behind SQLKit and dialect checks.
//  • Revert drops indexes first, then the column.
//

import Fluent
import SQLKit
#if canImport(FluentPostgresDriver)
import FluentPostgresDriver
#endif

struct AddRevokedToWebAuthnCredentials: Migration {
    func prepare(on db: Database) -> EventLoopFuture<Void> {
        // 1) Add column with NOT NULL DEFAULT FALSE (portable via Fluent)
        let addColumn = db.schema("webauthn_credentials")
            .field("revoked", .bool, .required, .sql(.default(false)))
            .update()

        // 2) Backfill any NULLs defensively (older SQLite / edge cases)
        let backfillNulls: EventLoopFuture<Void> = {
            guard let sql = db as? SQLDatabase else {
                return db.eventLoop.makeSucceededVoidFuture()
            }
            return sql.raw("UPDATE webauthn_credentials SET revoked = FALSE WHERE revoked IS NULL").run()
        }()

        // 3) Indexes
        let addIndexes: EventLoopFuture<Void> = {
            guard let sql = db as? SQLDatabase else {
                return db.eventLoop.makeSucceededVoidFuture()
            }

            var statements: [SQLQueryString] = [
                // Generic composite index usable on all engines
                "CREATE INDEX IF NOT EXISTS idx_webauthn_credentials_account_revoked ON webauthn_credentials (account_id, revoked)"
            ]

            // Postgres-only partial indexes (more selective & faster in practice)
            #if canImport(FluentPostgresDriver)
            if sql.dialect.name.lowercased().contains("postgres") {
                statements.append(
                    "CREATE INDEX IF NOT EXISTS idx_webauthn_credentials_cred_revoked ON webauthn_credentials (credential_id) WHERE revoked = FALSE"
                )
                statements.append(
                    "CREATE INDEX IF NOT EXISTS idx_webauthn_credentials_account_active ON webauthn_credentials (account_id) WHERE revoked = FALSE"
                )
            }
            #endif

            return statements
                .map { sql.raw($0).run() }
                .flatten(on: db.eventLoop)
        }()

        // Chain: add column → backfill → indexes
        return addColumn.flatMap { backfillNulls }.flatMap { addIndexes }
    }

    func revert(on db: Database) -> EventLoopFuture<Void> {
        // Drop indexes first, then the column.
        let dropIndexes: EventLoopFuture<Void> = {
            guard let sql = db as? SQLDatabase else {
                return db.eventLoop.makeSucceededVoidFuture()
            }

            var statements: [SQLQueryString] = [
                "DROP INDEX IF EXISTS idx_webauthn_credentials_account_revoked"
            ]

            #if canImport(FluentPostgresDriver)
            if sql.dialect.name.lowercased().contains("postgres") {
                statements.append("DROP INDEX IF EXISTS idx_webauthn_credentials_cred_revoked")
                statements.append("DROP INDEX IF EXISTS idx_webauthn_credentials_account_active")
            }
            #endif

            return statements
                .map { sql.raw($0).run() }
                .flatten(on: db.eventLoop)
        }()

        let dropColumn = db.schema("webauthn_credentials")
            .deleteField("revoked")
            .update()

        return dropIndexes.flatMap { dropColumn }
    }
}
