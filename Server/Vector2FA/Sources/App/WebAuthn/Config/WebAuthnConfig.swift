//  Sources/App/WebAuthn/Config/WebAuthnConfig.swift
//  Vector2FA
//
//  WebAuthn (Passkeys) configuration & validation.
//
//  • Holds RP (Relying Party) identity + policy knobs
//  • Validates rpId/origin (HTTPS in prod; localhost allowed in dev)
//  • Exposes typed access via Application/Request
//
//  Wire in configure.swift:
//      app.webAuthn = .forEnvironment(app)

import Vapor

public struct WebAuthnConfig: Sendable {

    // MARK: Policy types

    /// WebAuthn user verification requirement.
    public enum UserVerification: String, Codable, Sendable {
        case required, preferred, discouraged
        /// String the browser expects in PublicKeyCredential*Options
        var string: String { rawValue }
    }

    // MARK: RP identity & security policy

    /// e.g. "vector2fa.com" or "localhost" in dev.
    public let rpId: String
    /// Human-readable RP name (UI).
    public let rpName: String
    /// Expected origin (scheme+host+opt port), e.g. "https://app.vector2fa.com" or "http://localhost:8080".
    public let origin: String

    /// Default UV policy for this deployment (can be overridden per request body).
    public let userVerification: UserVerification

    /// Resident credentials (true “passkeys” UX). Keep required by default.
    public let residentKeyRequired: Bool

    /// Attestation conveyance (MVP: "none").
    public let attestation: String

    // MARK: Timeouts & lifetimes

    /// Browser timeout for `navigator.credentials.create` (ms).
    public let timeoutCreateMs: Int
    /// Browser timeout for `navigator.credentials.get` (ms).
    public let timeoutGetMs: Int
    /// Server-side WebAuthn challenge TTL (seconds).
    public let challengeTTLSeconds: Int
    /// Number of random bytes in server-issued challenges.
    public let challengeBytes: Int

    // Dev convenience
    public let allowLocalhostHTTP: Bool

    // MARK: Convenience (used in controllers/services)

    /// "required" | "preferred" | "discouraged"
    public var userVerificationString: String { userVerification.string }
    /// Handy boolean for policy checks.
    public var isUVRequired: Bool { userVerification == .required }

    public init(
        rpId: String,
        rpName: String,
        origin: String,
        userVerification: UserVerification,
        residentKeyRequired: Bool,
        attestation: String,
        timeoutCreateMs: Int,
        timeoutGetMs: Int,
        challengeTTLSeconds: Int,
        challengeBytes: Int,
        allowLocalhostHTTP: Bool
    ) {
        self.rpId = rpId
        self.rpName = rpName
        self.origin = origin
        self.userVerification = userVerification
        self.residentKeyRequired = residentKeyRequired
        self.attestation = attestation
        self.timeoutCreateMs = timeoutCreateMs
        self.timeoutGetMs = timeoutGetMs
        self.challengeTTLSeconds = challengeTTLSeconds
        self.challengeBytes = challengeBytes
        self.allowLocalhostHTTP = allowLocalhostHTTP
    }

    // MARK: Validation

    public func validate(for environment: Environment) throws {
        guard !rpId.isEmpty, !origin.isEmpty else {
            throw Abort(.internalServerError, reason: "WebAuthnConfig invalid: rpId/origin must be non-empty.")
        }

        guard let url = URL(string: origin), let scheme = url.scheme, let host = url.host
        else { throw Abort(.internalServerError, reason: "WebAuthnConfig invalid: origin must be a valid URL (got: \(origin)).") }

        if environment == .production {
            guard scheme == "https" else {
                throw Abort(.internalServerError, reason: "WebAuthnConfig invalid: origin must be https in production (got: \(origin)).")
            }
        } else {
            if scheme != "https" && !allowLocalhostHTTP {
                throw Abort(.internalServerError, reason: "WebAuthnConfig invalid: non-https origin not allowed (set WEBAUTHN_ALLOW_LOCALHOST_HTTP=1 for dev).")
            }
            if scheme != "https" { // http
                guard host == "localhost" || host == "127.0.0.1" else {
                    throw Abort(.internalServerError, reason: "WebAuthnConfig invalid: http origin allowed only for localhost in dev (got: \(origin)).")
                }
            }
        }

        // rpId must be the origin host or its registrable parent (subdomain OK), or localhost in dev.
        if host != rpId {
            if !(host == "localhost" || rpId == "localhost") && !host.hasSuffix(".\(rpId)") {
                throw Abort(.internalServerError, reason: "WebAuthnConfig invalid: origin host '\(host)' is not rpId '\(rpId)' nor its subdomain.")
            }
        }

        // Timeouts bounds (10s..3min); challenge TTL (30s..15m); challenge bytes (16..64).
        guard (10_000...180_000).contains(timeoutCreateMs),
              (10_000...180_000).contains(timeoutGetMs)
        else { throw Abort(.internalServerError, reason: "WebAuthnConfig invalid: browser timeouts out of range (10s..180s).") }

        guard (30...900).contains(challengeTTLSeconds)
        else { throw Abort(.internalServerError, reason: "WebAuthnConfig invalid: challenge TTL out of range (30..900s).") }

        guard (16...64).contains(challengeBytes)
        else { throw Abort(.internalServerError, reason: "WebAuthnConfig invalid: challengeBytes out of range (16..64).") }

        // MVP: only attestation=none
        guard attestation == "none" else {
            throw Abort(.internalServerError, reason: "WebAuthnConfig invalid: only attestation='none' supported in MVP.")
        }
    }
}

