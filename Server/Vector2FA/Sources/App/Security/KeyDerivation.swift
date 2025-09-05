//  KeyDerivation.swift
//  Vector2FA
//
//  Shared helpers for deriving symmetric keys (HKDF, PBKDF2, etc.)
//  Built on top of swift-crypto (CryptoKit).
//

import Foundation
import CryptoKit

enum KeyDerivation {
    /// HKDF-SHA256 -> returns raw key bytes (`length` bytes)
    static func hkdfSHA256(ikm: Data, salt: Data = Data(), info: Data = Data(), length: Int) -> Data {
        let ikmKey = SymmetricKey(data: ikm)
        let derived = HKDF<SHA256>.deriveKey(
            inputKeyMaterial: ikmKey,
            salt: salt,
            info: info,
            outputByteCount: length
        )
        // Extract raw bytes out of SymmetricKey
        return derived.withUnsafeBytes { Data($0) }
    }

    /// Raw SHA256 digest of data.
    static func sha256(_ data: Data) -> Data {
        Data(SHA256.hash(data: data))
    }
}
