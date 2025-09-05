//
//  Base32.swift
//  Vector2FA
//
//  RFC 4648 Base32 encode/decode used for TOTP secrets.
//  - Encoding uses uppercase alphabet without padding by default.
//  - Decoder is lenient: ignores whitespace, hyphens, and '=' padding,
//    accepts lowercase, and validates trailing partial groups.
//

import Foundation

enum Base32 {
    // RFC 4648 alphabet
    private static let alphabet: [Character] = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ234567")

    // Map each character (upper & lower case) to its 5-bit value.
    private static let alphabetMap: [Character: UInt8] = {
        var map: [Character: UInt8] = [:]
        for (i, ch) in alphabet.enumerated() { map[ch] = UInt8(i) }
        // Accept lowercase too.
        for (i, ch) in alphabet.enumerated() { map[Character(ch.lowercased())] = UInt8(i) }
        return map
    }()

    /// Encode bytes to Base32 (uppercase, no padding).
    static func encode(_ data: Data) -> String {
        guard !data.isEmpty else { return "" }

        var output = String()
        output.reserveCapacity((data.count * 8 + 4) / 5)

        var buffer: UInt32 = 0
        var bitsInBuffer: Int = 0

        for byte in data {
            buffer = (buffer << 8) | UInt32(byte)
            bitsInBuffer += 8

            while bitsInBuffer >= 5 {
                let idx = Int((buffer >> UInt32(bitsInBuffer - 5)) & 0b11111)
                output.append(alphabet[idx])
                bitsInBuffer -= 5
            }
        }

        if bitsInBuffer > 0 {
            let idx = Int((buffer << UInt32(5 - bitsInBuffer)) & 0b11111)
            output.append(alphabet[idx])
        }

        return output
    }

    /// Decode a Base32 string. Returns `nil` if invalid.
    /// Accepts inputs with/without padding, mixed case, spaces, and hyphens.
    static func decode(_ string: String) -> Data? {
        // Strip whitespace, hyphens, and padding
        let filtered = string.filter { ch in
            if ch == "=" || ch == " " || ch == "\n" || ch == "\r" || ch == "\t" || ch == "-" { return false }
            return true
        }
        guard !filtered.isEmpty else { return Data() }

        var buffer: UInt32 = 0
        var bitsInBuffer = 0
        var bytes = [UInt8]()
        bytes.reserveCapacity(filtered.count * 5 / 8)

        for ch in filtered {
            guard let val = alphabetMap[ch] else { return nil }
            buffer = (buffer << 5) | UInt32(val)
            bitsInBuffer += 5

            if bitsInBuffer >= 8 {
                bitsInBuffer -= 8
                let byte = UInt8((buffer >> UInt32(bitsInBuffer)) & 0xFF)
                bytes.append(byte)
            }
        }

        // If we end with leftover bits that aren't zeroed padding, it's invalid.
        if bitsInBuffer > 0 {
            let mask: UInt32 = (1 << bitsInBuffer) - 1
            if (buffer & mask) != 0 {
                return nil
            }
        }

        return Data(bytes)
    }
}

// MARK: - Convenience for routes

public extension String {
    /// Lenient Base32 decode helper used by routes.
    /// - Ignores spaces, hyphens, underscores; padding optional.
    /// - Accepts lower/upper case.
    func base32DecodedData() -> Data? {
        let cleaned = self
            .replacingOccurrences(of: " ", with: "")
            .replacingOccurrences(of: "-", with: "")
            .replacingOccurrences(of: "_", with: "")
            .uppercased()
        return Base32.decode(cleaned)
    }
}
