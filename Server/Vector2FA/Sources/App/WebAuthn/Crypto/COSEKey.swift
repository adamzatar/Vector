//  Sources/App/WebAuthn/Crypto/COSEKey.swift
//  Vector2FA
//
//  Minimal COSE_Key (EC2) parser for WebAuthn (ES256 / P-256).
//  ---------------------------------------------------------------------
//  We parse exactly what WebAuthn attestation/authentication returns:
//    COSE_Key (CBOR map) with keys:
//      1  (kty)  -> 2 (EC2)
//      3  (alg)  -> -7 (ES256)              [optional but validated if present]
//     -1  (crv)  -> 1 (P-256)
//     -2  (x)    -> bstr(32)
//     -3  (y)    -> bstr(32)
//  Then we expose a `toP256PublicKey()` that builds the uncompressed ANSI X9.63
//  representation: 0x04 || x(32) || y(32), and feeds it to Crypto's P256.
//
//  Security & robustness
//  ---------------------
//  • Strict bounds checks (rely on CBORReader).
//  • Rejects indefinite-length CBOR.
//  • Validates kty/crv rigorously; validates alg if present.
//  • Ensures x/y are exactly 32 bytes (big-endian).
//
//  Usage
//  -----
//    // `coseBytes` is the raw COSE_Key slice (from authData's credentialPublicKey).
//    let key = try COSEKey.parse(from: coseBytes)
//    let pub = try key.toP256PublicKey()
//    try pub.verify(signature: P256.Signing.ECDSASignature(derRepresentation: sigDER),
//                   digest: SHA256.hash(data: message))  // typical verification
//
//  This file purposefully does not try to be a generic CBOR/COSE library.
//  Keep the surface tiny → easier to audit.
//
//  Requires: CBORReader (from CBOR.swift), Swift Crypto
//

import Foundation
import Crypto

// MARK: - Public model

struct COSEKey: Sendable {
    enum Kty: Int { case ec2 = 2 }
    enum Alg: Int { case es256 = -7 }
    enum Crv: Int { case p256 = 1 }

    let kty: Kty
    let alg: Alg?           // alg can be omitted by some authenticators; verify if present
    let crv: Crv
    let x: Data             // 32 bytes
    let y: Data             // 32 bytes

    /// Convert to Crypto’s P256 public key (uncompressed 0x04 || X || Y).
    func toP256PublicKey() throws -> P256.Signing.PublicKey {
        guard x.count == 32, y.count == 32 else {
            throw COSEError.invalidPointLength
        }
        var raw = Data(capacity: 1 + 32 + 32)
        raw.append(0x04) // uncompressed
        raw.append(x)
        raw.append(y)
        return try P256.Signing.PublicKey(x963Representation: raw)
    }
}

// MARK: - Parser

extension COSEKey {
    /// Parse a COSE_Key (CBOR map) as per RFC8152 §7.4 for EC2 keys.
    static func parse(from cose: Data) throws -> COSEKey {
        var off = 0

        // Root must be a definite-length map
        let (major, _, headLen, len) = try CBORReader.readHead(cose, at: off)
        guard major == .map else { throw COSEError.unexpectedType("root not a map") }
        guard len >= 0 else { throw COSEError.unsupported("indefinite-length map") }
        off += headLen

        // Accumulators
        var kty: Int?
        var alg: Int?
        var crv: Int?
        var x: Data?
        var y: Data?

        // Iterate pairs
        for _ in 0..<Int(len) {
            // keys are ints in COSE_Key
            let (keyInt, nextAfterKey) = try readInt(in: cose, from: off)
            off = nextAfterKey

            switch keyInt {
            case 1: // kty -> int
                let (v, next) = try readInt(in: cose, from: off)
                kty = v
                off = next

            case 3: // alg -> int
                let (v, next) = try readInt(in: cose, from: off)
                alg = v
                off = next

            case -1: // crv -> int
                let (v, next) = try readInt(in: cose, from: off)
                crv = v
                off = next

            case -2: // x -> bstr
                let (b, next) = try readByteString(in: cose, from: off)
                x = b
                off = next

            case -3: // y -> bstr
                let (b, next) = try readByteString(in: cose, from: off)
                y = b
                off = next

            default:
                // we don't care about other entries; skip value
                off = try CBORReader.skipItem(in: cose, from: off)
            }
        }

        // Validate presence
        guard let ktyv = kty, let crvv = crv, let xv = x, let yv = y else {
            throw COSEError.missingRequiredField
        }

        // Validate kty/crv
        guard ktyv == COSEKey.Kty.ec2.rawValue else {
            throw COSEError.unsupported("kty=\(ktyv) (expected EC2=2)")
        }
        guard crvv == COSEKey.Crv.p256.rawValue else {
            throw COSEError.unsupported("crv=\(crvv) (expected P-256=1)")
        }

        // If alg is present, ensure ES256
        var algEnum: COSEKey.Alg? = nil
        if let av = alg {
            guard av == COSEKey.Alg.es256.rawValue else {
                throw COSEError.unsupported("alg=\(av) (expected ES256=-7)")
            }
            algEnum = .es256
        }

        return COSEKey(
            kty: .ec2,
            alg: algEnum,
            crv: .p256,
            x: xv,
            y: yv
        )
    }
}

// MARK: - Low-level CBOR helpers (int / bstr)

private func readInt(in buf: Data, from offset: Int) throws -> (Int, Int) {
    let (major, _, hlen, val) = try CBORReader.readHead(buf, at: offset)
    switch major {
    case .unsigned:
        return (Int(val), offset + hlen)
    case .negative:
        // CBOR negative ints: value = -1 - n
        return (Int(-1 - val), offset + hlen)
    default:
        throw COSEError.unexpectedType("int key/value expected, got major \(major)")
    }
}

private func readByteString(in buf: Data, from offset: Int) throws -> (Data, Int) {
    let (major, _, hlen, len) = try CBORReader.readHead(buf, at: offset)
    guard major == .byteString else { throw COSEError.unexpectedType("byte string expected") }
    guard len >= 0 else { throw COSEError.unsupported("indefinite-length byte string") }
    let start = offset + hlen
    let end = start + Int(len)
    try CBORReader.ensureRange(start..<end, in: buf)
    return (buf[start..<end], end)
}

// MARK: - Errors

enum COSEError: Error, LocalizedError {
    case unexpectedType(String)
    case unsupported(String)
    case missingRequiredField
    case invalidPointLength
    case corrupt(String)

    var errorDescription: String? {
        switch self {
        case .unexpectedType(let s): return "COSE unexpected type: \(s)"
        case .unsupported(let s):    return "COSE unsupported: \(s)"
        case .missingRequiredField:  return "COSE missing required field"
        case .invalidPointLength:    return "COSE EC point must have 32-byte X and Y"
        case .corrupt(let s):        return "COSE corrupt: \(s)"
        }
    }
}

// MARK: - Small Data slice convenience

private extension Data {
    subscript(range: Range<Int>) -> Data { self.subdata(in: range) }
}
