//
//  EmailRoutes.swift
//  Vector2FA
//
//  Public routes for email-based login/verification.
//  Flow:
//   1. POST /email/start { email } → generate one-time code, email it.
//   2. POST /email/verify { email, code } → check code, issue session token.
//
//  Notes:
//   - Codes expire quickly (5 min default).
//   - Rate limiting can be layered on with RateLimitMiddleware.
//   - Uses the configured EmailSender (set in configure.swift).
//   - Easy to extend to magic links later.
//

import Vapor
import Fluent
import Foundation

// MARK: - DTOs

fileprivate struct EmailStartRequest: Content {
    let email: String
}

fileprivate struct EmailVerifyRequest: Content {
    let email: String
    let code: String
}

// MARK: - Model

/// Ephemeral email code storage (DB table).
/// Marked `@unchecked Sendable` to satisfy Swift 6 concurrency checks for
/// route closures while relying on Fluent/Vapor’s threading model.
final class EmailCode: Model, Content, @unchecked Sendable {
    static let schema = "email_codes"

    @ID(key: .id) var id: UUID?
    @Field(key: "email") var email: String
    @Field(key: "code") var code: String
    @Field(key: "expiresAt") var expiresAt: Date
    @Field(key: "used") var used: Bool

    init() {}

    init(email: String, code: String, ttl: TimeInterval = 300) {
        self.email = email
        self.code = code
        self.expiresAt = Date().addingTimeInterval(ttl)
        self.used = false
    }
}

// MARK: - Routes

public func emailRoutes(_ app: Application) throws {

    // POST /email/start
    let startHandler: @Sendable (Request) async throws -> HTTPStatus = { req in
        req.logContext()

        let r = try req.content.decode(EmailStartRequest.self)
        let email = r.email.lowercased()

        // Create a new code (6 digits)
        let code = String(format: "%06d", Int.random(in: 0..<1_000_000))
        let entry = EmailCode(email: email, code: code)
        try await entry.save(on: req.db)

        // Send email via configured EmailSender (logs in dev, real in prod)
        try await req.application.emailSender.sendOTP(to: email, code: code, on: req)

        return .created
    }

    // POST /email/verify
    let verifyHandler: @Sendable (Request) async throws -> [String: String] = { req in
        req.logContext()

        let r = try req.content.decode(EmailVerifyRequest.self)
        let now = Date()

        guard let entry = try await EmailCode.query(on: req.db)
            .filter(\.$email == r.email.lowercased())
            .filter(\.$code == r.code)
            .filter(\.$used == false)
            .filter(\.$expiresAt > now)
            .first()
        else {
            throw Abort(.unauthorized, reason: "Invalid or expired code")
        }

        entry.used = true
        try await entry.update(on: req.db)

        // TODO: link to User account, issue JWT/session
        let sessionToken = UUID().uuidString
        return ["sessionToken": sessionToken]
    }

    // Wire routes
    app.post("email", "start", use: startHandler)
    app.post("email", "verify", use: verifyHandler)
}
