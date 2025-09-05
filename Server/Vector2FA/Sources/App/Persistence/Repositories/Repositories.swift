//  Sources/App/Persistence/Repositories/Repositories.swift
//
//  Repositories.swift
//  Vector2FA
//
//  Central registry & accessors for server repositories.
//  - Stores concrete implementations in Application.storage
//  - Exposes convenience handles on Request (e.g., req.challenges, req.devices, req.sessions)
//  - Defaults to Fluent* repos in non-prod if not explicitly configured.
//

import Vapor

// MARK: - Storage Keys

private enum ChallengeRepositoryKey: StorageKey {
    typealias Value = any ChallengeRepository
}

private enum DeviceRepositoryKey: StorageKey {
    typealias Value = any DeviceRepository
}

private enum SessionRepositoryKey: StorageKey {
    typealias Value = any SessionRepository
}

// MARK: - Application accessors (setters in configure.swift)

extension Application {
    /// Install the repository used for Challenge persistence.
    var challenges: any ChallengeRepository {
        get {
            if let repo = storage[ChallengeRepositoryKey.self] {
                return repo
            }
            // Default only for dev to avoid footguns
            let msg = "ChallengeRepository not configured. Call `app.useFluentChallengeRepository()` (or your custom impl) in configure(_:)."
            if environment == .production {
                logger.critical("\(msg)")
                fatalError(msg)
            } else {
                logger.warning("\(msg) Falling back to FluentChallengeRepository for local/dev.")
                let fallback = FluentChallengeRepository()
                storage[ChallengeRepositoryKey.self] = fallback
                return fallback
            }
        }
        set { storage[ChallengeRepositoryKey.self] = newValue }
    }

    /// Install the repository used for Device persistence.
    var devices: any DeviceRepository {
        get {
            if let repo = storage[DeviceRepositoryKey.self] {
                return repo
            }
            // Default only for dev to avoid footguns
            let msg = "DeviceRepository not configured. Call `app.useFluentDeviceRepository()` (or your custom impl) in configure(_:)."
            if environment == .production {
                logger.critical("\(msg)")
                fatalError(msg)
            } else {
                logger.warning("\(msg) Falling back to FluentDeviceRepository for local/dev.")
                let fallback = FluentDeviceRepository()
                storage[DeviceRepositoryKey.self] = fallback
                return fallback
            }
        }
        set { storage[DeviceRepositoryKey.self] = newValue }
    }

    /// Install the repository used for Session persistence.
    var sessions: any SessionRepository {
        get {
            if let repo = storage[SessionRepositoryKey.self] {
                return repo
            }
            let msg = "SessionRepository not configured. Call `app.useFluentSessionRepository()` (or your custom impl) in configure(_:)."
            if environment == .production {
                logger.critical("\(msg)")
                fatalError(msg)
            } else {
                logger.warning("\(msg) Falling back to FluentSessionRepository for local/dev.")
                let fallback = FluentSessionRepository()
                storage[SessionRepositoryKey.self] = fallback
                return fallback
            }
        }
        set { storage[SessionRepositoryKey.self] = newValue }
    }
}

// MARK: - Request conveniences

extension Request {
    /// Shorthand for repository access within route handlers.
    var challenges: any ChallengeRepository { application.challenges }
    var devices: any DeviceRepository { application.devices }
    var sessions: any SessionRepository { application.sessions }
}

// MARK: - Fluent wiring helpers (called from configure.swift)

extension Application {
    /// Use Fluent-backed challenge repository.
    func useFluentChallengeRepository() {
        self.challenges = FluentChallengeRepository()
        self.logger.info("ChallengeRepository: using FluentChallengeRepository")
    }

    /// Use Fluent-backed device repository.
    func useFluentDeviceRepository() {
        self.devices = FluentDeviceRepository()
        self.logger.info("DeviceRepository: using FluentDeviceRepository")
    }

    /// Use Fluent-backed session repository.
    func useFluentSessionRepository() {
        self.sessions = FluentSessionRepository()
        self.logger.info("SessionRepository: using FluentSessionRepository")
    }
}
