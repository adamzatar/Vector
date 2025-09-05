//
//  Logger+Context.swift
//  Vector2FA
//
//  Lightweight helpers to put consistent context into logs.
//  - req.logContext(): stamps request ID, path, method, and basic peer info.
//  - req.logHeaders(): logs a scrubbed view of headers (never logs secrets).
//
//  Notes:
//  • Cooperates with RequestIDMiddleware (re-uses X-Request-ID if present).
//  • Safe to call multiple times; idempotent metadata updates.
//  • Intentionally does NOT parse/force domain models to avoid coupling.
//

import Vapor

// MARK: - Request metadata helpers

public extension Request {
    /// Ensures a request ID exists and returns it (uses header, otherwise generates).
    var requestID: String {
        if let existing = headers.first(name: "X-Request-ID") {
            return existing
        } else {
            let id = UUID().uuidString
            headers.replaceOrAdd(name: "X-Request-ID", value: id)
            return id
        }
    }

    /// Adds standard request context into the logger metadata (idempotent).
    @discardableResult
    func logContext(
        userID: UUID? = nil,
        challengeID: UUID? = nil,
        deviceID: UUID? = nil,
        extra: [String: String] = [:]
    ) -> String {
        let id = requestID

        // base context
        logger[metadataKey: "req-id"] = .string(id)
        logger[metadataKey: "method"] = .string(self.method.rawValue)
        logger[metadataKey: "path"]   = .string(self.url.path)

        // peer info (if available)
        if let peer = self.remoteAddress?.ipAddress {
            logger[metadataKey: "ip"] = .string(peer)
        }

        // optional domain context
        if let u = userID { logger[metadataKey: "user"] = .string(u.uuidString) }
        if let c = challengeID { logger[metadataKey: "challenge"] = .string(c.uuidString) }
        if let d = deviceID { logger[metadataKey: "device"] = .string(d.uuidString) }

        // any extra keys
        for (k, v) in extra { logger[metadataKey: k] = .string(v) }

        logger.debug("context bound")
        return id
    }

    /// Logs a sanitized snapshot of selected headers for debugging.
    func logHeaders(sample keys: [String] = []) {
        var safe: [(String, String)] = []

        // If caller provides a sample list, capture only those (case-insensitive).
        if !keys.isEmpty {
            let lower = Set(keys.map { $0.lowercased() })
            for (name, value) in headers {
                if lower.contains(name.lowercased()) {
                    safe.append((name, scrubbedHeader(name: name, value: value)))
                }
            }
        } else {
            // Otherwise capture a small, safe default set.
            let defaults = Set([
                "x-request-id", "user-agent", "accept", "accept-language",
                "content-type", "content-length"
            ])
            for (name, value) in headers {
                if defaults.contains(name.lowercased()) {
                    safe.append((name, scrubbedHeader(name: name, value: value)))
                }
            }
        }

        let pretty = safe.map { "\($0.0): \($0.1)" }.joined(separator: " | ")
        logger.debug("headers: \(pretty)")
    }

    /// Redacts sensitive header values.
    private func scrubbedHeader(name: String, value: String) -> String {
        switch name.lowercased() {
        case "authorization",
             "cookie",
             "set-cookie",
             "x-api-key",
             "x-auth-token",
             "x-amz-security-token":
            return "REDACTED"
        default:
            return value
        }
    }
}
