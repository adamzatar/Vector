//
//  routes.swift
//  Vector2FA
//
//  Central route aggregator. Registers domain-specific route collections.
//  Always keeps a minimal /health endpoint (even if HealthRoutes is broken)
//  so orchestration and probes don’t fail.
//

import Vapor

public func routes(_ app: Application) throws {
    // Minimal built-in probe (safe even if HealthRoutes fails to load)
    app.get("health") { _ in "ok" }

    // MARK: - Public API v1
    let api = app.grouped("api", "v1")

    // Auth / Sessions
    try api.register(collection: AuthRoutes())          // /api/v1/auth/*

    // Devices
    try api.register(collection: DeviceRoutes())        // /api/v1/devices/*

    // TOTP
    try api.register(collection: TOTPRoutes())          // /api/v1/totp/*

    // Passkeys (WebAuthn)
    try api.register(collection: PasskeysRoutes())      // /api/v1/webauthn/*

    // MARK: - System / diagnostics
    // Optional richer health endpoints (/health/info, /health/ready, etc.)
    // Note: this may overlap with GET /health above; overlap is acceptable.
    try app.register(collection: HealthRoutes())

    // MARK: - Admin / operator APIs
    // Safe to leave wired even if currently empty
    try app.register(collection: AdminRoutes())

    // Optional: one line to confirm routes mounted (useful during rollout)
    app.logger.info("Routes mounted: /health, /api/v1/* (auth, devices, totp, webauthn), /health/*, /admin/*")
}
