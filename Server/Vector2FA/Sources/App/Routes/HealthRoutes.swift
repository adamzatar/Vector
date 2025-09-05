//
//  HealthRoutes.swift
//  Vector2FA
//
//  Minimal health endpoints.
//  - GET /health       -> "ok" (plain text; load balancer friendly)
//  - GET /health/info  -> JSON metadata (env, uptime, build info) for humans and dashboards
//
//  NOTE: This file has zero external dependencies beyond Vapor and is safe to
//  drop in at any time. It does not mutate global state.
//

import Vapor

// Lightweight in-memory uptime tracker.
// We keep it here (private) to avoid adding global state elsewhere.
private enum LaunchInstant {
    static let startedAt = Date()
}

struct HealthRoutes: RouteCollection {
    func boot(routes: RoutesBuilder) throws {
        // Plain, ELB/ALB-friendly probe.
        routes.get("health") { _ in
            "ok"
        }

        // Human/dash friendly metadata.
        routes.get("health", "info") { req -> HealthInfo in
            let envName = req.application.environment.name
            let now = Date()
            let uptime = now.timeIntervalSince(LaunchInstant.startedAt)

            return HealthInfo(
                status: "ok",
                environment: envName,
                nowISO8601: iso8601(now),
                startedAtISO8601: iso8601(LaunchInstant.startedAt),
                uptimeSeconds: Int(uptime.rounded()),
                version: ProcessInfo.processInfo.environment["VECTOR_VERSION"],
                commit: ProcessInfo.processInfo.environment["VECTOR_COMMIT"],
                build: ProcessInfo.processInfo.environment["VECTOR_BUILD"]
            )
        }
    }
}

// MARK: - DTO

struct HealthInfo: Content {
    let status: String               // "ok"
    let environment: String          // e.g., "development", "production"
    let nowISO8601: String
    let startedAtISO8601: String
    let uptimeSeconds: Int
    let version: String?             // optional: set via env at deploy
    let commit: String?              // optional: set via env at deploy
    let build: String?               // optional: set via env at deploy
}

// MARK: - Helpers

private func iso8601(_ date: Date) -> String {
    // Avoid FoundationISO8601DateFormatter allocation per request
    // by reusing a static DateFormatter (thread-safe via per-call clone).
    // Simpler: use ISO8601DateFormatter directly (it’s thread-safe).
    let f = ISO8601DateFormatter()
    f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    return f.string(from: date)
}
