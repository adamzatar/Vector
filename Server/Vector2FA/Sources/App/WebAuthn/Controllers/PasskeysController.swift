//  Sources/App/WebAuthn/Controllers/PasskeysController.swift
//  Vector2FA
//
//  Passkeys / WebAuthn public surface (MVP, ES256 / attestation "none").
//  Endpoints (mounted under /api/v1/webauthn in PasskeysRoutes.swift):
//    • POST /registration/begin
//    • POST /registration/finish
//    • POST /authentication/begin
//    • POST /authentication/finish
//
//  Notes
//  -----
//  • Uses WebAuthnVerifier for spec checks (origin, rpIdHash, UP/UV, signature).
//  • Uses PasskeyChallengeService to manage challenge lifecycle.
//  • Uses repositories via Request extensions (defined elsewhere).
//  • Binary blobs on the wire are base64url (no padding).
//

import Vapor
import Fluent
import Foundation

// MARK: - Wire DTOs

// Registration: begin
struct RegBeginRequest: Content, Sendable {
    let accountId: UUID
    let displayName: String?
    /// "required" | "preferred" | "discouraged"; defaults to config policy
    let uv: String?
}

struct RegBeginResponse: Content, Sendable {
    let challengeId: UUID

    struct RP: Content, Sendable { let id: String; let name: String }
    struct User: Content, Sendable { let id: String; let name: String; let displayName: String }
    struct PubKeyParam: Content, Sendable { let type: String; let alg: Int }
    struct AuthenticatorSelection: Content, Sendable {
        let residentKey: String
        let requireResidentKey: Bool
        let userVerification: String
    }

    let rp: RP
    let user: User
    let challenge: String
    let pubKeyCredParams: [PubKeyParam]
    let authenticatorSelection: AuthenticatorSelection
    let attestation: String
    let timeout: Int
}

// Registration: finish
struct RegFinishRequest: Content, Sendable {
    let accountId: UUID
    let challengeId: UUID
    let clientDataJSON: String        // b64url
    let attestationObject: String     // b64url
    let transports: [String]?         // hints from client
    let label: String?
}

struct RegFinishResponse: Content, Sendable {
    let status: String                // "registered"
    let credentialId: String          // b64url(credentialId)
    let session: SessionDTO
}

// Authentication: begin
struct AuthBeginRequest: Content, Sendable {
    /// If provided, we return allowCredentials for this account (non-discoverable).
    /// If omitted, we return an empty list (discoverable/passkey UX).
    let accountId: UUID?
    let uv: String?
}

struct AuthBeginResponse: Content, Sendable {
    let challengeId: UUID
    let challenge: String
    let timeout: Int
    let rpId: String
    let allowCredentials: [AllowCredential]
    let userVerification: String

    struct AllowCredential: Content, Sendable {
        let type: String  // "public-key"
        let id: String    // b64url(credentialId)
        let transports: [String]?
    }
}

// Authentication: finish
struct AuthFinishRequest: Content, Sendable {
    let challengeId: UUID
    let id: String             // b64url(credentialId)
    let rawId: String          // same as id; browsers send both
    let type: String           // "public-key"
    let clientDataJSON: String // b64url
    let authenticatorData: String // b64url
    let signature: String      // b64url
    let userHandle: String?    // b64url or null
}

struct AuthFinishResponse: Content, Sendable {
    let status: String         // "approved"
    let session: SessionDTO
}

// Common session wire
struct SessionDTO: Content, Sendable {
    let token: String
    let expiresAt: Date
}

// MARK: - Controller

final class PasskeysController: Sendable {

    private let challengesSvc: PasskeyChallengeService
    private let verifier: WebAuthnVerifier

    init(
        challenges: PasskeyChallengeService = .init(),
        verifier: WebAuthnVerifier = .init()
    ) {
        self.challengesSvc = challenges
        self.verifier = verifier
    }

