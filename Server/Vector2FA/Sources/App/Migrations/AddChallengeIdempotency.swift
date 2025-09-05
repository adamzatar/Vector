//
//  AddChallengeIdempotency.swift
//  Vector2FA
//
//  (No-op) Migration kept for compatibility.
//  The idempotencyKey column and (userID, idempotencyKey) UNIQUE constraint
//  are already created in `CreateChallenge`. This migration intentionally
//  does nothing to avoid duplicate/conflicting schema operations.
//

import Fluent

struct AddChallengeIdempotency: Migration {
    func prepare(on db: Database) -> EventLoopFuture<Void> {
        // Already handled by CreateChallenge.
        db.eventLoop.makeSucceededFuture(())
    }

    func revert(on db: Database) -> EventLoopFuture<Void> {
        // No-op to keep migration ordering reversible without side effects.
        db.eventLoop.makeSucceededFuture(())
    }
}
