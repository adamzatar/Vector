//
//  RoutesAuthTests.swift
//  Vector2FA
//
//  Minimal, self-contained tests for the v1 email_otp flow.
//  Uses in-memory SQLite + real migrations, async XCTVapor APIs,
//  and a tiny capturing EmailSender to read back the code.
//

import XCTest
import XCTVapor
@testable import App

actor TestEmailSender: EmailSender {
    struct Sent: Sendable { let email: String; let code: String }
    private var lastSent: Sent?
    let from: String
    init(from: String = "test@local") { self.from = from }
    func sendOTP(to email: String, code: String, on req: Request) async throws {
        lastSent = .init(email: email, code: code)
        req.logger.info("[TEST] Sent OTP \(code) to \(email)")
    }
    func last() -> Sent? { lastSent }
}

private struct BeginRes: Content {
    let challengeId: UUID
    let method: String
    let expiresAt: Date
}
private struct VerifyRes: Content {
    let status: String
    let sessionId: UUID
    let token: String
    let expiresAt: Date
}

private func makeTestApp() async throws -> (Application, TestEmailSender) {
    let app = try await Application.make(.testing)
    app.logger.logLevel = .debug
    app.databases.use(.sqlite(.memory), as: .sqlite, isDefault: true)
    app.migrations.add(CreateUser())
    app.migrations.add(CreateAccount())
    app.migrations.add(CreateSession())
    app.migrations.add(CreateEmailOTP())
    app.middleware.use(RequestIDMiddleware())
    app.middleware.use(ErrorPayloadMiddleware())
    let sender = TestEmailSender()
    app.emailSender = sender
    app.useFluentChallengeRepository()
    app.useFluentDeviceRepository()
    app.useFluentSessionRepository()
    try routes(app)
    try await app.autoMigrate()
    return (app, sender)
}

private func dumpBody(_ res: XCTHTTPResponse) {
    let s = res.body.string
    if !s.isEmpty { print("⚠️ Body:", s) }
}

final class RoutesAuthTests: XCTestCase {

    func test_emailOTP_endToEnd_success() async throws {
        let (app, sender) = try await makeTestApp()
        defer { Task { try? await app.asyncShutdown() } }

        let email = "alice@example.com"
        var firstBegin: BeginRes!

        // 1) begin-auth (single call)
        try await app.test(
            .POST, "/api/v1/begin-auth",
            beforeRequest: { req async throws in
                try req.content.encode(["type": "email_otp", "email": email])
                req.headers.contentType = .json
            },
            afterResponse: { res async throws in
                if res.status != .ok { dumpBody(res) }
                XCTAssertEqual(res.status, .ok)
                firstBegin = try res.content.decode(BeginRes.self)
                XCTAssertEqual(firstBegin.method, "email_otp")
            }
        )

        // Extract code that was sent for THAT challenge
        guard let sent = await sender.last() else {
            XCTFail("Expected OTP email to be sent")
            return
        }
        XCTAssertEqual(sent.email, email)
        let code = sent.code
        let challengeID = firstBegin.challengeId

        // 2) verify-challenge using the matching pair
        try await app.test(
            .POST, "/api/v1/verify-challenge",
            beforeRequest: { req async throws in
                try req.content.encode(["challengeId": challengeID.uuidString, "code": code])
                req.headers.contentType = .json
            },
            afterResponse: { res async throws in
                if res.status != .ok { dumpBody(res) }
                XCTAssertEqual(res.status, .ok)
                let v = try res.content.decode(VerifyRes.self)
                XCTAssertEqual(v.status, "approved")
                XCTAssertFalse(v.token.isEmpty)
            }
        )
    }

    func test_emailOTP_rejects_wrongCode() async throws {
        let (app, _) = try await makeTestApp()
        defer { Task { try? await app.asyncShutdown() } }

        let email = "wrongcode@example.com"
        var challengeID: UUID!

        try await app.test(
            .POST, "/api/v1/begin-auth",
            beforeRequest: { req async throws in
                try req.content.encode(["type": "email_otp", "email": email])
                req.headers.contentType = .json
            },
            afterResponse: { res async throws in
                if res.status != .ok { dumpBody(res) }
                XCTAssertEqual(res.status, .ok)
                let obj = try res.content.decode(BeginRes.self)
                challengeID = obj.challengeId
            }
        )

        try await app.test(
            .POST, "/api/v1/verify-challenge",
            beforeRequest: { req async throws in
                try req.content.encode(["challengeId": challengeID.uuidString, "code": "000000"])
                req.headers.contentType = .json
            },
            afterResponse: { res async throws in
                if res.status != .unauthorized { dumpBody(res) }
                XCTAssertEqual(res.status, .unauthorized)
            }
        )
    }
}
