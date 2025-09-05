//
//  AccountRepository.swift
//  Vector2FA
//
//  Persistence abstraction for accounts (email + optional password).
//  Lets routes/services depend on a protocol instead of Fluent directly.
//  Enables mocking in unit tests.
//

import Vapor
import Fluent

// MARK: - Protocol

protocol AccountRepository: Sendable {
    func find(byID id: UUID, on db: Database) async throws -> Account?
    func find(byEmail email: String, on db: Database) async throws -> Account?
    func save(_ account: Account, on db: Database) async throws
    func delete(_ account: Account, on db: Database) async throws
}

// MARK: - Live Implementation

struct FluentAccountRepository: AccountRepository {
    func find(byID id: UUID, on db: Database) async throws -> Account? {
        try await Account.find(id, on: db)
    }

    func find(byEmail email: String, on db: Database) async throws -> Account? {
        try await Account.query(on: db)
            .filter(\.$email == email.lowercased())
            .first()
    }

    func save(_ account: Account, on db: Database) async throws {
        if account.id == nil {
            try await account.create(on: db)
        } else {
            try await account.update(on: db)
        }
    }

    func delete(_ account: Account, on db: Database) async throws {
        try await account.delete(on: db)
    }
}

// MARK: - Application Extension

extension Application {
    private struct AccountRepositoryKey: StorageKey {
        typealias Value = AccountRepository
    }

    var accounts: AccountRepository {
        get {
            self.storage[AccountRepositoryKey.self] ?? FluentAccountRepository()
        }
        set {
            self.storage[AccountRepositoryKey.self] = newValue
        }
    }
}

// MARK: - Request Extension

extension Request {
    var accounts: AccountRepository { application.accounts }
}
