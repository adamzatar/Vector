//
//  TOTPSecret.swift
//  Vector2FA
//
//  Encrypted TOTP shared secret for a user.
//  - One row per user (current design); can be extended to multi‑slot with labels if needed.
//  - Secret is stored encrypted (ChaCha20‑Poly1305) using CryptoBox.serverKey().
//  - `version` allows future re‑encryption or algorithm rotation.
//

import Vapor
import Fluent

final class TOTPSecret: Model, Content, @unchecked Sendable {
    static let schema = "totp_secrets"

    // MARK: - Fields

    @ID(key: .id) var id: UUID?

    @Parent(key: "userID") var user: User

    /// Encrypted secret bytes (ChaChaPoly combined box).
    @Field(key: "secretCiphertext") var secretCiphertext: Data

    /// Crypto/material version. Start at 1; bump when rotating keys/format.
    @Field(key: "version") var version: Int

    @Timestamp(key: "createdAt", on: .create) var createdAt: Date?

    // MARK: - Init

    init() {}

    init(userID: UUID, secretCiphertext: Data, version: Int = 1) {
        self.$user.id = userID
        self.secretCiphertext = secretCiphertext
        self.version = version
    }
}
