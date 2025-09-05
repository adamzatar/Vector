//  RateLimitMiddleware.swift
//  Vector2FA
//
//  Lightweight, in-memory, sliding-window rate limiter.
//  Single-process only. For multi-node, back this with Redis later.
//

import Vapor

public final class RateLimitMiddleware: AsyncMiddleware, Sendable {

    // MARK: - Shared store (actor-isolated)

    private struct Bucket: Sendable {
        var count: Int
        var windowStart: Date
    }

    /// Actor that owns all bucket state to satisfy Swift 6 Sendable rules.
    private actor Store {
        private var buckets: [String: Bucket] = [:]

        /// Apply one hit for `key`, returning allowance + remaining + window reset time.
        func hit(
            key: String,
            now: Date,
            window: TimeInterval,
            maxRequests: Int
        ) -> (allowed: Bool, remaining: Int, resetAt: Date) {
            var b = buckets[key] ?? Bucket(count: 0, windowStart: now)

            // Reset window if expired
            if now.timeIntervalSince(b.windowStart) >= window {
                b.count = 0
                b.windowStart = now
            }

            let resetAt = b.windowStart.addingTimeInterval(window)

            if b.count < maxRequests {
                b.count += 1
                buckets[key] = b
                let remaining = maxRequests - b.count
                return (true, remaining, resetAt)
            } else {
                // Keep the bucket so the reset time is stable
                buckets[key] = b
                return (false, 0, resetAt)
            }
        }
    }

    /// One shared store per-process.
    private static let store = Store()

    // MARK: - Config

    public struct Policy: Sendable {
        /// Sliding window length in seconds.
        public let windowSeconds: Int
        /// Maximum allowed requests within the window for a given key.
        public let maxRequests: Int
        /// A name shown in headers/logs (e.g., "auth-begin-per-user").
        public let name: String

        public init(windowSeconds: Int, maxRequests: Int, name: String) {
            self.windowSeconds = windowSeconds
            self.maxRequests = maxRequests
            self.name = name
        }
    }

    /// Derives a rate-limit key from an incoming request.
    public typealias KeyResolver = @Sendable (Request) async throws -> String?

    private let policy: Policy
    private let resolveKey: KeyResolver
    private let clock: @Sendable () -> Date

    // MARK: - Init

    public init(
        policy: Policy,
        resolveKey: @escaping KeyResolver,
        clock: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.policy = policy
        self.resolveKey = resolveKey
        self.clock = clock
    }

    // MARK: - AsyncMiddleware

    public func respond(to req: Request, chainingTo next: AsyncResponder) async throws -> Response {
        guard let key = try await resolveKey(req) else {
            // No key -> no limiting for this request.
            return try await next.respond(to: req)
        }

        let now = clock()
        let window = TimeInterval(policy.windowSeconds)

        let hit = await RateLimitMiddleware.store.hit(
            key: key,
            now: now,
            window: window,
            maxRequests: policy.maxRequests
        )

        if hit.allowed {
            // Build response immutably and overlay headers without mutating `res` in place.
            let base = try await next.respond(to: req)
            let headers = rateLimitHeaders(
                overlaying: base.headers,
                remaining: hit.remaining,
                resetAt: hit.resetAt,
                retryAfter: nil
            )
            return Response(status: base.status, headers: headers, body: base.body)
        } else {
            req.logger.warning("RateLimit[\(policy.name)]: key=\(key) exceeded \(policy.maxRequests)/\(policy.windowSeconds)s")
            let retryAfter = max(0, Int(hit.resetAt.timeIntervalSince(now).rounded()))

            // JSON body (encode to Data to avoid in-place header/body mutation).
            struct RateLimitDetails: Content {
                let identifier: String
                let retryAfter: Int
                let limit: Int
                let windowSeconds: Int
            }
            struct RateLimitError: Content {
                let error: String
                let message: String
                let details: RateLimitDetails
            }

            let payload = RateLimitError(
                error: "too_many_requests",
                message: "Too many requests",
                details: .init(
                    identifier: "rate_limit_\(policy.name)",
                    retryAfter: retryAfter,
                    limit: policy.maxRequests,
                    windowSeconds: policy.windowSeconds
                )
            )

            let data = try JSONEncoder().encode(payload)

            var headers = HTTPHeaders()
            headers.add(name: .contentType, value: "application/json; charset=utf-8")
            headers = rateLimitHeaders(
                overlaying: headers,
                remaining: 0,
                resetAt: hit.resetAt,
                retryAfter: retryAfter
            )

            return Response(status: .tooManyRequests, headers: headers, body: .init(data: data))
        }
    }

    // MARK: - Headers

    /// Returns a new `HTTPHeaders` with rate-limit headers overlayed.
    private func rateLimitHeaders(
        overlaying base: HTTPHeaders,
        remaining: Int,
        resetAt: Date,
        retryAfter: Int?
    ) -> HTTPHeaders {
        var headers = base
        headers.replaceOrAdd(name: "X-RateLimit-Limit", value: "\(policy.maxRequests)")
        headers.replaceOrAdd(name: "X-RateLimit-Remaining", value: "\(remaining)")
        headers.replaceOrAdd(name: "X-RateLimit-Reset", value: "\(Int(resetAt.timeIntervalSince1970))")
        headers.replaceOrAdd(name: "X-RateLimit-Policy", value: "\(policy.name);\(policy.maxRequests)/\(policy.windowSeconds)s")
        if let ra = retryAfter {
            headers.replaceOrAdd(name: "Retry-After", value: "\(ra)")
        }
        return headers
    }
}

// MARK: - Factories (convenience policies for current endpoints)

public extension RateLimitMiddleware {

    /// Limit `/auth/begin` by userID in request JSON.
    static func authBeginPerUser(_ app: Application) -> RateLimitMiddleware {
        let cfg = app.config.rateLimit
        let policy = Policy(
            windowSeconds: cfg.windowSeconds,
            maxRequests: cfg.authBeginPerAccountPerWindow,
            name: "auth-begin-per-user"
        )

        return RateLimitMiddleware(policy: policy) { req in
            struct BeginAuthRequest: Content { let userID: UUID }
            if let r = try? req.content.decode(BeginAuthRequest.self) {
                return r.userID.uuidString
            }
            return nil
        }
    }

    /// Limit `/totp/verify` by userID in request JSON.
    static func totpVerifyPerUser(_ app: Application, maxPerWindow: Int? = nil) -> RateLimitMiddleware {
        let cfg = app.config.rateLimit
        let policy = Policy(
            windowSeconds: cfg.windowSeconds,
            maxRequests: maxPerWindow ?? max(cfg.emailVerifyPerEmailPerWindow, 5),
            name: "totp-verify-per-user"
        )

        return RateLimitMiddleware(policy: policy) { req in
            struct TOTPVerifyRequest: Content { let userID: UUID }
            if let r = try? req.content.decode(TOTPVerifyRequest.self) {
                return r.userID.uuidString
            }
            return nil
        }
    }

    /// Generic limiter by arbitrary string (e.g., email). You can pass an HTTP header
    /// name to derive the key from (lowercased), e.g. email address for OTP routes.
    static func perStringKey(
        windowSeconds: Int,
        max: Int,
        name: String,
        keyHeader: String? = nil
    ) -> RateLimitMiddleware {
        let policy = Policy(windowSeconds: windowSeconds, maxRequests: max, name: name)
        return RateLimitMiddleware(policy: policy) { req in
            if let header = keyHeader,
               let v = req.headers.first(name: HTTPHeaders.Name(header)),
               !v.isEmpty {
                return v.lowercased()
            }
            return nil
        }
    }
}
