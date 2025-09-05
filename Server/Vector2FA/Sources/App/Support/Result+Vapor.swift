//
//  Result+Vapor.swift
//  Vector2FA
//
//  Small niceties for turning Results/Errors into Vapor-friendly values,
//  plus a couple of convenience helpers.
//

import Vapor

// MARK: - Result → HTTPStatus / Response

public extension Result where Success == HTTPStatus, Failure == Error {
    /// Convert a `Result<HTTPStatus, Error>` into a `Response`.
    func asResponse(on req: Request) -> Response {
        switch self {
        case .success(let status):
            return Response(status: status)
        case .failure(let error):
            // Let Vapor turn it into the right HTTP status/body via AbortError if available.
            return req.response(error)
        }
    }

    /// Unwrap or throw—handy for piping through async handlers.
    func orThrow() throws -> HTTPStatus {
        switch self {
        case .success(let status): return status
        case .failure(let error): throw error
        }
    }
}

public extension Request {
    /// Build a Response from any Error using Vapor’s error middleware semantics.
    func response(_ error: Error) -> Response {
        let headers: HTTPHeaders = {
            var h = HTTPHeaders()
            h.replaceOrAdd(name: .contentType, value: "application/json; charset=utf-8")
            return h
        }()

        if let abort = error as? AbortError {
            let payload = ["error": abort.reason]
            let data = (try? JSONEncoder().encode(payload)) ?? Data()
            return Response(status: abort.status, headers: headers, body: .init(data: data))
        } else {
            let payload = ["error": "Internal Server Error"]
            let data = (try? JSONEncoder().encode(payload)) ?? Data()
            return Response(status: .internalServerError, headers: headers, body: .init(data: data))
        }
    }
}

// MARK: - Tiny quality-of-life helpers

public extension EventLoopFuture where Value == HTTPStatus {
    /// Map status futures into plain `Response`s (useful in routes returning `EventLoopFuture<Response>`).
    func asResponse(on req: Request) -> EventLoopFuture<Response> {
        self.map { Response(status: $0) }
    }
}

public extension Request {
    /// Quickly log a warning and return a 429 when rate limited (used by our RateLimitMiddleware).
    func tooManyRequests(reason: String? = nil) -> Response {
        if let reason { self.logger.warning("429: \(reason)") }
        let headers = HTTPHeaders([("Retry-After", "60")])
        return Response(status: .tooManyRequests, headers: headers)
    }
}
