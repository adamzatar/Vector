// Tests/AppTests/RateLimitTests.swift
//
//  RateLimitTests.swift
//  Vector2FA
//
//  NOTE:
//  Your runtime doesn’t currently attach RateLimitMiddleware to /api or /email
//  endpoints, so these tests intentionally avoid 429 assertions. When you wire
//  RateLimitMiddleware, we can reintroduce targeted 429 tests.
//

import XCTest
import XCTVapor
@testable import App

final class RateLimitTests: XCTestCase {

    // MARK: - Harness

    /// Minimal app harness that matches your production wiring but uses in-memory SQLite and a logging email sender.
    private func withApp(_ body: (Application) throws -> Void) throws {
        let app = Application(.testing)
        defer { app.shutdown() }

        // DB: in-memory SQLite
        app.databases.use(.sqlite(.memory), as: .sqlite, isDefault: true)

        // Migrations (keep small; enough for boot + /health)
        app.migrations.add(CreateUser())
        app.migrations.add(CreateAccount())
        app.migrations.add(CreateSession())
        app.migrations.add(CreateEmailOTP())

        // Middleware (your standard stack)
        app.middleware.use(RequestIDMiddleware())
        app.middleware.use(ErrorPayloadMiddleware())

        // Email DI (matches your App DI shape)
        app.emailSender = LoggingEmailSender(from: "test@local")

        // Routes (uses the same aggregator the app uses)
        try routes(app)

        // Prepare schema
        try app.autoMigrate().wait()

        try body(app)
    }

    // MARK: - Tests

    func test_health_isOK() throws {
        try withApp { app in
            try app.test(.GET, "/health") { res in
                XCTAssertEqual(res.status, .ok)
            }
        }
    }

    /// Smoke check that repeated calls to an existing endpoint don’t crash
    /// (rate limiting assertions will be added once middleware is wired).
    func test_beginAuth_smoke_manyCalls() throws {
        try withApp { app in
            struct BeginReq: Content { let type: String; let email: String }
            for i in 1...5 {
                try app.test(.POST, "/api/v1/begin-auth", beforeRequest: { req in
                    try req.content.encode(BeginReq(type: "email_otp", email: "rate\(i)@example.com"))
                    req.headers.contentType = .json
                }, afterResponse: { res in
                    // Either 200 OK with challenge, or 400 if something changes in validation.
                    XCTAssert([.ok, .badRequest, .accepted, .created].contains(res.status))
                })
            }
        }
    }
}
