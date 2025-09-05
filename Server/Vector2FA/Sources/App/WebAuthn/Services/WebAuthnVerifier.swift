//  Sources/App/WebAuthn/Services/WebAuthnVerifier.swift
//  Vector2FA
//
//  WebAuthnVerifier – safe, alignment-proof parsing.
//
//  Registration (attestation "none")
//  Authentication (assertion, ES256)
//
//  NOTE: All integer reads from Data use byte-by-byte helpers (no unaligned loads).

import Vapor
import Crypto
import Foundation

// MARK: - Results

struct AttestationResult: Sendable {
    let credentialId: Data
    let publicKeyCOSE: Data
    let alg: Int
    let aaguid: UUID?
    let signCount: Int64
    let uv: Bool
}

struct AssertionResult: Sendable {
    let newSignCount: Int64
    let uv: Bool
}

// MARK: - Verifier

struct WebAuthnVerifier: Sendable {

    // MARK: Registration ("webauthn.create") — attestation fmt "none"
    func verifyAttestationNone(
        rpId: String,
        origin: String,
        clientDataJSON: Data,
        attestationObject: Data,
        requireUserVerification: Bool,
        expectedChallenge: Data? = nil
    ) throws -> AttestationResult {

        // 1) clientDataJSON
        let cdata = try decodeClientDataJSON(clientDataJSON)
        guard cdata.type == "webauthn.create" else {
            throw Abort(.badRequest, reason: "clientDataJSON.type must be webauthn.create")
        }
        try assertOriginMatches(expected: origin, got: cdata.origin)
        if let expectedChallenge {
            try assertChallengeMatches(expected: expectedChallenge, gotB64url: cdata.challenge)
        }

        // 2) Extract authenticatorData from attestationObject (CBOR)
        let authData = try CBORWebAuthn.extractAuthData(fromAttestationObject: attestationObject)

        // 3) Parse authenticatorData
        let parsed = try parseAuthenticatorData(authData)

        // rpIdHash
        let rpHash = Hashing.sha256(rpId)
        guard parsed.rpIdHash == rpHash else {
            throw Abort(.unauthorized, reason: "rpIdHash mismatch")
        }

        // Flags
        guard parsed.flags.up else {
            throw Abort(.unauthorized, reason: "User presence (UP) not set")
        }
        if requireUserVerification, parsed.flags.uv == false {
            throw Abort(.unauthorized, reason: "User verification (UV) required by policy")
        }

        // Attested cred data must be present at registration
        guard let att = parsed.attested else {
            throw Abort(.badRequest, reason: "Missing attested credential data")
        }

        // Extract artifacts
        let aaguid = uuidFrom16(att.aaguid)
        let credId = att.credentialId
        let publicKeyCOSE = att.publicKeyCOSE

        // Determine alg from COSE (default to ES256 if absent)
        if let cose = try? COSEKey.parse(from: publicKeyCOSE) {
            let algInt = cose.alg?.rawValue ?? -7
            return AttestationResult(
                credentialId: credId,
                publicKeyCOSE: publicKeyCOSE,
                alg: algInt,
                aaguid: aaguid,
                signCount: Int64(parsed.signCount),
                uv: parsed.flags.uv
            )
        } else {
            return AttestationResult(
                credentialId: credId,
                publicKeyCOSE: publicKeyCOSE,
                alg: -7,
                aaguid: aaguid,
                signCount: Int64(parsed.signCount),
                uv: parsed.flags.uv
            )
        }
    }

    // MARK: Authentication ("webauthn.get") — ES256 assertion
    func verifyAssertion(
        rpId: String,
        origin: String,
        credentialId: Data,
        clientDataJSON: Data,
        authenticatorData: Data,
        signature: Data,
        publicKeyCOSE: Data,
        previousSignCount: Int,
        requireUserVerification: Bool,
        expectedChallenge: Data? = nil
    ) throws -> AssertionResult {

        // 1) clientDataJSON
        let cdata = try decodeClientDataJSON(clientDataJSON)
        guard cdata.type == "webauthn.get" else {
            throw Abort(.badRequest, reason: "clientDataJSON.type must be webauthn.get")
        }
        try assertOriginMatches(expected: origin, got: cdata.origin)
        if let expectedChallenge {
            try assertChallengeMatches(expected: expectedChallenge, gotB64url: cdata.challenge)
        }

        // 2) Parse authenticatorData
        let parsed = try parseAuthenticatorData(authenticatorData)

        // rpIdHash
        let rpHash = Hashing.sha256(rpId)
        guard parsed.rpIdHash == rpHash else {
            throw Abort(.unauthorized, reason: "rpIdHash mismatch")
        }

        // Flags
        guard parsed.flags.up else {
            throw Abort(.unauthorized, reason: "User presence (UP) not set")
        }
        if requireUserVerification, parsed.flags.uv == false {
            throw Abort(.unauthorized, reason: "User verification (UV) required by policy")
        }

        // If attested block present during auth (rare), ensure credId matches expectation
        if let att = parsed.attested, att.credentialId != credentialId {
            throw Abort(.unauthorized, reason: "Credential ID mismatch")
        }

        // 3) Signature verification — ES256 only for MVP
        let cose = try COSEKey.parse(from: publicKeyCOSE)
        guard cose.alg?.rawValue == -7 else {
            throw Abort(.unsupportedMediaType, reason: "Only ES256 is supported at this time")
        }
        let p256 = try cose.toP256PublicKey()

        // message = authenticatorData || SHA256(clientDataJSON)
        let clientHash = SHA256.hash(data: clientDataJSON)
        var signed = Data()
        signed.reserveCapacity(authenticatorData.count + 32)
        signed.append(authenticatorData)
        signed.append(contentsOf: clientHash)

        let sig = try P256.Signing.ECDSASignature(derRepresentation: signature)
        let digest = SHA256.hash(data: signed)
        guard p256.isValidSignature(sig, for: digest) else {
            throw Abort(.unauthorized, reason: "Invalid assertion signature")
        }

        return AssertionResult(
            newSignCount: Int64(parsed.signCount),
            uv: parsed.flags.uv
        )
    }
}

