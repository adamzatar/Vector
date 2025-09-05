//  DeviceRoutes.swift
//  Vector2FA
//
//  Device-related endpoints:
//   - POST /device/token        -> updates a device's APNs token
//   - POST /device/trust        -> sets a device's trust level
//   - GET  /device/trusted/:id  -> returns most-recent trusted device for a user
//
//  Notes:
//   - DTOs are fileprivate to avoid symbol collisions across route files.
//   - Uses DeviceRepository for persistence (keeps routes testable).
//

import Vapor
import Fluent
import Foundation

// MARK: - DTOs (scoped to this file to avoid collisions)

fileprivate struct UpdateTokenRequest: Content {
    let deviceID: UUID
    let token: String
}

fileprivate struct SetTrustRequest: Content {
    let deviceID: UUID
    let trustLevel: Int
}

// MARK: - Route Collection

struct DeviceRoutes: RouteCollection, Sendable {
    func boot(routes: RoutesBuilder) throws {
        let g = routes.grouped("device")

        // Explicit @Sendable wrappers for Swift 6 concurrency.
        let updateTokenHandler: @Sendable (Request) async throws -> HTTPStatus = { req in
            try await self.updateToken(req)
        }
        let setTrustHandler: @Sendable (Request) async throws -> HTTPStatus = { req in
            try await self.setTrustLevel(req)
        }
        let mostRecentTrustedHandler: @Sendable (Request) async throws -> Device = { req in
            try await self.mostRecentTrusted(req)
        }

        // Update APNs token for a device
        g.post("token", use: updateTokenHandler)

        // Adjust trust level
        g.post("trust", use: setTrustHandler)

        // Lookup most recent trusted device for a given user
        g.get("trusted", ":userID", use: mostRecentTrustedHandler)
    }
}

// MARK: - Handlers

private extension DeviceRoutes {

    /// POST /device/token
    /// Body: { deviceID, token }
    func updateToken(_ req: Request) async throws -> HTTPStatus {
        req.logContext()
        let body = try req.content.decode(UpdateTokenRequest.self)

        try await req.devices.updateAPNSToken(deviceID: body.deviceID, token: body.token, on: req.db)
        req.logger.info("device.token: updated APNs token for device \(body.deviceID)")
        return .ok
    }

    /// POST /device/trust
    /// Body: { deviceID, trustLevel }
    func setTrustLevel(_ req: Request) async throws -> HTTPStatus {
        req.logContext()
        let body = try req.content.decode(SetTrustRequest.self)

        guard (0...5).contains(body.trustLevel) else {
            throw Abort(.badRequest, reason: "trustLevel must be between 0 and 5")
        }

        try await req.devices.setTrustLevel(deviceID: body.deviceID, trustLevel: body.trustLevel, on: req.db)
        req.logger.info("device.trust: set trustLevel=\(body.trustLevel) for device \(body.deviceID)")
        return .ok
    }

    /// GET /device/trusted/:userID
    /// Returns the most-recent trusted device JSON (200) or 404 if none.
    func mostRecentTrusted(_ req: Request) async throws -> Device {
        req.logContext()
        guard let userIDStr = req.parameters.get("userID"),
              let userID = UUID(uuidString: userIDStr) else {
            throw Abort(.badRequest, reason: "Invalid userID")
        }

        guard let device = try await req.devices.mostRecentTrustedDevice(for: userID, minTrust: 1, on: req.db) else {
            throw Abort(.notFound, reason: "No trusted devices")
        }
        return device
    }
}
