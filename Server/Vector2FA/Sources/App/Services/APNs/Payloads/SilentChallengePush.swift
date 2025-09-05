//
//  SilentChallengePush.swift
//  Vector2FA
//
//  Background (silent) push used to wake the iOS client with a challenge ID.
//  Encodes the minimal APS payload with "content-available": 1 and a custom field.
//  Works with VaporAPNS: try await req.apns.send(SilentChallengePush(...), to: token)
//

import Foundation

/// Background push that carries only a challenge ID.
/// Keep this file tiny and isolated (no routes/DTOs here).
public struct SilentChallengePush: Codable, Sendable {
    public struct APS: Codable, Sendable {
        /// 1 indicates a background update (silent push).
        public let contentAvailable: Int
        enum CodingKeys: String, CodingKey { case contentAvailable = "content-available" }
        public init(contentAvailable: Int = 1) { self.contentAvailable = contentAvailable }
    }

    /// Apple Push Service root object
    public let aps: APS

    /// Our custom payload field used by the app to look up the server-side challenge.
    public let challengeID: String

    public init(challengeID: String) {
        self.aps = .init(contentAvailable: 1)
        self.challengeID = challengeID
    }
}
