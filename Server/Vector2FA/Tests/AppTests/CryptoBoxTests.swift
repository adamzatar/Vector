//
//  CryptoBoxTests.swift
//  Vector2FA
//

import XCTest
@testable import App
import Crypto   // from apple/swift-crypto

final class CryptoBoxTests: XCTestCase {

    // MARK: - TOTP (RFC 6238) — SHA1, 30s step, 6 digits

    func testTOTP_RFC6238_SHA1_6Digits() throws {
        // RFC 6238 test seed (ASCII): "12345678901234567890"
        // The RFC specifies 8-digit outputs; our implementation returns 6 digits
        // => we compare against last 6 digits of the RFC vectors.
        let secret = Data("12345678901234567890".utf8)

        // (timestamp -> expected 8-digit) from RFC 6238, then truncate to 6-digit
        // 59s   -> 94287082  -> 287082
        // 1111111109 -> 07081804 -> 081804
        // 1111111111 -> 14050471 -> 050471
        // 1234567890 -> 89005924 -> 005924
        // 2000000000 -> 69279037 -> 279037
        // 20000000000 -> 65353130 -> 353130

        let cases: [(time: TimeInterval, expected6: String)] = [
            (59,          "287082"),
            (1111111109,  "081804"),
            (1111111111,  "050471"),
            (1234567890,  "005924"),
            (2000000000,  "279037"),
            (20000000000, "353130"),
        ]

        for (t, expected) in cases {
            let code = CryptoBox.totp(codeFor: secret, time: Date(timeIntervalSince1970: t), step: 30, digits: 6)
            XCTAssertEqual(code, expected, "TOTP mismatch at t=\(Int(t))")
        }
    }

    func testTOTP_VerifyWithSkew() throws {
        let secret = Data("12345678901234567890".utf8)
        // Pick a fixed wall clock; generate code; verify succeeds with default skew.
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        let code = CryptoBox.totp(codeFor: secret, time: now, step: 30, digits: 6)

        XCTAssertTrue(CryptoBox.totpVerify(secret: secret, code: code, skew: 1, now: now),
                      "Code should verify at same time")

        // Drift by +30s (within skew=1) -> still true
        let plusOneStep = now.addingTimeInterval(30)
        XCTAssertTrue(CryptoBox.totpVerify(secret: secret, code: code, skew: 1, now: plusOneStep),
                      "Code should verify within +1 step skew")

        // Drift by +60s (outside skew=1) -> false
        let plusTwoSteps = now.addingTimeInterval(60)
        XCTAssertFalse(CryptoBox.totpVerify(secret: secret, code: code, skew: 1, now: plusTwoSteps),
                       "Code should fail outside skew window")
    }

    // MARK: - ECDSA P-256 signature verification (DER over SHA256(message))

    func testP256SignatureVerify_HappyPath() throws {
        // Generate a keypair
        let priv = P256.Signing.PrivateKey()
        let pubDER = priv.publicKey.derRepresentation

        // Message context (like our routes: userID || deviceID || nonce)
        var ctx = Data()
        ctx.append(UUID(uuidString: "AAAAAAAA-BBBB-CCCC-DDDD-EEEEEEEEEEEE")!.uuidString.data(using: .utf8)!)
        ctx.append(UUID(uuidString: "11111111-2222-3333-4444-555555555555")!.uuidString.data(using: .utf8)!)
        ctx.append(Data([0,1,2,3,4,5,6,7,8,9]))

        // Sign using swift-crypto (produces ASN.1 DER by default)
        let sig = try priv.signature(for: SHA256.hash(data: ctx))
        let ok = CryptoBox.verifyP256Signature(
            pubKeyDER: pubDER,
            message: ctx,
            signatureDER: sig.derRepresentation
        )
        XCTAssertTrue(ok, "Valid signature should verify")
    }

    func testP256SignatureVerify_TamperFails() throws {
        let priv = P256.Signing.PrivateKey()
        let pubDER = priv.publicKey.derRepresentation

        let message = Data("hello world".utf8)
        let sig = try priv.signature(for: SHA256.hash(data: message))

        // Tamper the message
        let tampered = Data("hello worle".utf8)

        let okOriginal = CryptoBox.verifyP256Signature(
            pubKeyDER: pubDER,
            message: message,
            signatureDER: sig.derRepresentation
        )
        let okTampered = CryptoBox.verifyP256Signature(
            pubKeyDER: pubDER,
            message: tampered,
            signatureDER: sig.derRepresentation
        )

        XCTAssertTrue(okOriginal, "Original message should verify")
        XCTAssertFalse(okTampered, "Tampered message must fail verification")
    }

    // MARK: - ChaCha20-Poly1305 (AEAD) seal/open

    func testAEAD_SealOpen_RoundTrip() throws {
        // Deterministic key for test
        let keyMaterial = Data("unit-test-key-32-bytes___________".utf8).sha256() // ensure 32 bytes
        let key = SymmetricKey(data: keyMaterial)

        let plaintext = Data("secret payload 🧪".utf8)
        let sealed = try CryptoBox.seal(secret: plaintext, key: key)
        let opened = try CryptoBox.open(combined: sealed, key: key)

        XCTAssertEqual(opened, plaintext, "AEAD round-trip mismatch")
    }

    func testAEAD_Open_TamperFails() throws {
        let key = SymmetricKey(data: Data("another-key".utf8).sha256())
        let plaintext = Data("integrity matters".utf8)
        var sealed = try CryptoBox.seal(secret: plaintext, key: key)

        // Flip a random byte (if long enough) — authentication should fail.
        if let idx = sealed.indices.dropFirst().first { // avoid header boundary
            sealed[idx] ^= 0xFF
        }

        XCTAssertThrowsError(try CryptoBox.open(combined: sealed, key: key),
                             "Opening tampered ciphertext should throw")
    }
}

// MARK: - Tiny local helpers

private extension Data {
    func sha256() -> Data { Data(SHA256.hash(data: self)) }
}
