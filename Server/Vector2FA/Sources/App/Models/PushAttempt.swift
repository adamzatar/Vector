//
//  PushAttempt.swift
//  Vector2FA
//
//  Tracks metadata about an APNs push attempt.
//  Useful for debugging delivery issues, retries, and future analytics.
//

import Vapor
import Fluent

final class PushAttempt: Model, Content, @unchecked Sendable {
    static let schema = "push_attempts"

    // MARK: - Fields

    @ID(key: .id)
    var id: UUID?

    /// The challenge this push was associated with (if any).
    @OptionalParent(key: "challengeID")
    var challenge: Challenge?

    /// The device this push was sent to.
    @Parent(key: "deviceID")
    var device: Device

    /// APNs `apns-id` returned by Apple for this request.
    @OptionalField(key: "apnsID")
    var apnsID: String?

    /// HTTP status code or APNs status string.
    @OptionalField(key: "status")
    var status: String?

    /// If APNs returned an error reason (e.g. "BadDeviceToken").
    @OptionalField(key: "errorReason")
    var errorReason: String?

    /// Attempt timestamp.
    @Timestamp(key: "createdAt", on: .create)
    var createdAt: Date?

    // MARK: - Init

    init() {}

    init(
        challengeID: UUID? = nil,
        deviceID: UUID,
        apnsID: String? = nil,
        status: String? = nil,
        errorReason: String? = nil
    ) {
        self.$challenge.id = challengeID
        self.$device.id = deviceID
        self.apnsID = apnsID
        self.status = status
        self.errorReason = errorReason
    }
}
