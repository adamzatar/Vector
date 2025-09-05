//
//  XCTestManifests.swift
//  Vector2FA
//
//  Auto-generated Linux test manifest.
//  Ensures all XCTestCase subclasses are included in `allTests` for SwiftPM.
//

import XCTest

#if !canImport(ObjectiveC)

public func allTests() -> [XCTestCaseEntry] {
    return [
        testCase(CryptoBoxTests.allTests),
        testCase(Base32Tests.allTests),
        testCase(RoutesAuthTests.allTests),
        testCase(EmailAuthTests.allTests),
        testCase(RateLimitTests.allTests),
        testCase(APNSSenderTests.allTests),
    ]
}

#endif
