//
//  Base32Tests.swift
//  Vector2FA
//

import XCTest
@testable import App

final class Base32Tests: XCTestCase {

    // MARK: - RFC 4648 canonical vectors (decode)

    func testRFC4648_Canonical() throws {
        // Pairs of (Base32, original ASCII)
        let vectors: [(String, String)] = [
            ("",                                  ""),
            ("MY======",                           "f"),
            ("MZXQ====",                           "fo"),
            ("MZXW6===",                           "foo"),
            ("MZXW6YQ=",                           "foob"),
            ("MZXW6YTB",                           "fooba"),
            ("MZXW6YTBOI======",                   "foobar"),
        ]

        for (b32, ascii) in vectors {
            let out = b32.base32DecodedData()
            XCTAssertNotNil(out, "Decoding failed for \(b32)")
            XCTAssertEqual(String(data: out!, encoding: .utf8), ascii, "Decoded mismatch for \(b32)")
        }
    }

    // MARK: - Case-insensitive

    func testLowercaseAccepted() throws {
        let b32 = "mzxw6ytboi======" // "foobar" in lowercase
        let out = b32.base32DecodedData()
        XCTAssertNotNil(out)
        XCTAssertEqual(String(data: out!, encoding: .utf8), "foobar")
    }

    // MARK: - Padding optional

    func testPaddingOptional() throws {
        // Same as "foobar" but without '='
        let b32NoPad = "MZXW6YTBOI"
        let out = b32NoPad.base32DecodedData()
        XCTAssertNotNil(out)
        XCTAssertEqual(String(data: out!, encoding: .utf8), "foobar")
    }

    // MARK: - Whitespace / hyphens / underscores ignored

    func testWhitespaceHyphenUnderscoreIgnored() throws {
        // Insert spaces, tabs, newlines, hyphens, underscores.
        let noisy = " M Z XW6Y\tTB-OI__==\n==== "
        let out = noisy.base32DecodedData()
        XCTAssertNotNil(out)
        XCTAssertEqual(String(data: out!, encoding: .utf8), "foobar")
    }

    // MARK: - Empty input returns empty data (not nil)

    func testEmptyInput() throws {
        let out = "".base32DecodedData()
        XCTAssertNotNil(out)
        XCTAssertEqual(out, Data(), "Empty string should decode to empty Data")
    }

    // MARK: - Invalid characters are rejected

    func testInvalidCharacterFails() throws {
        // '8' is not part of Base32 alphabet (valid digits: 2-7)
        let invalid = "MZXW6YTB8I======" // inject '8'
        XCTAssertNil(invalid.base32DecodedData(), "Invalid character should yield nil")
    }

    // MARK: - Non-zero leftover bits rejected

    func testNonZeroLeftoverBitsFail() throws {
        // Craft a string that leaves non-zero leftover bits.
        // "A" -> value 0, which would pass; choose a character that leaves non-zero remainder.
        // "C" -> value 2 (binary 00010). Single symbol => 5 bits -> leftover must be zero to form 8-bit byte; ours checks remaining != 0 => nil.
        let suspicious = "C" // not enough to form a byte; leftover bits non-zero
        XCTAssertNil(suspicious.base32DecodedData(), "Non-zero leftover bits should cause nil")
    }
}
