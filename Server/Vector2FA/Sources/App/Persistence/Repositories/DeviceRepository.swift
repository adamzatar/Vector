//  Sources/App/Persistence/Repositories/DeviceRepository.swift
//
//  DeviceRepository.swift
//  Vector2FA
//
//  Abstraction for Device persistence.
//  NOTE: DI/storage is centralized in Repositories.swift.
//

import Vapor
import Fluent
import Foundation

// Internal on purpose so we can reference the internal `Device` model in signatures.
protocol DeviceRepository: Sendable {
    func create(
        userID: UUID,
        pubKeyDER: Data,
        apnsToken: String,
        modelHash: String,
        osHash: String,
        trustLevel: Int,
        dcScore: Int,
        on db: Database
    ) async throws -> Device

    func find(id: UUID, on db: Database) async throws -> Device?

    func mostRecentTrustedDevice(
        for userID: UUID,
        minTrust: Int,
        on db: Database
    ) async throws -> Device?

    func save(_ device: Device, on db: Database) async throws

    func updateAPNSToken(deviceID: UUID, token: String, on db: Database) async throws

    func setTrustLevel(deviceID: UUID, trustLevel: Int, on db: Database) async throws
}