    // POST /registration/begin
    @Sendable
    func beginRegistration(_ req: Request) async throws -> RegBeginResponse {
        req.logContext()

        let cfg = req.webAuthn
        let body = try req.content.decode(RegBeginRequest.self)

        // Ensure Account exists (prevents orphaned credentials)
        guard let account = try await req.accounts.find(byID: body.accountId, on: req.db) else {
            throw Abort(.notFound, reason: "Account not found.")
        }

        // Issue or reuse a registration challenge (service is DB-only)
        let (ch, challengeBytes) = try await challengesSvc.issueRegistration(
            accountID: try account.requireID(),
            rpId: cfg.rpId,
            origin: cfg.origin,
            now: Date(),
            ttl: cfg.challengeTTLSeconds,
            on: req.db
        )

        // Assemble PublicKeyCredentialCreationOptions
        let userIdBytes = uuid16Bytes(try account.requireID())
        let display = body.displayName ?? account.email

        return RegBeginResponse(
            challengeId: try ch.requireID(),
            rp: .init(id: cfg.rpId, name: cfg.rpName),
            user: .init(
                id: Base64URL.encode(userIdBytes),
                name: account.email,
                displayName: display
            ),
            challenge: Base64URL.encode(challengeBytes),
            pubKeyCredParams: [
                .init(type: "public-key", alg: -7) // ES256
            ],
            authenticatorSelection: .init(
                residentKey: "required",
                requireResidentKey: true,
                userVerification: body.uv ?? cfg.userVerification.string
            ),
            attestation: "none",
            timeout: cfg.timeoutCreateMs
        )
    }

    // POST /registration/finish
    @Sendable
    func finishRegistration(_ req: Request) async throws -> RegFinishResponse {
        req.logContext()

        let cfg = req.webAuthn
        let body = try req.content.decode(RegFinishRequest.self)

        // Consume the challenge (marks used) and validate bindings
        let ch = try await challengesSvc.consume(
            id: body.challengeId,
            expectedType: .registration,
            now: Date(),
            on: req.db
        )
        guard ch.$account.id == body.accountId else {
            throw Abort(.unauthorized, reason: "Challenge/account mismatch.")
        }
        guard ch.rpId == cfg.rpId, ch.origin == cfg.origin else {
            throw Abort(.unauthorized, reason: "Challenge origin/rpId mismatch.")
        }

        // Decode blobs (base64url)
        let clientData = try Base64URL.decode(body.clientDataJSON)
        let attObj = try Base64URL.decode(body.attestationObject)

        // Verify attestation "none" & extract key material (STRICT: bind expected challenge)
        let att = try verifier.verifyAttestationNone(
            rpId: cfg.rpId,
            origin: cfg.origin,
            clientDataJSON: clientData,
            attestationObject: attObj,
            requireUserVerification: (cfg.userVerification == .required),
            expectedChallenge: ch.challenge
        )

        // Persist credential (unique credentialId enforced by DB)
        do {
            _ = try await req.webauthnCredentials.create(
                accountID: body.accountId,
                credentialId: att.credentialId,                 // label fixed
                publicKeyCOSE: att.publicKeyCOSE,
                alg: att.alg,
                aaguid: att.aaguid,
                transports: (body.transports ?? []).joined(separator: ","),
                label: body.label,
                signCount: att.signCount,
                on: req.db
            )
        } catch {
            // Portable unique-violation detection via message sniffing
            let s = String(describing: error).lowercased()
            if s.contains("23505") || s.contains("unique") || s.contains("constraint") {
                throw Abort(.conflict, reason: "Credential already registered.")
            }
            throw error
        }

        // Mint a session for this account
        let sessionTTL: TimeInterval = 60 * 60 * 24 * 7
        let session = Session(accountID: body.accountId, ttlSeconds: sessionTTL)
        try await req.sessions.save(session, on: req.db)

        req.logger.info("webauthn.registration.finish: ok account=\(body.accountId) cred=\(Base64URL.encode(att.credentialId)) uv=\(att.uv) sc=\(att.signCount)")

        return RegFinishResponse(
            status: "registered",
            credentialId: Base64URL.encode(att.credentialId),
            session: .init(token: session.token, expiresAt: session.expiresAt)
        )
    }

