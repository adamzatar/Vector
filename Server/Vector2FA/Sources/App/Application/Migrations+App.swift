//  Sources/App/Application/Migrations+App.swift
//  Vector2FA
//
//  Purpose
//  -------
//  One place to register ALL database migrations that the application relies on.
//  This keeps `configure.swift` tidy and ensures both tests and the live server
//  use the same ordered set of schema changes.
//
//  Usage
//  -----
//  In `configure(_:)`, call:
//      registerMigrations(app)
//      if app.environment != .production { try await app.autoMigrate() }
//
//  Ordering
//  --------
//  The add order matters when foreign keys exist. We register tables from
//  “roots” to “leaves” to avoid FK issues, and only then add indexes:
//
//      users           (root entity for devices; optional parent of accounts)
//      accounts        (owns sessions, owns email_otps; has optional userID)
//      devices         (belongs to users)
//      sessions        (belongs to accounts)
//      challenges      (independent; used by device/push flows)
//      add_challenge_idempotency (alters challenges; must follow challenges)
//      totp_secrets    (belongs to users/accounts depending on your model)
//      email_otps      (belongs to accounts)
//      webauthn_*      (passkey credentials + ephemeral challenges)
//      ---- indexes AFTER all their target tables exist ----
//      add_db_indexes
//      add_webauthn_indexes
//

import Vapor
import Fluent
import Foundation

public func registerMigrations(_ app: Application) {
    // --- Core identity/auth tables (in FK-safe order) ---
    app.migrations.add(CreateUser())                // users
    app.migrations.add(CreateAccount())             // accounts (optional FK → users)
    app.migrations.add(CreateDevice())              // devices (FK → users)
    app.migrations.add(CreateSession())             // sessions (FK → accounts)
    // after CreateAccount (and before WebAuthn tables if you like)
    if app.environment != .production {
        app.migrations.add(SeedDevAccount())
    }

    // --- Challenge flows (push/email/totp) ---
    app.migrations.add(CreateChallenge())           // challenges (standalone)
    app.migrations.add(AddChallengeIdempotency())   // ALTER TABLE challenges
    app.migrations.add(CreateTOTPSecret())          // totp_secrets
    app.migrations.add(CreateEmailOTP())            // email_otps

    // --- WebAuthn (passkeys) ---
    app.migrations.add(CreateWebAuthnCredentials()) // FK → accounts
    app.migrations.add(AddRevokedToWebAuthnCredentials())
    app.migrations.add(CreateWebAuthnChallenges())  // ephemeral, FK → accounts (nullable)

    // --- Index packs (MUST be after all referenced tables exist) ---
    app.migrations.add(AddDBIndexes())              // touches accounts/email_otps/sessions/etc.
    app.migrations.add(AddWebAuthnIndexes())        // touches webauthn_* tables

    // Add future migrations below in FK-safe order, then their index packs.
}
