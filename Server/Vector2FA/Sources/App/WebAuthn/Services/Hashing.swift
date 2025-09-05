//  Sources/App/WebAuthn/Services/Hashing.swift
//  Vector2FA
//
//  Minimal hashing helpers for WebAuthn:
//   • SHA-256(clientDataJSON)  → used in signedData = authData || SHA256(clientDataJSON)
//   • SHA-256(rpId UTF-8)      → rpIdHash verification
//   • Constant-time compare     → signature bytes, challenges, etc.
//   • Small Data ergonomics     → hex, concat
//
//  Security notes
//  --------------
//  • Use these primitives only; avoid ad-hoc hashing sprinkled in controllers.
//  • Constant-time compare prevents early-exit timing leaks for equality checks.
//  • All functions are pure and Sendable-safe.
//

import Foundation
import Crypto // from swift-crypto (CryptoKit-compatible API)

public enum Hashing: Sendable {

    // MARK: SHA-256

    /// SHA-256 digest of arbitrary bytes, returned as raw `Data`.
    @inlinable
    public static func sha256(_ data: Data) -> Data {
        let digest = SHA256.hash(data: data)
        return Data(digest) // `Digest` is a collection of bytes
    }

    /// SHA-256 of a UTF-8 string (no normalization beyond UTF-8 encoding).
    @inlinable
    public static func sha256(_ string: String) -> Data {
        sha256(Data(string.utf8))
    }

    /// WebAuthn: `rpIdHash = SHA-256(rpId)`, where rpId is the effective RP ID (domain).
    @inlinable
    public static func rpIdHash(_ rpId: String) -> Data {
        sha256(rpId)
    }

    /// WebAuthn: SHA-256 over the exact `clientDataJSON` bytes from the browser.
    /// Callers pass the raw CBOR/JSON bytes (not parsed), as per spec.
    @inlinable
    public static func clientDataHash(_ clientDataJSON: Data) -> Data {
        sha256(clientDataJSON)
    }

    // MARK: Constant-time equality

    /// Constant-time comparison of two byte sequences.
    /// Returns `true` iff the contents are identical and lengths match.
    /// Implementation avoids early return and branches on content.
    @inlinable
    public static func constantTimeEquals<A: DataProtocol, B: DataProtocol>(_ a: A, _ b: B) -> Bool {
        // Different lengths → not equal; still run loop to keep timing consistent for similar sizes.
        let aBytes = Array(a)
        let bBytes = Array(b)
        var diff = UInt8(truncatingIfNeeded: aBytes.count ^ bBytes.count)

        let maxCount = Swift.max(aBytes.count, bBytes.count)
        for i in 0..<maxCount {
            // Indexing guards: out-of-range yields 0
            let av = i < aBytes.count ? aBytes[i] : 0
            let bv = i < bBytes.count ? bBytes[i] : 0
            diff |= av ^ bv
        }
        return diff == 0
    }

    // MARK: Byte utilities

    /// Concatenate multiple `Data` buffers efficiently.
    @inlinable
    public static func concat(_ parts: Data...) -> Data {
        let total = parts.reduce(0) { $0 + $1.count }
        var out = Data()
        out.reserveCapacity(total)
        for p in parts { out.append(p) }
        return out
    }
}

// MARK: - Ergonomics

public extension Data {
    /// Lowercase hex string (e.g., for logging credentialId hashes).
    @inlinable
    func hexLowercased() -> String {
        self.map { String(format: "%02x", $0) }.joined()
    }

    /// Constant-time equality with another Data.
    @inlinable
    func timingSafeEquals(_ other: Data) -> Bool {
        Hashing.constantTimeEquals(self, other)
    }
}
