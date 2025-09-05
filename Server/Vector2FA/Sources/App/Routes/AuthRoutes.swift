//  Sources/App/Routes/AuthRoutes.swift
//  Vector2FA
//
//  Purpose
//  -------
//  Versioned auth endpoints for the **email OTP** flow (v1).
//  We mount under `/api/v1` here, so the global aggregator
//  (`Sources/App/Application/routes.swift`) can stay tiny and just
//  `register(collection: AuthRoutes())`.
//
//  Endpoints (MVP)
//  ---------------
//    POST /api/v1/begin-auth          -> issues a short-lived OTP and emails it
//    POST /api/v1/verify-challenge    -> verifies OTP, consumes it, issues a session
//
//  Design
//  ------
//  - Uses a dedicated `AuthController` to keep routes thin and testable.
//  - Swift 6 requires `@Sendable` closures for async route handlers;
//    we wrap calls to avoid non-sendable warnings.
//  - This file contains *no* business logic: just routing + lightweight
//    HTTP concerns (grouping, optional per-endpoint middleware).
//
//  Future
//  ------
//  - Add factor-specific subpaths (e.g., `/api/v1/auth/email`, `/api/v1/auth/push`)
//    if the single endpoint becomes crowded.
//  - Introduce rate-limit middleware on begin/verify once traffic ramps up.
//  - Add structured metrics (e.g., Counter: auth.begin.success/failure).
//

import Vapor

struct AuthRoutes: RouteCollection, Sendable {
    func boot(routes: RoutesBuilder) throws {
        // Versioned API group: /api/v1
        // NOTE: We group *inside* this collection so callers simply register us.
        let api = routes.grouped("api", "v1")

        // Controller instance (stateless; safe to reuse)
        let controller = AuthController()

        // MARK: Handlers wrapped as @Sendable (Swift 6 concurrency hygiene)

        // POST /api/v1/begin-auth
        let beginHandler: @Sendable (Request) async throws -> BeginAuthResponse = { req in
            try await controller.beginAuth(req)
        }

        // POST /api/v1/verify-challenge
        let verifyHandler: @Sendable (Request) async throws -> VerifyChallengeResponse = { req in
            try await controller.verifyChallenge(req)
        }

        // MARK: Route registration

        api.post("begin-auth", use: beginHandler)
        api.post("verify-challenge", use: verifyHandler)

        // MARK: Optional rate limiting (commented)
        //
        // If you want to enforce basic per-IP limits without Redis,
        // consider adding a light in-memory rate limiter here. For
        // distributed deployments, back it with Redis and move it to middleware.
        //
        // Example (per-IP window: 60s; max 5):
        // let limiter = RateLimitMiddleware(
        //     policy: .init(windowSeconds: 60, maxRequests: 5, name: "auth-begin-per-ip"),
        //     resolveKey: { req in req.remoteAddress?.ipAddress }
        // )
        // api.grouped(limiter).post("begin-auth", use: beginHandler)
        //
        // For now we register the vanilla handlers above to keep behavior stable
        // and add limits later once environments are ready.
    }
}
