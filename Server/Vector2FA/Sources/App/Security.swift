//
//  Security.swift
//  Vector2FA
//
//  Purpose:
//  - Keep tiny, generic security helpers that do NOT duplicate CryptoBox or Base32.
//  - The canonical cryptographic primitives live in Sources/App/CryptoBox.swift.
//  - The canonical Base32 decoder lives in Sources/App/Support/Base32.swift.
//
//  This file is intentionally minimal to avoid symbol collisions.
//

import Foundation
import Vapor

// MARK: - Security Utilities (tiny helpers, no overlap with CryptoBox)

/// Lightweight helpers for logging and environment safety.
/// Keep this namespace small; if a helper grows, promote it to its own file.
enum SecurityUtils {

    /// Masks sensitive values for logs by keeping the first/last few characters.
    /// Example: "abcd1234efgh" -> "abcd••••••efgh"
    static func masked(_ value: String, keepHead: Int = 4, keepTail: Int = 4) -> String {
        guard value.count > keepHead + keepTail, keepHead >= 0, keepTail >= 0 else { return String(repeating: "•", count: max(1, value.count)) }
        let head = value.prefix(keepHead)
        let tail = value.suffix(keepTail)
        let middleCount = value.count - keepHead - keepTail
        return "\(head)\(String(repeating: "•", count: middleCount))\(tail)"
    }

    /// Returns a copy of headers with common secrets masked for safe logging.
    static func maskedHeaders(_ headers: HTTPHeaders) -> HTTPHeaders {
        var copy = headers
        for name in ["Authorization", "X-Auth-Token", "X-API-Key", "Proxy-Authorization"] {
            if let raw = copy.first(name: name) {
                copy.replaceOrAdd(name: name, value: masked(raw))
            }
        }
        return copy
    }

    /// Validates that required environment variables are present.
    /// Returns the list of missing keys (empty means all present).
    static func missingEnv(_ keys: [String]) -> [String] {
        keys.filter { Environment.get($0)?.isEmpty ?? true }
    }
}

// MARK: - Request logging helpers (small, optional sugar)

extension Request {
    /// Adds basic request context to logs (method, path, request-id if present).
    func logContext() {
        let rid = headers.first(name: "X-Request-ID") ?? "-"
        logger.info("REQ \(self.method.rawValue) \(self.url.path) rid=\(rid)")
    }

    /// Safe log of incoming headers with common secrets masked.
    func logHeaders(maskSecrets: Bool = true) {
        let h = maskSecrets ? SecurityUtils.maskedHeaders(self.headers) : self.headers
        logger.debug("Headers: \(Array(h))")
    }
}

// NOTE:
// - Do NOT define `CryptoBox` here.
// - Do NOT define Base32 here.
// Keep this file focused on tiny, generic helpers only.
