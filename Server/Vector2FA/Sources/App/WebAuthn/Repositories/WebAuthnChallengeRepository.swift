//  Sources/App/WebAuthn/Repositories/WebAuthnChallengeRepository.swift
//  Vector2FA
//
//  Persistence abstraction for WebAuthn challenges (registration/authentication).
//  - Keeps higher-level services (PasskeyChallengeService) decoupled from Fluent.
//  - Centralizes "active" predicate (not used, not expired).
//  - Provides cleanup helpers for expired rows.
//
//  Usage:
//    let repo = req.webauthnChallenges
//    let ch = try await repo.issue(
//        accountID: someID, kind: .registration, origin: cfg.origin, rpId: cfg.rpId,
//        challenge: random32(), ttlSeconds: 300, on: req.db
//    )
//    guard let active = try await repo.findActive(id: ch.requireID(), now: .init(), on: req.db) else { ... }
//    try await repo.markUsed(id: ch.requireID(), on: req.db)

import Vapor
import Fluent

// MARK: - Protocol

protocol WebAuthnChallengeRepository: Sendable {
    /// Issue a new challenge row (the random `challenge` is supplied by caller/service).
    func issue(
        accountID: UUID?,
        kind: WebAuthnChallenge.Kind,
        origin: String,
        rpId: String,
        challenge: Data,
        ttlSeconds: TimeInterval,
        on db: Database
    ) async throws -> WebAuthnChallenge

    /// Fetch an active challenge by id (not used, not expired).
    func findActive(
        id: UUID,
        now: Date,
        on db: Database
    ) async throws -> WebAuthnChallenge?

    /// Mark a challenge as used (idempotent).
    func markUsed(
        id: UUID,
        on db: Database
    ) async throws

    /// Purge expired or used challenges older than cutoff. Returns number deleted (best-effort).
    func purge(
        olderThan cutoff: Date,
        on db: Database
    ) async throws -> Int
}

// MARK: - Fluent implementation

struct FluentWebAuthnChallengeRepository: WebAuthnChallengeRepository, Sendable {

    func issue(
        accountID: UUID?,
        kind: WebAuthnChallenge.Kind,
        origin: String,
        rpId: String,
        challenge: Data,
        ttlSeconds: TimeInterval,
        on db: Database
    ) async throws -> WebAuthnChallenge {
        let row = WebAuthnChallenge(
            accountID: accountID,
            kind: kind,
            challenge: challenge,
            origin: origin,
            rpId: rpId,
            ttlSeconds: ttlSeconds
        )
        try await row.create(on: db)
        return row
    }

    func findActive(
        id: UUID,
        now: Date,
        on db: Database
    ) async throws -> WebAuthnChallenge? {
        try await WebAuthnChallenge.query(on: db)
            .filter(\.$id == id)
            .filter(\.$used == false)
            .filter(\.$expiresAt > now)
            .first()
    }

    func markUsed(
        id: UUID,
        on db: Database
    ) async throws {
        guard let row = try await WebAuthnChallenge.find(id, on: db) else { return }
        guard row.used == false else { return } // idempotent
        row.used = true
        try await row.update(on: db)
    }

    func purge(
        olderThan cutoff: Date,
        on db: Database
    ) async throws -> Int {
        // Build base query once (expired OR used) AND older than cutoff.
        let q = WebAuthnChallenge.query(on: db)
            .group(.or) { or in
                or.filter(\.$used == true)
                  .filter(\.$expiresAt <= Date())
            }
            .filter(\.$expiresAt < cutoff)

        // Count first (Fluent's delete() returns Void).
        let count = try await q.count()
        try await q.delete()
        return count
    }
}

// MARK: - DI wiring

private enum WebAuthnChallengeRepositoryKey: StorageKey {
    typealias Value = any WebAuthnChallengeRepository
}

extension Application {
    /// The configured WebAuthnChallengeRepository (defaults to Fluent in non-prod if unset).
    var webauthnChallenges: any WebAuthnChallengeRepository {
        get {
            if let repo = storage[WebAuthnChallengeRepositoryKey.self] {
                return repo
            }
            let msg = "WebAuthnChallengeRepository not configured. Call `app.useFluentWebAuthnChallengeRepository()` in configure(_:)."
            if environment == .production {
                logger.critical("\(msg)")
                fatalError(msg)
            } else {
                logger.warning("\(msg) Falling back to FluentWebAuthnChallengeRepository for local/dev.")
                let fallback = FluentWebAuthnChallengeRepository()
                storage[WebAuthnChallengeRepositoryKey.self] = fallback
                return fallback
            }
        }
        set { storage[WebAuthnChallengeRepositoryKey.self] = newValue }
    }

    /// Convenience to select the Fluent-backed repo.
    func useFluentWebAuthnChallengeRepository() {
        self.webauthnChallenges = FluentWebAuthnChallengeRepository()
        self.logger.info("WebAuthnChallengeRepository: using FluentWebAuthnChallengeRepository")
    }
}

extension Request {
    /// Shortcut for accessing the configured WebAuthnChallengeRepository.
    var webauthnChallenges: any WebAuthnChallengeRepository { application.webauthnChallenges }
}








