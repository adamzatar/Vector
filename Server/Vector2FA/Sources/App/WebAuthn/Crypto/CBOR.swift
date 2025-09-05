//  Sources/App/WebAuthn/Crypto/CBOR.swift
//  Vector2FA
//
//  Minimal, defensive CBOR utilities for WebAuthn.
//  ------------------------------------------------
//  We *only* implement what we need for:
//   • Extracting `authData` from the attestationObject (CBOR map)
//   • Locating the byte range for exactly one CBOR item (used when slicing COSE_Key)
//
//  Notes
//  -----
//  • Indefinite-length items are deliberately unsupported (MVP scope).
//  • All reads are bounds-checked; errors are explicit and actionable.
//  • We return raw slices when requested so higher layers can hand them to
//    COSE/crypto code without re-encoding.
//
//  Public surface:
//    - CBORWebAuthn.extractAuthData(fromAttestationObject: Data) -> Data
//    - CBORReader.readOneItemBytes(in: Data, from: Int) -> (Data, Int)
//
//  This file does not depend on Vapor; Foundation-only.
//

import Foundation

// MARK: - Public WebAuthn helpers

enum CBORWebAuthn {
    /// Extracts the raw `authData` value (byte string) from a CBOR-encoded attestationObject.
    /// WebAuthn spec: attestationObject = CBOR map with keys "fmt", "attStmt", "authData".
    static func extractAuthData(fromAttestationObject data: Data) throws -> Data {
        var off = 0

        // Root must be a definite-length map
        let (major, _, headerLen, mapLen) = try CBORReader.readHead(data, at: off)
        guard major == .map else { throw CBORParseError.unexpectedType(context: "root not a map") }
        guard mapLen >= 0 else { throw CBORParseError.unsupported("indefinite-length map") }
        off += headerLen

        // Iterate key/value pairs; keys are expected to be text strings.
        let pairs = Int(mapLen)
        for _ in 0..<pairs {
            // key
            let (keyStr, nextAfterKey) = try CBORReader.readTextStringValue(in: data, from: off)
            off = nextAfterKey

            // value (we don't parse most values; only intercept "authData")
            if keyStr == "authData" {
                let (maj, _, hlen, blen) = try CBORReader.readHead(data, at: off)
                guard maj == .byteString else {
                    throw CBORParseError.unexpectedType(context: "authData must be byte string")
                }
                guard blen >= 0 else { throw CBORParseError.unsupported("indefinite-length byte string") }
                let start = off + hlen
                let end = start + Int(blen)
                try CBORReader.ensureRange(start..<end, in: data)
                return data[start..<end]
            } else {
                // Skip the value entirely (any well-formed CBOR item)
                off = try CBORReader.skipItem(in: data, from: off)
            }
        }

        throw CBORParseError.missingKey("authData")
    }
}

// MARK: - Core CBOR reader

enum CBORReader {

    // MARK: Major types

    enum Major: UInt8 {
        case unsigned     = 0
        case negative     = 1
        case byteString   = 2
        case textString   = 3
        case array        = 4
        case map          = 5
        case tag          = 6
        case simpleFloat  = 7
    }

    // MARK: Public API

    /// Returns the raw bytes for exactly one CBOR item starting at `offset`,
    /// and the offset immediately after it.
    ///
    /// Useful to slice embedded CBOR objects (e.g., COSE_Key) without decoding.
    static func readOneItemBytes(in buffer: Data, from offset: Int) throws -> (Data, Int) {
        let end = try skipItem(in: buffer, from: offset)
        try ensureRange(offset..<end, in: buffer)
        return (buffer[offset..<end], end)
    }

    // MARK: Internal core

    /// Skips exactly one CBOR item, returning the next offset.
    static func skipItem(in buffer: Data, from offset: Int) throws -> Int {
        let (major, ai, hlen, len) = try readHead(buffer, at: offset)
        let headEnd = offset + hlen

        switch major {
        case .unsigned, .negative:
            // header only
            return headEnd

        case .byteString, .textString:
            guard len >= 0 else { throw CBORParseError.unsupported("indefinite-length string") }
            let end = headEnd + Int(len)
            try ensureRange(offset..<end, in: buffer)
            return end

        case .array:
            guard len >= 0 else { throw CBORParseError.unsupported("indefinite-length array") }
            var off = headEnd
            for _ in 0..<Int(len) {
                off = try skipItem(in: buffer, from: off)
            }
            return off

        case .map:
            guard len >= 0 else { throw CBORParseError.unsupported("indefinite-length map") }
            var off = headEnd
            for _ in 0..<Int(len) {
                off = try skipItem(in: buffer, from: off) // key
                off = try skipItem(in: buffer, from: off) // value
            }
            return off

        case .tag:
            // tag header + exactly one nested item
            // The tag number itself may take 0/1/2/4/8 bytes (already accounted in hlen)
            var off = headEnd
            off = try skipItem(in: buffer, from: off)
            return off

        case .simpleFloat:
            // simple values & floats
            switch ai {
            case 20, 21, 22, 23: // false, true, null, undefined
                return headEnd
            case 24: // one additional byte (simple value)
                let end = headEnd + 1
                try ensureRange(offset..<end, in: buffer)
                return end
            case 25: // half-precision float (2 bytes)
                let end2 = headEnd + 2
                try ensureRange(offset..<end2, in: buffer)
                return end2
            case 26: // float32 (4 bytes)
                let end4 = headEnd + 4
                try ensureRange(offset..<end4, in: buffer)
                return end4
            case 27: // float64 (8 bytes)
                let end8 = headEnd + 8
                try ensureRange(offset..<end8, in: buffer)
                return end8
            default:
                throw CBORParseError.corrupt("simple/float with unsupported additional info \(ai)")
            }
        }
    }