// MARK: - Application wiring

private enum WebAuthnConfigKey: StorageKey { typealias Value = WebAuthnConfig }

public extension Application {
    var webAuthn: WebAuthnConfig {
        get { storage[WebAuthnConfigKey.self] ?? .forEnvironment(self) }
        set { storage[WebAuthnConfigKey.self] = newValue }
    }
}

public extension WebAuthnConfig {
    /// Build from environment with safe defaults for dev.
    /// Env keys:
    ///   WEBAUTHN_RP_ID
    ///   WEBAUTHN_RP_NAME
    ///   WEBAUTHN_ORIGIN
    ///   WEBAUTHN_UV = required|preferred|discouraged (default preferred)
    ///   WEBAUTHN_RESIDENT_REQUIRED = 1|0 (default 1)
    ///   WEBAUTHN_TIMEOUT_CREATE_MS (default 60000)
    ///   WEBAUTHN_TIMEOUT_GET_MS (default 60000)
    ///   WEBAUTHN_CHALLENGE_TTL_SECONDS (default 300)
    ///   WEBAUTHN_CHALLENGE_BYTES (default 32)
    ///   WEBAUTHN_ALLOW_LOCALHOST_HTTP = 1|0 (default 1 in dev)
    static func forEnvironment(_ app: Application) -> WebAuthnConfig {
        let env = ProcessInfo.processInfo.environment
        let environment = app.environment

        // Defaults
        let defaultPort = Int(env["PORT"] ?? "") ?? 8080
        let defaultOrigin = environment == .production
            ? {
                let host = env["HOST"] ?? env["HOSTNAME"] ?? "example.com"
                let port = Int(env["PORT"] ?? "") ?? 443
                return "https://\(host)\(port == 443 ? "" : ":\(port)")"
            }()
            : "http://localhost:\(defaultPort)"

        let origin = env["WEBAUTHN_ORIGIN"] ?? defaultOrigin
        let rpName = env["WEBAUTHN_RP_NAME"] ?? "Vector2FA"

        let rpId: String = {
            if let v = env["WEBAUTHN_RP_ID"] { return v }
            return URL(string: origin)?.host ?? (environment == .production ? "example.com" : "localhost")
        }()

        let uv: UserVerification = {
            switch (env["WEBAUTHN_UV"] ?? "preferred").lowercased() {
            case "required": return .required
            case "discouraged": return .discouraged
            default: return .preferred
            }
        }()

        let residentRequired: Bool = {
            switch (env["WEBAUTHN_RESIDENT_REQUIRED"] ?? "1").lowercased() {
            case "0","false","no": return false
            default: return true
            }
        }()

        let tCreate = Int(env["WEBAUTHN_TIMEOUT_CREATE_MS"] ?? "") ?? 60_000
        let tGet    = Int(env["WEBAUTHN_TIMEOUT_GET_MS"] ?? "") ?? 60_000
        let ttl     = Int(env["WEBAUTHN_CHALLENGE_TTL_SECONDS"] ?? "") ?? 300
        let cbytes  = Int(env["WEBAUTHN_CHALLENGE_BYTES"] ?? "") ?? 32

        let allowLocalHTTP: Bool = {
            if let raw = env["WEBAUTHN_ALLOW_LOCALHOST_HTTP"] {
                return ["1","true","yes","y","on"].contains(raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased())
            }
            // default: allow in non-prod, disallow in prod
            return environment != .production
        }()

        let cfg = WebAuthnConfig(
            rpId: rpId,
            rpName: rpName,
            origin: origin,
            userVerification: uv,
            residentKeyRequired: residentRequired,
            attestation: "none",
            timeoutCreateMs: tCreate,
            timeoutGetMs: tGet,
            challengeTTLSeconds: ttl,
            challengeBytes: cbytes,
            allowLocalhostHTTP: allowLocalHTTP
        )

        do { try cfg.validate(for: environment) }
        catch {
            app.logger.critical("WebAuthn configuration invalid: \(error)")
            fatalError("Invalid WebAuthn configuration: \(error)")
        }

        app.logger.info("""
        WebAuthn:
          rpId=\(cfg.rpId)  rpName=\(cfg.rpName)
          origin=\(cfg.origin)
          uv=\(cfg.userVerification.rawValue)  residentKey=\(cfg.residentKeyRequired ? "required" : "optional")
          timeouts(ms): create=\(cfg.timeoutCreateMs) get=\(cfg.timeoutGetMs)
          challengeTTL(s)=\(cfg.challengeTTLSeconds)  challengeBytes=\(cfg.challengeBytes)
          allowLocalHTTP=\(cfg.allowLocalhostHTTP)
        """)

        return cfg
    }
}

// MARK: - Request accessor

public extension Request {
    var webAuthn: WebAuthnConfig { application.webAuthn }
}
