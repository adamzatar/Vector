//
//  SessionAuthMiddleware.swift
//  Vector2FA
//
//  Reads a bearer token from Authorization header (or cookie in future),
//  validates it against the sessions table, and attaches the Account
//  to the Request for downstream handlers.
//

import Vapor
import Fluent

struct SessionAuthMiddleware: AsyncMiddleware {
    func respond(to req: Request, chainingTo next: AsyncResponder) async throws -> Response {
        // Extract bearer token
        guard let bearer = req.headers.bearerAuthorization else {
            throw Abort(.unauthorized, reason: "Missing bearer token")
        }

        // Lookup session
        guard let session = try await Session.query(on: req.db)
            .filter(\.$token == bearer.token)
            .first()
        else {
            throw Abort(.unauthorized, reason: "Invalid session token")
        }

        // Check expiry
        if session.expiresAt < Date() {
            throw Abort(.unauthorized, reason: "Session expired")
        }

        // Fetch account (relation lookup returns a non-optional)
        let account = try await session.$account.get(on: req.db)

        // Attach account to request storage (no Authenticatable requirement)
        req.account = account

        return try await next.respond(to: req)
    }
}

// MARK: - Request storage

private enum CurrentAccountKey: StorageKey {
    typealias Value = Account
}

extension Request {
    /// The current authenticated account, if any.
    var account: Account? {
        get { storage[CurrentAccountKey.self] }
        set { storage[CurrentAccountKey.self] = newValue }
    }

    /// Require an authenticated account or throw 401.
    func requireAccount() throws -> Account {
        guard let acc = self.account else {
            throw Abort(.unauthorized, reason: "No account in request context")
        }
        return acc
    }
}
