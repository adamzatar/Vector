//  Sources/App/Migrations/SeedDevAccount.swift
//  Vector2FA
//
//  Seeds a development account for local testing of WebAuthn flows.
//  - Safe for production: NO-OP unless SEED_DEV_ACCOUNT=1 (or true/yes).
//  - Idempotent: ON CONFLICT(email) DO NOTHING.
//  - Portable: uses SQLKit with bound params, no DB-specific functions.
//  - Revert: deletes only the seeded account (by email).
//
//  ENV (optional):
//    SEED_DEV_ACCOUNT=1            // required to activate this migration
//    SEED_DEV_EMAIL=dev@example.com
//    SEED_DEV_ACCOUNT_ID=<uuid>    // optional; random UUID if omitted
//
//  Register in Migrations+App.swift (dev-only recommended):
//    if app.environment != .production { app.migrations.add(SeedDevAccount()) }

import Fluent
import SQLKit
import Foundation

struct SeedDevAccount: AsyncMigration {
    func prepare(on db: Database) async throws {
        guard shouldSeed else { return }
        guard let sql = db as? SQLDatabase else { return }

        let email = env("SEED_DEV_EMAIL") ?? "dev@example.com"
        let id = UUID(uuidString: env("SEED_DEV_ACCOUNT_ID") ?? "") ?? UUID()

        // Minimal column set for your schema: (id, email, isActive)
        // If you later require passwordHash or userID, extend the INSERT accordingly.
        try await sql.raw("""
            INSERT INTO accounts (id, email, "isActive")
            VALUES (\(bind: id.uuidString)::uuid, \(bind: email), TRUE)
            ON CONFLICT (email) DO NOTHING
            """
        ).run()
    }

    func revert(on db: Database) async throws {
        guard shouldSeed else { return }
        guard let sql = db as? SQLDatabase else { return }

        let email = env("SEED_DEV_EMAIL") ?? "dev@example.com"
        try await sql.raw("""
            DELETE FROM accounts
            WHERE email = \(bind: email)
            """
        ).run()
    }
}

// MARK: - Small helpers

private var shouldSeed: Bool {
    guard let raw = ProcessInfo.processInfo.environment["SEED_DEV_ACCOUNT"] else { return false }
    return ["1", "true", "yes", "y", "on"].contains(raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased())
}

private func env(_ key: String) -> String? {
    ProcessInfo.processInfo.environment[key]
}
