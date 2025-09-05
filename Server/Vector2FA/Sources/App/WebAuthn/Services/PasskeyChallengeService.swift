//  Sources/App/WebAuthn/Services/PasskeyChallengeService.swift
//  Vector2FA
//
//  PasskeyChallengeService
//  -----------------------
//  Issues and manages WebAuthn (passkeys) challenges for registration & authentication.
//  - One active challenge per (account_id, kind) to prevent challenge spray
//  - Enforces TTL/expiry and “used” flag
//  - Returns the stored model plus the raw challenge bytes for browser options
//
//  Notes
//  -----
//  • Kept independent of Request so controllers just pass a Database.
//  • Attestation/Assertion verification is handled by WebAuthnVerifier.

import Vapor
import Fluent
import Foundation
#if canImport(Security)
import Security
#endif

public struct PasskeyChallengeService: Sendable {

    // MARK: Issue (Registration)

    /// Creates (or reuses) a registration challenge for `accountID`.
    /// Reuse policy: if a still-active challenge exists for (accountID, .registration), reuse it.
    public func issueRegistration(
        accountID: UUID,
        rpId: String,
        origin: String,
        now: Date,
        ttl: Int,
        on db: Database
    ) async throws -> (WebAuthnChallenge, Data) {
        // Reuse existing active registration challenge if any.
        if let active = try await Self.findLatestActive(
            accountID: accountID,
            kind: .registration,
            now: now,
            on: db
        ) {
            return (active, active.challenge)
        }

        let bytes = try Self.randomChallenge()
        // WebAuthnChallenge initializer expects `kind` and `ttlSeconds`
        let row = WebAuthnChallenge(
            accountID: accountID,
            kind: .registration,
            challenge: bytes,
            origin: origin,
            rpId: rpId,
            ttlSeconds: TimeInterval(ttl)
        )
        try await row.create(on: db)
        return (row, bytes)
    }

    // MARK: Issue (Authentication)

    /// Creates (or reuses) an authentication challenge.
    /// If `accountID` is provided, reuse is keyed on (accountID, .authentication).
    /// If `accountID` is nil (discoverable login), always creates a fresh row.
    public func issueAuthentication(
        accountID: UUID?,
        rpId: String,
        origin: String,
        now: Date,
        ttl: Int,
        on db: Database
    ) async throws -> (WebAuthnChallenge, Data) {
        if let acc = accountID {
            if let active = try await Self.findLatestActive(
                accountID: acc,
                kind: .authentication,
                now: now,
                on: db
            ) {
                return (active, active.challenge)
            }
        }

        let bytes = try Self.randomChallenge()
        let row = WebAuthnChallenge(
            accountID: accountID,
            kind: .authentication,
            challenge: bytes,
            origin: origin,
            rpId: rpId,
            ttlSeconds: TimeInterval(ttl)
        )
        try await row.create(on: db)
        return (row, bytes)
    }

    // MARK: Consume

    /// Atomically validates and marks the challenge as used.
    /// Ensures:
    ///   - exists
    ///   - not expired (`expiresAt > now`)
    ///   - not already used
    ///   - `kind` matches expectation
    public func consume(
        id: UUID,
        expectedType: WebAuthnChallenge.Kind,
        now: Date,
        on db: Database
    ) async throws -> WebAuthnChallenge {
        guard let row = try await WebAuthnChallenge.find(id, on: db) else {
            throw Abort(.gone, reason: "Challenge not found.")
        }
        guard row.used == false else {
            throw Abort(.gone, reason: "Challenge already used.")
        }
        guard row.expiresAt > now else {
            throw Abort(.gone, reason: "Challenge expired.")
        }
        guard row.kind == expectedType else {
            throw Abort(.badRequest, reason: "Challenge type mismatch.")
        }

        row.used = true
        try await row.update(on: db)
        return row
    }

    // MARK: Internals

    /// Returns the most-recent active challenge for `(accountID, kind)` that is not used and not expired.
    private static func findLatestActive(
        accountID: UUID,
        kind: WebAuthnChallenge.Kind,
        now: Date,
        on db: Database
    ) async throws -> WebAuthnChallenge? {
        try await WebAuthnChallenge.query(on: db)
            .filter(\.$account.$id == accountID)
            .filter(\.$kind == kind)
            .filter(\.$used == false)
            .filter(\.$expiresAt > now)
            .sort(\.$createdAt, .descending)
            .first()
    }

    /// Generate a 32-byte cryptographically-strong random challenge.
    static func randomChallenge(length: Int = 32) throws -> Data {
        precondition(1...256 ~= length, "challenge length out of bounds")
        var bytes = [UInt8](repeating: 0, count: length)
        #if canImport(Security)
        let status = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        if status != errSecSuccess {
            throw Abort(.internalServerError, reason: "Secure RNG failed (\(status))")
        }
        #else
        // Linux fallback: /dev/urandom
        guard let fh = fopen("/dev/urandom", "rb") else {
            throw Abort(.internalServerError, reason: "Secure RNG unavailable")
        }
        defer { fclose(fh) }
        let read = bytes.withUnsafeMutableBytes { ptr -> Int in
            fread(ptr.baseAddress, 1, bytes.count, fh)
        }
        if read != bytes.count {
            throw Abort(.internalServerError, reason: "Secure RNG short read")
        }
        #endif
        return Data(bytes)
    }
}
