//
//  AuditEvent.swift
//  Vector2FA
//
//  Represents a security-sensitive event in the system.
//  These records are append-only and provide an audit trail for
//  user logins, device registrations, challenge approvals, etc.
//

import Vapor
import Fluent

final class AuditEvent: Model, Content, @unchecked Sendable {
    static let schema = "audit_events"

    @ID(key: .id) var id: UUID?

    /// The account associated with this event (if any).
    @OptionalParent(key: "accountID") var account: Account?

    /// The device associated with this event (if any).
    @OptionalParent(key: "deviceID") var device: Device?

    /// Machine-readable event type (e.g. `auth.begin`, `auth.approve`, `device.register`).
    @Field(key: "eventType") var eventType: String

    /// Human-friendly message or details (kept short).
    @Field(key: "message") var message: String

    /// Timestamp when the event was logged.
    @Field(key: "createdAt") var createdAt: Date

    init() {}

    init(accountID: UUID?, deviceID: UUID?, eventType: String, message: String) {
        self.$account.id = accountID
        self.$device.id = deviceID
        self.eventType = eventType
        self.message = message
        self.createdAt = Date()
    }
}
