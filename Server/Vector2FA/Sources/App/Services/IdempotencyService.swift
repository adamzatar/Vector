//
//  IdempotencyService.swift
//  Vector2FA
//
//  Provides helpers for safely reusing existing resources when a client
//  retries a POST with the same Idempotency-Key header.
//
//  Example usage in routes/auth:
//    let idem = IdempotencyService(req)
//    if let existing = try await idem.findChallenge(for: uid) { return existing }
//    ...create new Challenge, then try await idem.attach(to: challenge)...
//

import Vapor
import Fluent

struct IdempotencyService {
    private let req: Request
    private let key: String?

    init(_ req: Request) {
        self.req = req
        // Prefer X-Idempotency-Key if present; fall back to Idempotency-Key.
        if let v = req.headers.first(name: "X-Idempotency-Key"), !v.isEmpty {
            self.key = v
        } else if let v = req.headers.first(name: "Idempotency-Key"), !v.isEmpty {
            self.key = v
        } else {
            self.key = nil
        }
    }

    /// Convenience to fetch the idempotency key without constructing a service.
    static func key(from req: Request) -> String? {
        if let v = req.headers.first(name: "X-Idempotency-Key"), !v.isEmpty { return v }
        if let v = req.headers.first(name: "Idempotency-Key"), !v.isEmpty { return v }
        return nil
    }

    /// True if the request carried an idempotency key.
    var isPresent: Bool { key != nil }

    /// Returns the most recent active (unused & unexpired) challenge for this user
    /// that matches the same idempotency key, if any.
    func findChallenge(for userID: UUID, now: Date = .init()) async throws -> Challenge? {
        guard let key else { return nil }
        return try await Challenge.query(on: req.db)
            .filter(\.$user.$id == userID)
            .filter(\.$idempotencyKey == key)
            .filter(\.$expiresAt > now)
            .filter(\.$used == false)
            .sort(\.$expiresAt, .descending)
            .first()
    }

    /// Attach the key (if present) to a newly created challenge and persist.
    func attach(to challenge: Challenge) async throws {
        guard let key else { return }
        challenge.idempotencyKey = key
        if challenge.id == nil {
            try await challenge.save(on: req.db)
        } else {
            try await challenge.update(on: req.db)
        }
    }
}
