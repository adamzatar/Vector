//
//  AddDBIndexes.swift
//  Vector2FA
//
//  Purpose
//  -------
//  Add secondary indexes that Fluent’s SchemaBuilder can’t express directly
//  (there’s no `.index(...)` builder API). We do this with raw SQL via SQLKit.
//
//  Why a separate migration?
//  -------------------------
//  - Keeps the “table shape” migrations simple & portable.
//  - Lets us be dialect-aware and use IF EXISTS/IF NOT EXISTS safely.
//  - Works for both Postgres and SQLite (names/quoting differ slightly).
//
//  Notes
//  -----
//  - If you run with Postgres (recommended), these create btree indexes.
//  - On SQLite, they create plain indexes. They’re no-ops if already present.
//  - Safe to run repeatedly: uses IF NOT EXISTS / IF EXISTS.
//

import Fluent
import SQLKit

struct AddDBIndexes: Migration {
    func prepare(on db: Database) -> EventLoopFuture<Void> {
        guard let sql = db as? SQLDatabase else {
            // Non-SQL databases (none in this project) — nothing to do.
            return db.eventLoop.makeSucceededFuture(())
        }

        // Dialect-aware quoting of identifiers
        // Postgres wants "CamelCase", SQLite is fine without quotes but accepts them too.
        let isPostgres = (sql.dialect.name == "postgresql")

        let stmts: [String] = {
            if isPostgres {
                return [
                    // accounts(userID)
                    #"CREATE INDEX IF NOT EXISTS idx_accounts_user_id ON accounts ("userID");"#,

                    // email_otps(accountID), email_otps(expiresAt)
                    #"CREATE INDEX IF NOT EXISTS idx_email_otps_account ON email_otps ("accountID");"#,
                    #"CREATE INDEX IF NOT EXISTS idx_email_otps_expires_at ON email_otps ("expiresAt");"#,

                    // sessions(accountID, expiresAt)
                    #"CREATE INDEX IF NOT EXISTS idx_sessions_account_expires ON sessions ("accountID","expiresAt");"#
                ]
            } else {
                // SQLite (or other SQL dialects that accept unquoted)
                return [
                    "CREATE INDEX IF NOT EXISTS idx_accounts_user_id ON accounts (userID);",
                    "CREATE INDEX IF NOT EXISTS idx_email_otps_account ON email_otps (accountID);",
                    "CREATE INDEX IF NOT EXISTS idx_email_otps_expires_at ON email_otps (expiresAt);",
                    "CREATE INDEX IF NOT EXISTS idx_sessions_account_expires ON sessions (accountID, expiresAt);"
                ]
            }
        }()

        return stmts
            .map { sql.raw(SQLQueryString($0)).run() }
            .flatten(on: db.eventLoop)
    }

    func revert(on db: Database) -> EventLoopFuture<Void> {
        guard let sql = db as? SQLDatabase else {
            return db.eventLoop.makeSucceededFuture(())
        }

        // DROP INDEX syntax differs wildly across vendors; Postgres needs only the index name,
        // SQLite uses the same (global) namespace for indices too, so simple drops are fine.
        let drops: [String] = [
            "DROP INDEX IF EXISTS idx_accounts_user_id;",
            "DROP INDEX IF EXISTS idx_email_otps_account;",
            "DROP INDEX IF EXISTS idx_email_otps_expires_at;",
            "DROP INDEX IF EXISTS idx_sessions_account_expires;"
        ]

        return drops
            .map { sql.raw(SQLQueryString($0)).run() }
            .flatten(on: db.eventLoop)
    }
}
