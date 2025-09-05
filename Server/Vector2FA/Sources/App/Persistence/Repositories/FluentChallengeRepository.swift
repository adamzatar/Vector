//
//  FluentChallengeRepository.swift
//  Vector2FA
//
//  Fluent-backed implementation of ChallengeRepository.
//  - Encapsulates all Fluent queries for the Challenge aggregate
//  - Enforces the "active = !used && expiresAt > now" predicate in one place
//

import Vapor
import Fluent

struct FluentChallengeRepository: ChallengeRepository, Sendable {

    init() {}

    // MARK: - Create

    func create(
        userID: UUID,
        deviceID: UUID?,
        nonce: Data,
        ttl: TimeInterval,
        idempotencyKey: String?,
        on db: Database
    ) async throws -> Challenge {
        let ch = Challenge(
            userID: userID,
            deviceID: deviceID,
            nonce: nonce,
            ttl: ttl,
            idempotencyKey: idempotencyKey
        )
        try await ch.save(on: db)
        return ch
    }

    // MARK: - Lookups

    func findActive(
        id: UUID,
        now: Date,
        on db: Database
    ) async throws -> Challenge? {
        try await Challenge
            .query(on: db)
            .filter(\.$id == id)
            .filter(\.$used == false)
            .filter(\.$expiresAt > now)
            .first()
    }

    func findActiveByIdempotency(
        userID: UUID,
        idempotencyKey: String,
        now: Date,
        on db: Database
    ) async throws -> Challenge? {
        try await Challenge
            .query(on: db)
            .filter(\.$user.$id == userID)
            .filter(\.$used == false)
            .filter(\.$expiresAt > now)
            .filter(\.$idempotencyKey == idempotencyKey)
            .first()
    }

    // MARK: - Mutations

    func markUsed(
        id: UUID,
        on db: Database
    ) async throws {
        guard let ch = try await Challenge.find(id, on: db) else { return }
        guard ch.used == false else { return }
        ch.used = true
        try await ch.update(on: db)
    }
}
