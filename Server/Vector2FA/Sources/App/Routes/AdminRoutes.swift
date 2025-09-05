//  AdminRoutes.swift
//  Vector2FA
//
//  Minimal admin surface, guarded by an environment flag.
//  Enable by setting ADMIN_MODE=1 (or "true"/"yes") in the environment.
//  All endpoints require a valid Session (SessionAuthMiddleware).
//
//  Endpoints (all prefixed with /admin):
//    GET  /admin/ping                          -> "ok" (health for admin surface)
//    GET  /admin/devices?userID=<uuid>         -> list devices for a user
//    POST /admin/sessions/revoke               -> revoke a session (JSON body { sessionID })
//    POST /admin/challenges/cleanup            -> delete expired/used challenges older than N minutes
//

import Vapor
import Fluent
import Foundation

// MARK: - DTOs

private struct RevokeSessionRequest: Content {
    let sessionID: UUID
}

private struct CleanupRequest: Content {
    /// Minutes; defaults to 60 if not provided
    let olderThanMinutes: Int?
}

// MARK: - Gate

private func adminEnabled() -> Bool {
    guard let raw = Environment.get("ADMIN_MODE")?
        .trimmingCharacters(in: .whitespacesAndNewlines)
        .lowercased()
    else { return false }

    switch raw {
    case "1", "true", "yes", "y", "on": return true
    default: return false
    }
}

private func gate(_ req: Request) throws {
    guard adminEnabled() else {
        throw Abort(.forbidden, reason: "Admin surface disabled. Set ADMIN_MODE=1 to enable.")
    }
}

// MARK: - Routes

struct AdminRoutes: RouteCollection, Sendable {
    func boot(routes: RoutesBuilder) throws {
        // Require a valid session for all admin endpoints.
        let g = routes
            .grouped(SessionAuthMiddleware())
            .grouped("admin")

        // Swift 6: wrap in @Sendable closures to avoid non-sendable closure warnings.
        let pingHandler: @Sendable (Request) async throws -> String = { req in
            try gate(req)
            return "ok"
        }

        let devicesHandler: @Sendable (Request) async throws -> [Device] = { req in
            try await listDevices(req)
        }

        let revokeHandler: @Sendable (Request) async throws -> HTTPStatus = { req in
            try await revokeSession(req)
        }

        let cleanupHandler: @Sendable (Request) async throws -> [String: Int] = { req in
            try await cleanupChallenges(req)
        }

        g.get("ping", use: pingHandler)
        g.get("devices", use: devicesHandler)
        g.post("sessions", "revoke", use: revokeHandler)
        g.post("challenges", "cleanup", use: cleanupHandler)
    }
}

// MARK: - Handlers

private extension AdminRoutes {

    /// GET /admin/devices?userID=<uuid>
    func listDevices(_ req: Request) async throws -> [Device] {
        try gate(req)

        guard let idStr = req.query[String.self, at: "userID"],
              let uid = UUID(uuidString: idStr)
        else {
            throw Abort(.badRequest, reason: "Missing or invalid userID")
        }

        return try await Device.query(on: req.db)
            .filter(\.$user.$id == uid)
            .sort(\.$lastSeenAt, .descending)
            .all()
    }

    /// POST /admin/sessions/revoke  { "sessionID": "..." }
    func revokeSession(_ req: Request) async throws -> HTTPStatus {
        try gate(req)

        let r = try req.content.decode(RevokeSessionRequest.self)
        guard let session = try await Session.find(r.sessionID, on: req.db) else {
            throw Abort(.notFound, reason: "Session not found")
        }

        // Proper revocation helper (sets revokedAt and persists)
        try await session.revoke(on: req.db)
        return .ok
    }

    /// POST /admin/challenges/cleanup  { "olderThanMinutes": 60 }
    func cleanupChallenges(_ req: Request) async throws -> [String: Int] {
        try gate(req)

        let r = try req.content.decode(CleanupRequest.self)
        let minutes = max(1, r.olderThanMinutes ?? 60)
        let cutoff = Date().addingTimeInterval(TimeInterval(-minutes * 60))

        // Build the base query once
        func makeQuery(_ db: Database) -> QueryBuilder<Challenge> {
            Challenge.query(on: db)
                .group(.or) { or in
                    or.filter(\.$used == true)
                      .filter(\.$expiresAt <= Date())
                }
                .filter(\.$expiresAt < cutoff)
        }

        // Count first (Fluent's delete() returns Void)
        let toDeleteCount = try await makeQuery(req.db).count()
        try await makeQuery(req.db).delete()

        return ["deleted": toDeleteCount]
    }
}
