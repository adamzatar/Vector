//  RequestIDMiddleware.swift
//  Vector2FA
//
//  Middleware that ensures every request has a request ID.
//  - Injects/propagates `X-Request-ID` header
//  - Attaches it to logs as `req-id` metadata
//  - Returns it in the response headers
//

import Vapor

struct RequestIDMiddleware: AsyncMiddleware, Sendable {
    private static let headerName = HTTPHeaders.Name("X-Request-ID")

    func respond(to req: Request, chainingTo next: AsyncResponder) async throws -> Response {
        // Prefer client-provided header, otherwise generate one.
        let incoming = req.headers.first(name: Self.headerName)
        let id = (incoming?.isEmpty == false ? incoming : nil) ?? UUID().uuidString

        // Stamp into logger metadata so downstream logs correlate.
        req.logger[metadataKey: "req-id"] = .string(id)

        // Continue down the chain.
        let base = try await next.respond(to: req)

        // Instead of mutating in-place, overlay the header immutably.
        var headers = base.headers
        headers.replaceOrAdd(name: Self.headerName, value: id)
        return Response(status: base.status, headers: headers, body: base.body)
    }
}
