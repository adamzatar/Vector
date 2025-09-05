//  Sources/App/WebAuthn/Services/Base64URL.swift
//  Vector2FA
//
//  Base64URL (RFC 4648 §5) utilities.
//  - URL-safe alphabet ("-" and "_"), no padding in encoded output.
//  - Decoder tolerates missing padding and optional whitespace.
//  - Includes a Codable wrapper `Base64URL.DataValue` for JSON fields.
//
//  Notes
//  -----
//  • WebAuthn uses base64url without padding for binary pieces (credentialId, challenges, etc.).
//  • We keep the API small: encode(Data) -> String, decode(String) -> Data.
//  • Add convenience extensions on Data / String for ergonomics.
//  • Decoder is defensive: normalizes to standard Base64 by swapping alphabet
//    back and restoring '=' padding to a multiple of 4 length.
//
//  Security posture
//  ----------------
//  • This file does not perform semantic validation beyond Base64 parsing.
//  • Callers must still validate protocol semantics (e.g., challenge binding).
//

import Foundation

public enum Base64URLError: Error, CustomStringConvertible, Sendable {
    case invalidAlphabet
    case invalidLength
    case decodeFailed

    public var description: String {
        switch self {
        case .invalidAlphabet: return "Base64URL: string contains invalid characters"
        case .invalidLength:   return "Base64URL: length invalid (cannot restore padding)"
        case .decodeFailed:    return "Base64URL: underlying Base64 decode failed"
        }
    }
}

public enum Base64URL: Sendable {
    /// Encode raw bytes into RFC 4648 "URL and Filename Safe Alphabet", without padding.
    @inlinable
    public static func encode(_ data: Data) -> String {
        // Standard base64, then swap alphabet and strip '='
        let s = data.base64EncodedString()
        return s
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    /// Decode a base64url (no padding) or standard base64 string into bytes.
    /// - Accepts input with/without padding and ignores ASCII whitespace.
    public static func decode(_ s: String) throws -> Data {
        // Strip ASCII whitespace characters that can appear in wrapped payloads.
        let trimmed = s.filter { !$0.isWhitespace }

        // Quick alphabet check (URL-safe set). Base64URL alphabet is A–Z a–z 0–9 - _
        // We also tolerate '=' if caller passed padded URL-safe input.
        let allowed = CharacterSet(charactersIn:
            "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_="
        )
        if trimmed.unicodeScalars.contains(where: { !allowed.contains($0) }) {
            throw Base64URLError.invalidAlphabet
        }

        // Convert URL-safe alphabet back to standard base64.
        var base64 = trimmed
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")

        // Restore padding to multiple of 4.
        let remainder = base64.count % 4
        if remainder != 0 {
            // Only 2 or 3 are valid remainder lengths for unpadded base64url.
            // Remainder 1 is never valid.
            switch remainder {
            case 2: base64.append("==")
            case 3: base64.append("=")
            default: throw Base64URLError.invalidLength
            }
        }

        // Decode (Foundation is strict enough; .ignoreUnknownCharacters avoids line breaks issues).
        guard let data = Data(base64Encoded: base64, options: [.ignoreUnknownCharacters]) else {
            throw Base64URLError.decodeFailed
        }
        return data
    }

    // MARK: - Codable wrappers

    /// JSON Codable wrapper for Data <-> base64url string.
    ///
    /// Example JSON: `{ "clientDataJSON": "eyJ0eXAiOi..." }`
    public struct DataValue: Codable, Equatable, Sendable {
        public let raw: Foundation.Data

        @inlinable public init(_ raw: Foundation.Data) { self.raw = raw }

        public init(from decoder: any Decoder) throws {
            let c = try decoder.singleValueContainer()
            let s = try c.decode(String.self)
            self.raw = try Base64URL.decode(s)
        }

        public func encode(to encoder: any Encoder) throws {
            var c = encoder.singleValueContainer()
            try c.encode(Base64URL.encode(raw))
        }
    }
}

// MARK: - Ergonomics

public extension Data {
    /// Returns a base64url (unpadded) string.
    @inlinable
    func base64URLEncodedString() -> String {
        Base64URL.encode(self)
    }

    /// Initialize from a base64url (unpadded) string.
    init(base64URLEncoded s: String) throws {
        self = try Base64URL.decode(s)
    }
}

public extension String {
    /// Decode self as base64url (unpadded) into bytes.
    @inlinable
    func base64URLDecodedData() throws -> Data {
        try Base64URL.decode(self)
    }
}

// MARK: - Minimal tests (can be copied into XCTest)
//
// let bytes = Data([0xde, 0xad, 0xbe, 0xef]) // "3q2+7w=="
// let url = Base64URL.encode(bytes) // "3q2-7w"
// assert(try Base64URL.decode(url) == bytes)
// assert(try Base64URL.decode("3q2-7w=") == bytes)        // padded url-safe
// assert(try Base64URL.decode("3q2+7w==") == bytes)       // standard base64
// assert(try Base64URL.decode("  3q2-7w \n") == bytes)    // whitespace tolerated
