// Sources/App/Controllers/AuthController.swift
//
// Vector2FA – AuthController
// --------------------------
// This controller exposes the public auth surface for the MVP:
//   - POST /api/v1/begin-auth         (email_otp only for now)
//   - POST /api/v1/verify-challenge   (verifies email_otp and issues a session)
//
// Design notes
// ------------
// • We intentionally model “challenge” as the EmailOTP row for this MVP.
//   That keeps the wire contract stable while push/TOTP land later.
// • Repositories used here (AccountRepository, EmailOTPRepository, SessionRepository)
//   are already wired via Application storage in your project.
// • Email delivery uses `Application.emailSender` (Logging in dev; SES in prod).
//
// Error model
// -----------
// Errors are shaped by ErrorPayloadMiddleware; we use Abort with precise statuses.
//

import Vapor
import Fluent

// MARK: - DTOs

struct BeginAuthRequest: Content, Sendable {
    enum AuthType: String, Content, Sendable { case email_otp /*, push, totp */ }
    var type: AuthType
    var email: String?
    var locale: String?
    var idempotencyKey: String?
}

struct BeginAuthResponse: Content, Sendable {
    var challengeId: UUID              // maps to EmailOTP.id for now
    var method: String                 // "email_otp"
    var expiresAt: Date
}

struct VerifyChallengeRequest: Content, Sendable {
    var challengeId: UUID
    var code: String?                  // email OTP (6 digits)
}

struct VerifyChallengeResponse: Content, Sendable {
    var status: String                 // "approved"
    var sessionId: UUID
    var token: String                  // opaque bearer token
    var expiresAt: Date
}

// MARK: - Controller

final class AuthController: Sendable {

    // POST /api/v1/begin-auth
    func beginAuth(_ req: Request) async throws -> BeginAuthResponse {
        req.logContext()

        let body = try req.content.decode(BeginAuthRequest.self)

        // 1) Guard supported type + email presence
        guard body.type == .email_otp else {
            throw Abort(.badRequest, reason: "Unsupported auth type. Only email_otp is available right now.")
        }
        guard let rawEmail = body.email?.trimmingCharacters(in: .whitespacesAndNewlines),
              !rawEmail.isEmpty
        else {
            throw Abort(.badRequest, reason: "Missing email.")
        }
        let email = rawEmail.lowercased()

        // 2) Resolve or create Account (passwordless), then issue + send OTP
        let accountRepo = req.accounts
        if let existing = try await accountRepo.find(byEmail: email, on: req.db) {
            try await issueAndSendOTP(for: existing, email: email, on: req)
        } else {
            let acc = Account(email: email, passwordHash: nil, isActive: true, userID: nil)
            try await accountRepo.save(acc, on: req.db)
            try await issueAndSendOTP(for: acc, email: email, on: req)
        }

        // 3) Return the newest active OTP (challenge) details
        let (otp, _) = try await latestActiveOTP(forEmail: email, on: req)

        return BeginAuthResponse(
            challengeId: try otp.requireID(),
            method: body.type.rawValue,
            expiresAt: otp.expiresAt
        )
    }

    // POST /api/v1/verify-challenge
    func verifyChallenge(_ req: Request) async throws -> VerifyChallengeResponse {
        req.logContext()

        let body = try req.content.decode(VerifyChallengeRequest.self)

        // 1) Validate input + load OTP
        guard let provided = body.code, !provided.isEmpty else {
            throw Abort(.badRequest, reason: "Missing code.")
        }
        guard let otp = try await EmailOTP.find(body.challengeId, on: req.db) else {
            throw Abort(.notFound, reason: "Challenge not found.")
        }

        // Fetch account to cross-check and to mint session
        let account = try await otp.$account.get(on: req.db)

        // Validate status quickly before comparing code
        if otp.isExpired || otp.isConsumed {
            throw Abort(.gone, reason: "Challenge expired or already used.")
        }

        // 2) Compare code; bump attempts on failures
        if otp.code != provided {
            try await otp.bumpAttempts(on: req.db)
            throw Abort(.unauthorized, reason: "Invalid code.")
        }

        // 3) Consume OTP
        try await otp.markConsumed(on: req.db)

        // 4) Issue a session (opaque token) for the account
        let ttlSeconds: TimeInterval = 60 * 60 * 24 * 7 // 7 days
        let session = Session(accountID: try account.requireID(), ttlSeconds: ttlSeconds)
        try await req.sessions.save(session, on: req.db)

        return VerifyChallengeResponse(
            status: "approved",
            sessionId: try session.requireID(),
            token: session.token,
            expiresAt: session.expiresAt
        )
    }
}

// MARK: - Private helpers

private extension AuthController {
    /// Issue an EmailOTP for `account` (with default TTL), send via `EmailSender`.
    func issueAndSendOTP(for account: Account, email: String, on req: Request) async throws {
        // Create OTP row
        let ip = req.headers.first(name: HTTPHeaders.Name("X-Forwarded-For")) ?? req.remoteAddress?.ipAddress
        let ua = req.headers.first(name: .userAgent)
        let otp = EmailOTP(accountID: try account.requireID(), ttlSeconds: 5 * 60, ip: ip, ua: ua)
        try await req.emailOtps.create(otp, on: req.db)

        // Optional: render templates (actor method requires `await`)
        let text = try await req.application.resources.text(file: "otp.txt", in: .emailTemplates)
        let html = try await req.application.resources.text(file: "otp.html", in: .emailTemplates)
        let model = ["CODE": otp.code]
        let textBody = await req.application.resources.render(template: text, values: model, escapeHTML: false)
        let htmlBody = await req.application.resources.render(template: html, values: model, escapeHTML: false)
        _ = (textBody, htmlBody) // silence unused for now; kept for future templated sender

        // Send via configured sender (Logging in dev; SES in prod)
        try await req.application.emailSender.sendOTP(to: email, code: otp.code, on: req)

        req.logger.info("email_otp: issued and sent to \(email)")
    }

    /// Returns the most recent active OTP for an email (helper for response data).
    func latestActiveOTP(forEmail email: String, on req: Request) async throws -> (EmailOTP, Account) {
        guard let account = try await req.accounts.find(byEmail: email, on: req.db) else {
            throw Abort(.notFound, reason: "Account not found for email.")
        }
        let accountID = try account.requireID()

        guard let otp = try await EmailOTP.query(on: req.db)
            .filter(\.$account.$id == accountID)  // avoid `try` inside the filter
            .filter(\.$consumedAt == nil)
            .filter(\.$expiresAt > Date())
            .sort(\.$createdAt, .descending)
            .first()
        else {
            throw Abort(.notFound, reason: "No active challenge.")
        }
        return (otp, account)
    }
}

// MARK: - Small conveniences

