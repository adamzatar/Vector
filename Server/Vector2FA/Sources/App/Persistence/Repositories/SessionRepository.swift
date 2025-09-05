//  SessionRepository.swift
//  Vector2FA
//
//  Persistence abstraction for sessions.
//  - Sessions represent server-issued tokens (bearer/cookie).
//  - Allows revocation, lookup by token, cleanup of expired sessions.
//  - Keeps routes/services testable by avoiding Fluent coupling.
//
//  NOTE: DI/storage for repositories is centralized in Repositories.swift.
//

import Vapor
import Fluent

// MARK: - Protocol (internal on purpose; references internal `Session` model)

protocol SessionRepository: Sendable {
    func find(byID id: UUID, on db: Database) async throws -> Session?
    func find(byToken token: String, now: Date, on db: Database) async throws -> Session?
    func save(_ session: Session, on db: Database) async throws
    func delete(_ session: Session, on db: Database) async throws
    func deleteAll(for accountID: UUID, on db: Database) async throws
}

// MARK: - Live Implementation

struct FluentSessionRepository: SessionRepository {
    func find(byID id: UUID, on db: Database) async throws -> Session? {
        try await Session.find(id, on: db)
    }

    /// Active session = token matches, not revoked, not expired at `now`.
    func find(byToken token: String, now: Date, on db: Database) async throws -> Session? {
        try await Session.query(on: db)
            .filter(\.$token == token)
            .filter(\.$revoked == false)
            .filter(\.$expiresAt > now)
            .first()
    }

    func save(_ session: Session, on db: Database) async throws {
        if session.id == nil {
            try await session.create(on: db)
        } else {
            try await session.update(on: db)
        }
    }

    func delete(_ session: Session, on db: Database) async throws {
        try await session.delete(on: db)
    }

    func deleteAll(for accountID: UUID, on db: Database) async throws {
        try await Session.query(on: db)
            .filter(\.$account.$id == accountID)
            .delete()
    }
}