// MARK: - clientDataJSON decoding

private struct ClientDataJSON: Decodable {
    let type: String
    let challenge: String
    let origin: String
    let crossOrigin: Bool?
}

private func decodeClientDataJSON(_ data: Data) throws -> ClientDataJSON {
    do {
        return try JSONDecoder().decode(ClientDataJSON.self, from: data)
    } catch {
        throw Abort(.badRequest, reason: "Invalid clientDataJSON: \(error)")
    }
}

private func assertChallengeMatches(expected: Data, gotB64url: String) throws {
    let got = try Base64URL.decode(gotB64url)
    guard expected == got else {
        throw Abort(.unauthorized, reason: "Challenge mismatch")
    }
}

private func assertOriginMatches(expected: String, got: String) throws {
    guard expected == got else {
        throw Abort(.unauthorized, reason: "Origin mismatch")
    }
}

// MARK: - authenticatorData parsing (spec §6)

// Safe integer readers
@inline(__always)
private func readUInt16BE(_ data: Data, _ offset: Int) throws -> (value: UInt16, next: Int) {
    guard data.count >= offset + 2 else { throw Abort(.badRequest, reason: "authenticatorData truncated (u16)") }
    let b0 = UInt16(data[offset])
    let b1 = UInt16(data[offset + 1])
    return ((b0 << 8) | b1, offset + 2)
}

@inline(__always)
private func readUInt32BE(_ data: Data, _ offset: Int) throws -> (value: UInt32, next: Int) {
    guard data.count >= offset + 4 else { throw Abort(.badRequest, reason: "authenticatorData truncated (u32)") }
    let b0 = UInt32(data[offset])
    let b1 = UInt32(data[offset + 1])
    let b2 = UInt32(data[offset + 2])
    let b3 = UInt32(data[offset + 3])
    return ((b0 << 24) | (b1 << 16) | (b2 << 8) | b3, offset + 4)
}

private struct AuthFlags: Sendable {
    let up: Bool   // 0x01
    let uv: Bool   // 0x04
    let at: Bool   // 0x40
    let ed: Bool   // 0x80
    init(_ b: UInt8) {
        up = (b & 0x01) != 0
        uv = (b & 0x04) != 0
        at = (b & 0x40) != 0
        ed = (b & 0x80) != 0
    }
}

private struct AttestedCredentialData: Sendable {
    let aaguid: Data        // 16 bytes
    let credentialId: Data  // variable
    let publicKeyCOSE: Data // CBOR
}

private struct ParsedAuthData: Sendable {
    let rpIdHash: Data
    let flags: AuthFlags
    let signCount: UInt32
    let attested: AttestedCredentialData?
}

private func parseAuthenticatorData(_ data: Data) throws -> ParsedAuthData {
    var off = 0

    // rpIdHash (32)
    guard data.count >= off + 32 else {
        throw Abort(.badRequest, reason: "authenticatorData truncated (rpIdHash)")
    }
    let rpIdHash = data[off ..< off + 32]; off += 32

    // flags (1)
    guard data.count >= off + 1 else {
        throw Abort(.badRequest, reason: "authenticatorData truncated (flags)")
    }
    let flags = AuthFlags(data[off]); off += 1

    // signCount (4, BE) — safe read
    let (signCount, nextOff) = try readUInt32BE(data, off); off = nextOff

    var attested: AttestedCredentialData? = nil
    if flags.at {
        // AAGUID (16)
        guard data.count >= off + 16 else {
            throw Abort(.badRequest, reason: "authenticatorData truncated (AAGUID)")
        }
        let aaguid = data[off ..< off + 16]; off += 16

        // credId length (2, BE) — safe read
        let (idLenU16, nextOff2) = try readUInt16BE(data, off); off = nextOff2
        let idLen = Int(idLenU16)

        // credId
        guard idLen > 0, data.count >= off + idLen else {
            throw Abort(.badRequest, reason: "authenticatorData truncated (credId)")
        }
        let credId = data[off ..< off + idLen]; off += idLen

        // COSE_Key (CBOR item)
        let (coseSlice, newOff) = try CBORReader.readOneItemBytes(in: data, from: off)
        off = newOff

        attested = AttestedCredentialData(
            aaguid: Data(aaguid),
            credentialId: Data(credId),
            publicKeyCOSE: coseSlice
        )
    }

    // If extensions flag set, ensure one CBOR item parses (skip content)
    if flags.ed {
        _ = try CBORReader.readOneItemBytes(in: data, from: off)
    }

    return ParsedAuthData(
        rpIdHash: Data(rpIdHash),
        flags: flags,
        signCount: signCount,
        attested: attested
    )
}

// MARK: - Small helpers

private func uuidFrom16(_ data: Data) -> UUID? {
    guard data.count == 16 else { return nil }
    let tuple: uuid_t = (
        data[0],  data[1],  data[2],  data[3],
        data[4],  data[5],  data[6],  data[7],
        data[8],  data[9],  data[10], data[11],
        data[12], data[13], data[14], data[15]
    )
    return UUID(uuid: tuple)
}
