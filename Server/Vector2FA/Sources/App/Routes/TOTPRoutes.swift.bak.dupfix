//
//  TOTPRoutes.swift
//  Vector2FA
//
//  Endpoints:
//    POST /totp/setup   -> store a user's shared secret (Base32), encrypted at rest
//    POST /totp/verify  -> verify a 6-digit code against the stored secret
//
//  Notes:
//  - Uses CryptoBox.serverKey() for at-rest encryption (ChaCha20-Poly1305).
//  - Accepts Base32 with or without padding, ignores spaces/hyphens/underscores.
//  - Idempotent on setup: updates an existing row if one already exists.
//  - Never logs raw secrets or codes.
//

import Vapor
import Fluent

// MARK: - DTOs

private struct TOTPSetupRequest: Content {
    let userID: UUID
    let secretBase32: String
}

private struct TOTPVerifyRequest: Content {
    let userID: UUID
    let code: String
}

private struct TOTPSetupResponse: Content {
    let userID: String
    let storedVersion: Int
    let secretBytes: Int
    let message: String
}

private struct TOTPVerifyResponse: Content {
    let ok: Bool
}

// MARK: - Routes

struct TOTPRoutes: RouteCollection {
    func boot(routes: RoutesBuilder) throws {
        let g = routes.grouped("totp")

        // POST /totp/setup
        let setupHandler: @Sendable (Request) async throws -> TOTPSetupResponse = { req in
            let r = try req.content.decode(TOTPSetupRequest.self)

            // Validate user
            guard let user = try await User.find(r.userID, on: req.db) else {
                throw Abort(.notFound, reason: "User not found")
            }
            let uid = try user.requireID()

            // Decode Base32 (lenient)
            guard let secret = Self.decodeBase32RFC4648Lenient(r.secretBase32), !secret.isEmpty else {
                throw Abort(.badRequest, reason: "Invalid Base32 TOTP secret")
            }

            // Encrypt at rest
            let key = CryptoBox.serverKey()
            let sealed = try CryptoBox.seal(secret: secret, key: key)

            // Upsert TOTPSecret
            if let existing = try await TOTPSecret.query(on: req.db)
                .filter(\.$user.$id == uid)
                .first()
            {
                existing.secretCiphertext = sealed
                // keep current version as-is for now
                try await existing.update(on: req.db)
                req.logger.info("TOTP setup: updated secret for user=\(uid.uuidString), bytes=\(secret.count)")
                return .init(userID: uid.uuidString, storedVersion: existing.version, secretBytes: secret.count, message: "updated")
            } else {
                let item = TOTPSecret(userID: uid, secretCiphertext: sealed, version: 1)
                try await item.save(on: req.db)
                req.logger.info("TOTP setup: created secret for user=\(uid.uuidString), bytes=\(secret.count)")
                return .init(userID: uid.uuidString, storedVersion: item.version, secretBytes: secret.count, message: "created")
            }
        }

        // POST /totp/verify
        let verifyHandler: @Sendable (Request) async throws -> TOTPVerifyResponse = { req in
            let r = try req.content.decode(TOTPVerifyRequest.self)

            // Fetch secret row
            guard let item = try await TOTPSecret.query(on: req.db)
                .filter(\.$user.$id == r.userID)
                .first()
            else {
                throw Abort(.notFound, reason: "No TOTP secret for user")
            }

            // Decrypt and verify
            let key = CryptoBox.serverKey()
            let secret = try CryptoBox.open(combined: item.secretCiphertext, key: key)

            // Accept only 6 ASCII digits; trim whitespace just in case
            let code = r.code.trimmingCharacters(in: .whitespacesAndNewlines)
            guard code.count == 6, code.allSatisfy(\.isNumber) else {
                throw Abort(.badRequest, reason: "Code must be 6 digits")
            }

            let ok = CryptoBox.totpVerify(secret: secret, code: code)
            if ok {
                req.logger.debug("TOTP verify: ok for user=\(r.userID.uuidString)")
            } else {
                req.logger.debug("TOTP verify: failed for user=\(r.userID.uuidString)")
            }

            return .init(ok: ok)
        }

        g.post("setup", use: setupHandler)
        g.post("verify", use: verifyHandler)
    }
}

// MARK: - Base32 (RFC 4648) lenient decoder

private extension TOTPRoutes {
    /// Decodes RFC-4648 Base32. Ignores whitespace, `-`, `_`, and `=` padding.
    /// Returns `nil` if an unexpected character is present.
    static func decodeBase32RFC4648Lenient(_ input: String) -> Data? {
        // Clean input: uppercase + drop separators/padding
        let filtered = input.uppercased().filter { ch in
            switch ch {
            case "A"..."Z", "2"..."7": return true
            case "=", " ", "-", "_", "\t", "\n", "\r": return false
            default: return false
            }
        }

        // Map to 5-bit values
        func val(_ c: Character) -> UInt8? {
            if let ascii = c.asciiValue {
                // 'A' (65) ... 'Z' (90) -> 0 ... 25
                if ascii >= 65 && ascii <= 90 { return ascii - 65 }
                // '2' (50) ... '7' (55) -> 26 ... 31
                if ascii >= 50 && ascii <= 55 { return 26 + (ascii - 50) }
            }
            return nil
        }

        var buffer: UInt32 = 0
        var bits: Int = 0
        var out = [UInt8]()
        out.reserveCapacity(filtered.count * 5 / 8)

        for ch in filtered {
            guard let v = val(ch) else { return nil }
            buffer = (buffer << 5) | UInt32(v)
            bits += 5
            while bits >= 8 {
                bits -= 8
                let byte = UInt8((buffer >> UInt32(bits)) & 0xFF)
                out.append(byte)
            }
        }

        // Any leftover <8 bits are padding and ignored.
        return Data(out)
    }
}

