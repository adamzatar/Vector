//  ChallengeRepository.swift
//  Vector2FA
//
//  Repository abstraction for Challenge persistence.
//  - Keeps routes/services decoupled from Fluent queries
//  - Enables easy swap (Fluent -> optimized SQL / caching) without touching call sites
//

import Fluent
import Foundation

// MARK: - Protocol

/// Abstract interface for persistence of Challenge rows.
// NOTE: Internal (no `public`) because `Challenge` model is internal.
protocol ChallengeRepository: Sendable {
    /// Create a new challenge row.
    func create(
        userID: UUID,
        deviceID: UUID?,
        nonce: Data,
        ttl: TimeInterval,
        idempotencyKey: String?,
        on db: Database
    ) async throws -> Challenge

    /// Find an active (not used, not expired) challenge by id.
    func findActive(
        id: UUID,
        now: Date,
        on db: Database
    ) async throws -> Challenge?

    /// Find an active challenge by (userID, idempotencyKey) if present.
    func findActiveByIdempotency(
        userID: UUID,
        idempotencyKey: String,
        now: Date,
        on db: Database
    ) async throws -> Challenge?

    /// Mark a challenge as used.
    func markUsed(
        id: UUID,
        on db: Database
    ) async throws
}

// MARK: - Shared defaults (pure helper)

// NOTE: Internal to match `Challenge` visibility.
struct ChallengeRepositoryDefaults {
    /// Predicate for "active" challenges: not used, not expired.
    static func activePredicate(now: Date = .init()) -> (Challenge) -> Bool {
        { ch in !ch.used && ch.expiresAt > now }
    }
}