    /// Reads the head of a CBOR item:
    ///  - major type
    ///  - additional information (ai)
    ///  - header length in bytes (including initial byte and length bytes)
    ///  - definite length (for strings/arrays/maps) or numeric value for ints/tags
    ///
    /// For collections, `len` is the element count (arrays/maps) or byte count (strings).
    /// For ints/tags, `len` is the numeric value.
    /// For indefinite lengths, returns negative `len` and you should throw (unsupported).
    static func readHead(_ data: Data, at offset: Int) throws -> (Major, UInt8, Int, Int64) {
        try ensureRange(offset..<(offset + 1), in: data)
        let ib = data[offset]
        let majorRaw = ib >> 5
        guard let major = Major(rawValue: majorRaw) else {
            throw CBORParseError.corrupt("invalid major type \(majorRaw)")
        }
        let ai = ib & 0x1F

        // decode AI
        switch ai {
        case 0...23:
            return (major, ai, 1, Int64(ai)) // small value embedded

        case 24:
            // 1 byte
            let need = offset + 2
            try ensureRange(offset..<need, in: data)
            let v = data[offset + 1]
            return (major, ai, 2, Int64(v))

        case 25:
            // 2 bytes (big endian)
            let need = offset + 3
            try ensureRange(offset..<need, in: data)
            let be = data[(offset + 1)...(offset + 2)]
            let val = be.withUnsafeBytes { Int64(UInt16(bigEndian: $0.load(as: UInt16.self))) }
            return (major, ai, 3, val)

        case 26:
            // 4 bytes
            let need = offset + 5
            try ensureRange(offset..<need, in: data)
            let be = data[(offset + 1)...(offset + 4)]
            let val = be.withUnsafeBytes { Int64(UInt32(bigEndian: $0.load(as: UInt32.self))) }
            return (major, ai, 5, val)

        case 27:
            // 8 bytes
            let need = offset + 9
            try ensureRange(offset..<need, in: data)
            let be = data[(offset + 1)...(offset + 8)]
            let val = be.withUnsafeBytes { Int64(bitPattern: UInt64(bigEndian: $0.load(as: UInt64.self))) }
            return (major, ai, 9, val)

        case 28, 29, 30:
            // reserved
            throw CBORParseError.corrupt("reserved additional info \(ai)")

        case 31:
            // indefinite (not supported in MVP)
            return (major, ai, 1, -1)

        default:
            // impossible (UInt8 0...31 handled above)
            throw CBORParseError.corrupt("unreachable additional info \(ai)")
        }
    }

    // MARK: Convenience decoders for specific types (used by WebAuthn extractor)

    /// Decodes a definite-length text string and returns (String, nextOffset).
    static func readTextStringValue(in buffer: Data, from offset: Int) throws -> (String, Int) {
        let (major, _, hlen, len) = try readHead(buffer, at: offset)
        guard major == .textString else {
            throw CBORParseError.unexpectedType(context: "key not a text string")
        }
        guard len >= 0 else {
            throw CBORParseError.unsupported("indefinite-length text string")
        }
        let start = offset + hlen
        let end = start + Int(len)
        try ensureRange(start..<end, in: buffer)

        guard let s = String(data: buffer[start..<end], encoding: .utf8) else {
            throw CBORParseError.corrupt("invalid UTF-8 in text string")
        }
        return (s, end)
    }

    // MARK: Utilities

    static func ensureRange(_ range: Range<Int>, in data: Data) throws {
        guard range.lowerBound >= 0, range.upperBound <= data.count else {
            throw CBORParseError.truncated
        }
    }
}

// MARK: - Errors

enum CBORParseError: Error, LocalizedError {
    case truncated
    case unsupported(String)
    case unexpectedType(context: String)
    case missingKey(String)
    case corrupt(String)

    var errorDescription: String? {
        switch self {
        case .truncated:
            return "CBOR input truncated"
        case .unsupported(let s):
            return "CBOR unsupported feature: \(s)"
        case .unexpectedType(let ctx):
            return "CBOR unexpected type (\(ctx))"
        case .missingKey(let k):
            return "CBOR missing key \(k)"
        case .corrupt(let s):
            return "CBOR corrupt data: \(s)"
        }
    }
}

// MARK: - Data slicing convenience

private extension Data {
    subscript(range: Range<Int>) -> Data {
        self.subdata(in: range)
    }
}
