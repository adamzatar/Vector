//  Transactions.swift
//  Vector2FA
//
//  Lightweight helpers for running database work in a single transaction.
//  - Wraps Fluent's transaction API with async/await ergonomics
//  - Adds convenience on both Application and Request
//  - Supports returning a value from the transaction closure
//
//  Usage:
//    let result: Challenge = try await req.withTransaction { db in
//        let ch = Challenge(...)
//        try await ch.save(on: db)
//        return ch
//    }
//

import Vapor
import Fluent
import NIOCore

// MARK: - Namespace (kept for future expansion)

public struct Transactions: Sendable {
    public init() {}
}

// MARK: - Application conveniences

public extension Application {
    /// Run work inside a single transaction on the default database.
    /// Any error thrown inside `operation` will rollback the transaction.
    func withTransaction<T: Sendable>(
        _ operation: @Sendable @escaping (Database) async throws -> T
    ) async throws -> T {
        try await self.db.withTransaction(operation)
    }
}

// MARK: - Request conveniences

public extension Request {
    /// Run work inside a single transaction bound to this request's database.
    /// Any error thrown inside `operation` will rollback the transaction.
    func withTransaction<T: Sendable>(
        _ operation: @Sendable @escaping (Database) async throws -> T
    ) async throws -> T {
        try await self.db.withTransaction(operation)
    }
}

// MARK: - Database core implementation

public extension Database {
    /// Async/await wrapper for Fluent's transaction API that returns a value.
    /// - Parameter operation: closure that gets a `Database` bound to the open tx.
    /// - Returns: the value produced by `operation`
    /// - Throws: rethrows any error from `operation`; the tx is rolled back automatically.
    func withTransaction<T: Sendable>(
        _ operation: @Sendable @escaping (Database) async throws -> T
    ) async throws -> T {
        // Fluent's `transaction` is EventLoopFuture-based; wrap it for async/await.
        try await self.transaction { tx in
            let promise = tx.eventLoop.makePromise(of: T.self)
            // Safe bridging from async to NIO future.
            promise.completeWithTask {
                try await operation(tx)
            }
            return promise.futureResult
        }.get()
    }
}
