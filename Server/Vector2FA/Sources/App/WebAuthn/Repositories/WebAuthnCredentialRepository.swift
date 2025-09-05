//  Sources/App/WebAuthn/Repositories/WebAuthnCredentialRepository.swift
//  Vector2FA
//
//  Persistence abstraction for WebAuthn credentials.
//  - Decouples services/controllers from Fluent
//  - Centralizes clone detection (signCount regression) + lastUsed updates
//  - Offers ergonomic queries by credentialId and account
//
//  Notes:
//  • credentialId is stored as raw bytes (Data) at rest; wire format is base64url.
//  • publicKeyCOSE is stored verbatim (raw COSE_Key).
//  • Never log full credentialId — use a short hash for observability.
//

//  Sources/App/WebAuthn/Repositories/WebAuthnCredentialRepository.swift
//  Vector2FA
//
//  Persistence abstraction for WebAuthn credentials.

import Vapor
import Fluent
import Crypto

// MARK: - Protocol

protocol WebAuthnCredentialRepository: Sendable {

    @discardableResult
    func create(
        accountID: UUID,
        credentialId: Data,
        publicKeyCOSE: Data,
        alg: Int,
        aaguid: UUID?,
        transports: String?,
        label: String?,
        signCount: Int64,
        on db: Database
    ) async throws -> WebAuthnCredential

    func find(byCredentialId credentialId: Data, on db: Database) async throws -> WebAuthnCredential?

    func list(for accountID: UUID, on db: Database) async throws -> [WebAuthnCredential]

    func exists(credentialId: Data, on db: Database) async throws -> Bool

    func updateAfterAuth(
        credentialId: Data,
        newSignCount: Int64,
        now: Date,
        on db: Database
    ) async throws -> (WebAuthnCredential, suspectedClone: Bool)

    func rename(id: UUID, to newLabel: String, on db: Database) async throws

    func delete(id: UUID, on db: Database) async throws
}

// MARK: - Fluent implementation

struct FluentWebAuthnCredentialRepository: WebAuthnCredentialRepository, Sendable {

    @discardableResult
    func create(
        accountID: UUID,
        credentialId: Data,
        publicKeyCOSE: Data,
        alg: Int,
        aaguid: UUID?,
        transports: String?,
        label: String?,
        signCount: Int64,
        on db: Database
    ) async throws -> WebAuthnCredential {
        let row = WebAuthnCredential(
            accountID: accountID,
            credentialId: credentialId,
            publicKeyCOSE: publicKeyCOSE,
            alg: alg,
            aaguid: aaguid,
            signCount: signCount,
            transports: transports,
            label: label
        )
        try await row.create(on: db)
        return row
    }

    func find(byCredentialId credentialId: Data, on db: Database) async throws -> WebAuthnCredential? {
        try await WebAuthnCredential.query(on: db)
            .filter(\.$credentialId == credentialId)
            .first()
    }

    func list(for accountID: UUID, on db: Database) async throws -> [WebAuthnCredential] {
        try await WebAuthnCredential.query(on: db)
            .filter(\.$account.$id == accountID)
            .sort(\.$lastUsedAt, .descending)
            .sort(\.$createdAt, .descending)
            .all()
    }

    func exists(credentialId: Data, on db: Database) async throws -> Bool {
        try await WebAuthnCredential.query(on: db)
            .filter(\.$credentialId == credentialId)
            .count() > 0
    }

    func updateAfterAuth(
        credentialId: Data,
        newSignCount: Int64,
        now: Date,
        on db: Database
    ) async throws -> (WebAuthnCredential, suspectedClone: Bool) {
        guard let row = try await find(byCredentialId: credentialId, on: db) else {
            throw Abort(.notFound, reason: "Credential not found")
        }

        var suspected = false
        if newSignCount > 0 {
            if row.signCount > 0, newSignCount <= row.signCount {
                suspected = true
            }
            row.signCount = max(row.signCount, newSignCount)
        }

        row.lastUsedAt = now
        try await row.update(on: db)
        return (row, suspected)
    }

    func rename(id: UUID, to newLabel: String, on db: Database) async throws {
        guard let row = try await WebAuthnCredential.find(id, on: db) else {
            throw Abort(.notFound, reason: "Credential not found")
        }
        if row.label == newLabel { return }
        row.label = newLabel
        do {
            try await row.update(on: db)
        } catch {
            if (error as? DatabaseError)?.isUniqueViolation == true {
                throw Abort(.conflict, reason: "Label already in use for this account")
            }
            throw error
        }
    }

    func delete(id: UUID, on db: Database) async throws {
        guard let row = try await WebAuthnCredential.find(id, on: db) else { return }
        try await row.delete(on: db)
    }
}

// MARK: - DI wiring

private enum WebAuthnCredentialRepositoryKey: StorageKey {
    typealias Value = any WebAuthnCredentialRepository
}

extension Application {
    var webauthnCredentials: any WebAuthnCredentialRepository {
        get {
            if let repo = storage[WebAuthnCredentialRepositoryKey.self] { return repo }
            #if DEBUG
            logger.warning("WebAuthnCredentialRepository not configured; defaulting to FluentWebAuthnCredentialRepository.")
            #endif
            let fallback = FluentWebAuthnCredentialRepository()
            storage[WebAuthnCredentialRepositoryKey.self] = fallback
            return fallback
        }
        set { storage[WebAuthnCredentialRepositoryKey.self] = newValue }
    }

    func useFluentWebAuthnCredentialRepository() {
        self.webauthnCredentials = FluentWebAuthnCredentialRepository()
        logger.info("WebAuthnCredentialRepository: using FluentWebAuthnCredentialRepository")
    }
}

extension Request {
    var webauthnCredentials: any WebAuthnCredentialRepository { application.webauthnCredentials }
}

// MARK: - Helpers

private extension DatabaseError {
    /// Portable unique/constraint violation detector (PG: 23505; SQLite mentions UNIQUE/constraint).
    var isUniqueViolation: Bool {
        let s = String(describing: self).lowercased()
        return s.contains("23505") || s.contains("unique") || s.contains("constraint")
    }
}

private extension Logger {
    func shortFingerprint(for id: Data) -> String {
        let digest = SHA256.hash(data: id)
        return digest.prefix(8).map { String(format: "%02x", $0) }.joined()
    }
}
