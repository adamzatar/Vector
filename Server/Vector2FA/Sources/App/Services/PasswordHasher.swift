//
//  PasswordHasher.swift
//  Vector2FA
//
//  Wrapper around Vapor’s Bcrypt (and optionally Argon2id) so that
//  hashing strategy can evolve without touching model code.
//
//  Usage in AccountRoutes:
//      let hash = try await PasswordHasher.hash(password)
//      let ok = try await PasswordHasher.verify(password, matches: storedHash)
//

import Vapor

enum PasswordHasher {
    enum Error: Swift.Error {
        case unsupportedAlgorithm
    }

    /// Hash a password using the configured algorithm.
    /// Currently defaults to BCrypt with cost=12.
    static func hash(_ password: String, cost: Int = 12) async throws -> String {
        // Vapor ships Bcrypt by default
        return try Bcrypt.hash(password, cost: cost)
    }

    /// Verify a password against a stored hash (supports bcrypt and argon2id).
    static func verify(_ password: String, matches hash: String) async throws -> Bool {
        if hash.hasPrefix("$2b$") || hash.hasPrefix("$2a$") {
            // BCrypt
            return try Bcrypt.verify(password, created: hash)
        } else if hash.hasPrefix("$argon2id$") {
            // In the future, add argon2id verification if we bring in a dependency.
            throw Error.unsupportedAlgorithm
        } else {
            throw Error.unsupportedAlgorithm
        }
    }
}
