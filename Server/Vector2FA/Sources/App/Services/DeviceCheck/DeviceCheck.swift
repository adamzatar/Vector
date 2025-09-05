//
//  DeviceCheck.swift
//  Vector2FA
//
//  Minimal DeviceCheck verifier seam.
//  - In development: returns a deterministic score (defaults to 100) so you can build & test.
//  - In production: returns 0 unless you wire a real verifier (we’ll add JWT auth + Apple API later).
//
//  Usage:
//    let score = try await DeviceCheck.verify(token: r.deviceCheckToken, on: req)
//
//  Env knobs:
//    DEV_DC_FAKE_SCORE   -> integer 0...100 (dev-only)
//

import Vapor

public enum DeviceCheck {
    /// Verify a DeviceCheck token and return a "trust score" (0...100).
    /// This is a stub that keeps the system compiling and lets you test flows.
    /// We’ll swap in a real Apple verification (JWT + /v1/query_two_bits) when ready.
    public static func verify(token: String, on req: Request) async throws -> Int {
        let env = req.application.environment

        // 1) Quick sanity on input (non-empty token).
        guard !token.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            req.logger.warning("DeviceCheck: empty token received")
            return 0
        }

        // 2) Development mode: return configured fake score (default 100).
        if env != .production {
            let fake = Environment.get("DEV_DC_FAKE_SCORE").flatMap(Int.init) ?? 100
            let clamped = max(0, min(100, fake))
            req.logger.debug("DeviceCheck(dev): returning fake score \(clamped)")
            return clamped
        }

        // 3) Production placeholder: until we wire Apple’s API, be conservative.
        //    Returning 0 marks device as untrusted; auth/begin will prefer trusted devices.
        req.logger.error("DeviceCheck(prod): real verification not wired yet; returning 0")
        return 0
    }
}
