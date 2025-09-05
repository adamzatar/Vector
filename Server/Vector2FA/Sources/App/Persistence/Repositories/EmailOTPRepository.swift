//
//  EmailOTPRepository.swift
//  Vector2FA
//
//  Persistence abstraction for short-lived email OTP codes.
//  - Allows lookup by account + code
//  - Supports creation + cleanup of expired OTPs
//  - Keeps route logic testable by avoiding Fluent coupling
//

import Vapor
import Fluent

// MARK: - Protocol

protocol EmailOTPRepository: Sendable {
    func create(_ otp: EmailOTP, on db: Database) async throws
    func find(code: String, for accountID: UUID, on db: Database) async throws -> EmailOTP?
    func delete(_ otp: EmailOTP, on db: Database) async throws
    func purgeExpired(on db: Database) async throws
}

// MARK: - Fluent Implementation

struct FluentEmailOTPRepository: EmailOTPRepository {
    func create(_ otp: EmailOTP, on db: Database) async throws {
        try await otp.create(on: db)
    }

    func find(code: String, for accountID: UUID, on db: Database) async throws -> EmailOTP? {
        try await EmailOTP.query(on: db)
            .filter(\.$account.$id == accountID)
            .filter(\.$code == code)
            .filter(\.$expiresAt > Date())
            .first()
    }

    func delete(_ otp: EmailOTP, on db: Database) async throws {
        try await otp.delete(on: db)
    }

    func purgeExpired(on db: Database) async throws {
        try await EmailOTP.query(on: db)
            .filter(\.$expiresAt <= Date())
            .delete()
    }
}

// MARK: - Application Extension

extension Application {
    private struct EmailOTPRepositoryKey: StorageKey {
        typealias Value = EmailOTPRepository
    }

    var emailOtps: EmailOTPRepository {
        get { self.storage[EmailOTPRepositoryKey.self] ?? FluentEmailOTPRepository() }
        set { self.storage[EmailOTPRepositoryKey.self] = newValue }
    }
}

// MARK: - Request Extension

extension Request {
    var emailOtps: EmailOTPRepository { application.emailOtps }
}