    // POST /authentication/begin
    @Sendable
    func beginAuthentication(_ req: Request) async throws -> AuthBeginResponse {
        req.logContext()

        let cfg = req.webAuthn
        let body = try req.content.decode(AuthBeginRequest.self)

        // Always use the service (handles nil accountID by creating a fresh row)
        let (ch, challengeBytes) = try await challengesSvc.issueAuthentication(
            accountID: body.accountId,
            rpId: cfg.rpId,
            origin: cfg.origin,
            now: Date(),
            ttl: cfg.challengeTTLSeconds,
            on: req.db
        )

        // Build allowCredentials only when accountId provided (non-discoverable flow)
        var allow: [AuthBeginResponse.AllowCredential] = []
        if let acc = body.accountId {
            let creds = try await req.webauthnCredentials.list(for: acc, on: req.db)
            allow = creds.map { c in
                .init(
                    type: "public-key",
                    id: Base64URL.encode(c.credentialId),
                    transports: c.transportsCSV
                )
            }
        }

        return AuthBeginResponse(
            challengeId: try ch.requireID(),
            challenge: Base64URL.encode(challengeBytes),
            timeout: cfg.timeoutGetMs,
            rpId: cfg.rpId,
            allowCredentials: allow,
            userVerification: (body.uv ?? cfg.userVerification.string)
        )
    }

    // POST /authentication/finish
    @Sendable
    func finishAuthentication(_ req: Request) async throws -> AuthFinishResponse {
        req.logContext()

        let cfg = req.webAuthn
        let body = try req.content.decode(AuthFinishRequest.self)

        // Consume the challenge (marks used) and validate bindings
        let ch = try await challengesSvc.consume(
            id: body.challengeId,
            expectedType: .authentication,
            now: Date(),
            on: req.db
        )
        guard ch.rpId == cfg.rpId, ch.origin == cfg.origin else {
            throw Abort(.unauthorized, reason: "Challenge origin/rpId mismatch.")
        }

        // Decode blobs
        let clientData = try Base64URL.decode(body.clientDataJSON)
        let authData = try Base64URL.decode(body.authenticatorData)
        let signature = try Base64URL.decode(body.signature)
        let credId = try Base64URL.decode(body.id)

        // Fetch credential by credentialId
        guard let cred = try await req.webauthnCredentials.find(
            byCredentialId: credId,           // 🔄 fixed
            on: req.db
        ) else {
            throw Abort(.notFound, reason: "Credential not found.")
        }

        // If challenge was bound to an account, enforce match with credential's owner
        if let bound = ch.$account.id, bound != cred.$account.id {
            throw Abort(.unauthorized, reason: "Credential does not belong to the challenged account.")
        }

        // Verify assertion (signature, flags, counters) and bind expected challenge
        let assertion = try verifier.verifyAssertion(
            rpId: cfg.rpId,
            origin: cfg.origin,
            credentialId: cred.credentialId,
            clientDataJSON: clientData,
            authenticatorData: authData,
            signature: signature,
            publicKeyCOSE: cred.publicKeyCOSE,
            previousSignCount: Int(cred.signCount),
            requireUserVerification: (cfg.userVerification == .required),
            expectedChallenge: ch.challenge
        )

        // Update signCount/lastUsed via repository helper (and detect clones)
        let (_, suspectedClone) = try await req.webauthnCredentials.updateAfterAuth(
            credentialId: cred.credentialId,  // 🔄 fixed
            newSignCount: assertion.newSignCount,
            now: Date(),
            on: req.db
        )
        if suspectedClone {
            req.logger.warning("webauthn.auth.finish: signCount regression (stored>=new) cred=\(cred.safeIdentifier)")
        }

        // Mint session for owning account
        let sessionTTL: TimeInterval = 60 * 60 * 24 * 7
        let session = Session(accountID: cred.$account.id, ttlSeconds: sessionTTL)
        try await req.sessions.save(session, on: req.db)

        req.logger.info("webauthn.authentication.finish: ok account=\(cred.$account.id) cred=\(cred.safeIdentifier) uv=\(assertion.uv) sc=\(assertion.newSignCount)")

        return AuthFinishResponse(
            status: "approved",
            session: .init(token: session.token, expiresAt: session.expiresAt)
        )
    }
}

// MARK: - Small helpers

/// 16-byte UUID representation for `user.id` in creation options.
private func uuid16Bytes(_ id: UUID) -> Data {
    var u = id.uuid
    return withUnsafeBytes(of: &u) { Data($0) }
}

// Provide a per-model helper to map CSV transports -> [String]
private extension WebAuthnCredential {
    var transportsCSV: [String]? {
        guard let t = transports, !t.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return nil
        }
        return t
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
    }
}
