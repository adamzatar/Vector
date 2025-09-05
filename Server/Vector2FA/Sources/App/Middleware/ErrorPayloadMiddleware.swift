//
//  ErrorPayloadMiddleware.swift
//  Vector2FA
//
//  Uniform JSON error responses with request correlation.
//  Register in configure.swift BEFORE routes:
//      app.middleware.use(ErrorPayloadMiddleware())
//

import Vapor
import Logging

/// The wire format for error responses.
struct ErrorPayload: Content {
    let status: Int
    let error: String
    let reason: String?
    let requestID: String?
    let path: String
    let method: String
}

struct ErrorPayloadMiddleware: AsyncMiddleware {
    func respond(to req: Request, chainingTo next: AsyncResponder) async throws -> Response {
        do {
            let res = try await next.respond(to: req)
            // Ensure the request ID header is present on all responses
            if res.headers.first(name: .xRequestID) == nil, let rid = currentRequestID(from: req) {
                res.headers.replaceOrAdd(name: .xRequestID, value: rid)
            }
            return res
        } catch {
            return try await handle(error: error, on: req)
        }
    }

    // MARK: - Error mapping

    private func handle(error: Error, on req: Request) async throws -> Response {
        let status: HTTPResponseStatus
        let reason: String?
        let codeString: String

        if let abort = error as? AbortError {
            status = abort.status
            reason = abort.reason.isEmpty ? nil : abort.reason
            codeString = abort.status.reasonPhrase
        } else {
            status = .internalServerError
            reason = Environment.get("VECTOR_DEBUG_ERRORS") != nil ? String(describing: error) : nil
            codeString = "Internal Server Error"
        }

        // Compose payload
        let rid = currentRequestID(from: req)
        let payload = ErrorPayload(
            status: Int(status.code),
            error: codeString,
            reason: reason,
            requestID: rid,
            path: req.url.string,
            method: req.method.rawValue
        )

        // Log once, with structured metadata (use subscript API — no `.metadata` property)
        var logger = req.logger
        if let rid { logger[metadataKey: "req-id"] = .string(rid) }
        logger[metadataKey: "path"] = .string(req.url.string)
        logger[metadataKey: "status"] = .string(String(status.code))
        logger.error("request failed")

        // Negotiate: JSON by default; text as fallback
        let res = Response(status: status)
        if prefersJSON(req) {
            try res.content.encode(payload, as: .json)
            res.headers.replaceOrAdd(name: .contentType, value: "application/json; charset=utf-8")
        } else {
            let line = "\(payload.status) \(payload.error)" + (reason != nil ? " — \(reason!)" : "")
            res.body = .init(string: line + (rid != nil ? " [\(rid!)]" : ""))
            res.headers.replaceOrAdd(name: .contentType, value: "text/plain; charset=utf-8")
        }

        // Mirror req-id header
        if let rid { res.headers.replaceOrAdd(name: .xRequestID, value: rid) }

        return res
    }

    // MARK: - Helpers

    /// Cheap heuristic to decide JSON vs text for clients that didn’t set Accept.
    private func prefersJSON(_ req: Request) -> Bool {
        if let accept = req.headers.first(name: .accept)?.lowercased(),
           accept.contains("application/json") || accept.contains("*/*") {
            return true
        }
        // Treat API-like requests as JSON by default.
        return true
    }

    /// Pull the request ID from logger metadata (set by RequestIDMiddleware) or headers.
    private func currentRequestID(from req: Request) -> String? {
        if let mv = req.logger[metadataKey: "req-id"], case let .string(v) = mv {
            return v
        }
        if let header = req.headers.first(name: .xRequestID) {
            return header
        }
        // Prefer RequestIDMiddleware to generate the ID.
        return nil
    }
}

// MARK: - Header conveniences

private extension HTTPHeaders.Name {
    static let xRequestID = HTTPHeaders.Name("X-Request-ID")
}
