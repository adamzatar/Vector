import Fluent
import FluentSQL

/// Migration: ensure `challenges.expiresAt` is `TIMESTAMPTZ` on SQL backends (Postgres).
///
/// Background
/// - Early dev used SQLite `REAL` (epoch seconds) for `expiresAt`.
/// - Postgres should store an actual timestamp with time zone (`TIMESTAMPTZ`).
///
/// Behavior
/// - `prepare`: converts DOUBLE/NUMERIC epoch seconds -> `TIMESTAMPTZ` using `to_timestamp(...)`.
/// - `revert`: converts back to epoch seconds (`DOUBLE PRECISION`) using `EXTRACT(EPOCH FROM ...)`.
/// - Both directions are **best-effort**: if the column is already the desired type, the `ALTER` may
///   error; we deliberately swallow that via `try?` so the migration stays idempotent across dev runs.
///
/// Notes
/// - We gate on `FluentSQL.SQLDatabase` to avoid touching SQLite (or non-SQL drivers).
/// - We keep raw SQL minimal and standard for Postgres.
struct FixChallengesExpiresAtTimestamp: AsyncMigration {
    func prepare(on db: Database) async throws {
        guard let sql = db as? SQLDatabase else { return } // Only for SQL backends (e.g., Postgres)

        // Convert epoch seconds (DOUBLE) -> TIMESTAMPTZ.
        // If it's already TIMESTAMPTZ, Postgres will throw; that's fine (best-effort).
        try? await sql.raw(#"""
            ALTER TABLE "challenges"
            ALTER COLUMN "expiresAt" TYPE TIMESTAMPTZ
            USING to_timestamp("expiresAt");
            """#).run()
    }

    func revert(on db: Database) async throws {
        guard let sql = db as? SQLDatabase else { return }

        // Convert TIMESTAMPTZ -> epoch seconds (DOUBLE).
        // If it's already DOUBLE PRECISION, this will error; swallow to keep revert idempotent.
        try? await sql.raw(#"""
            ALTER TABLE "challenges"
            ALTER COLUMN "expiresAt" TYPE DOUBLE PRECISION
            USING EXTRACT(EPOCH FROM "expiresAt");
            """#).run()
    }
}
