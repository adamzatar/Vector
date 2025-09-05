
//  Sources/App/Routes/APIRoutes.swift
//  Vector2FA
//
//  Versioned API surface under `/api/v1`.
//  Thin router that wires controllers; no global `routes(...)` here.

import Vapor

struct APIRoutes: RouteCollection {
    func boot(routes: RoutesBuilder) throws {
        let v1 = routes.grouped("api", "v1")

        let auth = AuthController()

        // POST /api/v1/begin-auth
        let beginHandler: @Sendable (Request) async throws -> BeginAuthResponse = { req in
            try await auth.beginAuth(req)
        }
        v1.post("begin-auth", use: beginHandler)

        // POST /api/v1/verify-challenge
        let verifyHandler: @Sendable (Request) async throws -> VerifyChallengeResponse = { req in
            try await auth.verifyChallenge(req)
        }
        v1.post("verify-challenge", use: verifyHandler)
    }
}
