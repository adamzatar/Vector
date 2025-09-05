//
//  IndexesAndFKs.swift
//  Vector2FA
//
//  Adds helpful secondary indexes using raw SQL with proper identifier quoting
//  so it works on Postgres (case-folding) and SQLite (accepts quoted names).
//

import Fluent
import SQLKit

public struct IndexesAndFKs: AsyncMigration {
    public init() {}

    public func prepare(on db: Database) async throws {
        guard let sql = db as? SQLDatabase else { return }

        // Quote identifiers to preserve the mixed-case columns created by Fluent.
        let statements: [String] = [
            // devices
            #"CREATE INDEX IF NOT EXISTS ix_devices_userID ON "devices" ("userID");"#,

            // challenges
            #"CREATE INDEX IF NOT EXISTS ix_challenges_userID ON "challenges" ("userID");"#,
            #"CREATE INDEX IF NOT EXISTS ix_challenges_deviceID ON "challenges" ("deviceID");"#,
            #"CREATE INDEX IF NOT EXISTS ix_challenges_expiresAt ON "challenges" ("expiresAt");"#,

            // sessions
            #"CREATE INDEX IF NOT EXISTS ix_sessions_accountID ON "sessions" ("accountID");"#,
            #"CREATE INDEX IF NOT EXISTS ix_sessions_expiresAt ON "sessions" ("expiresAt");"#,

            // email_otps
            #"CREATE INDEX IF NOT EXISTS ix_email_otps_accountID ON "email_otps" ("accountID");"#,
            #"CREATE INDEX IF NOT EXISTS ix_email_otps_expiresAt ON "email_otps" ("expiresAt");"#
        ]

        for stmt in statements {
            try await sql.raw(SQLQueryString(stmt)).run()
            // equivalently: try await sql.raw(stmt).run()
        }
    }

    public func revert(on db: Database) async throws {
        guard let sql = db as? SQLDatabase else { return }

        // DROP INDEX IF EXISTS works on both Postgres and SQLite.
        let statements: [String] = [
            "DROP INDEX IF EXISTS ix_devices_userID;",
            "DROP INDEX IF EXISTS ix_challenges_userID;",
            "DROP INDEX IF EXISTS ix_challenges_deviceID;",
            "DROP INDEX IF EXISTS ix_challenges_expiresAt;",
            "DROP INDEX IF EXISTS ix_sessions_accountID;",
            "DROP INDEX IF EXISTS ix_sessions_expiresAt;",
            "DROP INDEX IF EXISTS ix_email_otps_accountID;",
            "DROP INDEX IF EXISTS ix_email_otps_expiresAt;"
        ]

        for stmt in statements {
            // best-effort on revert
            try? await sql.raw(SQLQueryString(stmt)).run()
            // equivalently: try? await sql.raw(stmt).run()
        }
    }
}
