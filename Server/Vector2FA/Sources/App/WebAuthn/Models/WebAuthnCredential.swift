//  Sources/App/WebAuthn/Models/WebAuthnCredential.swift
//  Vector2FA
//
//  Represents a single WebAuthn credential (a.k.a. "passkey") bound to an Account.
//  We persist the authenticator's raw COSE_Key, the binary credentialId, and a
//  monotonic signature counter for clone/regression detection.
//
//  Design notes
//  ------------
//  • Binary blobs (credentialId/publicKeyCOSE) are Data (BYTEA in Postgres).
//  • `alg` is the COSE algorithm identifier (e.g. -7 == ES256).
//  • `signCount` is Int64 to avoid platform width surprises.
//  • `label` is user-facing (e.g., “Adam’s MacBook Pro”) and unique per account (migration).
//  • `safeIdentifier` is a short, stable SHA-256 tag for logs (don’t log raw IDs).


import Vapor
import Fluent
import Foundation
import Crypto

final class WebAuthnCredential: Model, Content, @unchecked Sendable {
    static let schema = "webauthn_credentials"

    @ID(key: .id)
    var id: UUID?

    /// Owning Account (FK: accounts.id)
    @Parent(key: "account_id")
    var account: Account

    /// Raw credentialId bytes (base64url on the wire; binary at rest).
    @Field(key: "credential_id")
    var credentialId: Data

    /// Raw COSE_Key (verbatim from attestation).
    @Field(key: "public_key_cose")
    var publicKeyCOSE: Data

    /// COSE algorithm (e.g., -7 for ES256)
    @Field(key: "alg")
    var alg: Int

    /// Optional authenticator AAGUID.
    @OptionalField(key: "aaguid")
    var aaguid: UUID?

    /// Monotonic signature counter for clone/regression detection.
    @Field(key: "sign_count")
    var signCount: Int64

    /// Transports hint ("internal,usb,nfc,ble").
    @OptionalField(key: "transports")
    var transports: String?

    /// User-facing label for this credential (unique per account in migration).
    @OptionalField(key: "label")
    var label: String?

    /// Last successful authentication time.
    @OptionalField(key: "last_used_at")
    var lastUsedAt: Date?

    /// Creation timestamp.
    @Timestamp(key: "created_at", on: .create)
    var createdAt: Date?

    init() {}

    init(
        id: UUID? = nil,
        accountID: UUID,
        credentialId: Data,
        publicKeyCOSE: Data,
        alg: Int,
        aaguid: UUID? = nil,
        signCount: Int64 = 0,
        transports: String? = nil,
        label: String? = nil,
        lastUsedAt: Date? = nil
    ) {
        self.id = id
        self.$account.id = accountID
        self.credentialId = credentialId
        self.publicKeyCOSE = publicKeyCOSE
        self.alg = alg
        self.aaguid = aaguid
        self.signCount = signCount
        self.transports = transports
        self.label = label
        self.lastUsedAt = lastUsedAt
    }

    // MARK: Derived

    /// Short, log-safe tag derived from credentialId.
    var safeIdentifier: String {
        let digest = SHA256.hash(data: credentialId)
        return digest.prefix(10).map { String(format: "%02x", $0) }.joined()
    }

    /// CSV → [String]
    var transportsArray: [String]? {
        transports?
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespaces).lowercased() }
            .filter { !$0.isEmpty }
    }

    /// Handy for API payloads.
    var credentialIdB64url: String { Base64URL.encode(credentialId) }
}
