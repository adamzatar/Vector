// Sources/App/Persistence/Repositories/FluentDeviceRepository.swift
//
//  FluentDeviceRepository.swift
//  Vector2FA
//
//  Fluent-backed implementation of DeviceRepository.
//  - Encapsulates all Device persistence and selection logic
//  - Keeps route code clean and testable
//

import Vapor
import Fluent
import Foundation

// MARK: - Implementation

struct FluentDeviceRepository: DeviceRepository, Sendable {

    init() {}

    func create(
        userID: UUID,
        pubKeyDER: Data,
        apnsToken: String,
        modelHash: String,
        osHash: String,
        trustLevel: Int,
        dcScore: Int,
        on db: Database
    ) async throws -> Device {
        let device = Device(
            userID: userID,
            pubKeyDER: pubKeyDER,
            apnsToken: apnsToken,
            modelHash: modelHash,
            osHash: osHash,
            trustLevel: trustLevel,
            dcScore: dcScore
        )
        try await device.save(on: db) // create for new models; update for existing
        return device
    }

    func find(id: UUID, on db: Database) async throws -> Device? {
        try await Device.find(id, on: db)
    }

    func mostRecentTrustedDevice(
        for userID: UUID,
        minTrust: Int,
        on db: Database
    ) async throws -> Device? {
        try await Device.query(on: db)
            .filter(\.$user.$id == userID)
            .filter(\.$trustLevel >= minTrust)
            .sort(\.$lastSeenAt, .descending)
            .first()
    }

    func save(_ device: Device, on db: Database) async throws {
        try await device.save(on: db)
    }

    func updateAPNSToken(
        deviceID: UUID,
        token: String,
        on db: Database
    ) async throws {
        guard let d = try await Device.find(deviceID, on: db) else {
            throw Abort(.notFound, reason: "Device not found")
        }
        if d.apnsToken != token {
            d.apnsToken = token
            try await d.update(on: db)
        }
    }

    func setTrustLevel(
        deviceID: UUID,
        trustLevel: Int,
        on db: Database
    ) async throws {
        guard let d = try await Device.find(deviceID, on: db) else {
            throw Abort(.notFound, reason: "Device not found")
        }
        if d.trustLevel != trustLevel {
            d.trustLevel = trustLevel
            try await d.update(on: db)
        }
    }
}
