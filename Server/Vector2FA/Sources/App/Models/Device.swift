//  Device.swift
//  Vector2FA
//
//  Represents a client device registered for 2FA.
//  Each belongs to exactly one User, holds an APNs token, and a public key
//  used for verifying challenge signatures.
//

import Vapor
import Fluent

public final class Device: Model, Content, @unchecked Sendable {
    public static let schema = "devices"

    // MARK: - Fields

    @ID(key: .id) public var id: UUID?

    @Parent(key: "userID") var user: User

    /// Public key (DER-encoded P256) used to verify signatures.
    @Field(key: "pubKeyDER") var pubKeyDER: Data

    /// APNs device token (hex/base64 string from iOS client).
    @Field(key: "apnsToken") var apnsToken: String

    /// Hashed hardware model identifier (privacy-preserving).
    @Field(key: "modelHash") var modelHash: String

    /// Hashed OS version identifier (privacy-preserving).
    @Field(key: "osHash") var osHash: String

    /// Trust level (0 = untrusted, 1 = trusted). May expand later.
    @Field(key: "trustLevel") var trustLevel: Int

    /// Score returned from DeviceCheck or similar attestation.
    @Field(key: "dcScore") var dcScore: Int

    @Timestamp(key: "createdAt", on: .create) var createdAt: Date?
    @Timestamp(key: "lastSeenAt", on: .update) var lastSeenAt: Date?

    // MARK: - Relations

    @Children(for: \.$device) var challenges: [Challenge]

    // MARK: - Init

    public init() {}

    public init(
        id: UUID? = nil,
        userID: UUID,
        pubKeyDER: Data,
        apnsToken: String,
        modelHash: String,
        osHash: String,
        trustLevel: Int,
        dcScore: Int
    ) {
        self.id = id
        self.$user.id = userID
        self.pubKeyDER = pubKeyDER
        self.apnsToken = apnsToken
        self.modelHash = modelHash
        self.osHash = osHash
        self.trustLevel = trustLevel
        self.dcScore = dcScore
    }
}
