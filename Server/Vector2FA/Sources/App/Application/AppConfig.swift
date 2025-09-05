//  AppConfig.swift
//  Vector2FA
//
//  Centralized configuration loader for the server.
//  - Reads environment variables once at boot.
//  - Exposes DB driver selection (sqlite | postgres).
//  - Surfaces APNs + security knobs without importing VaporAPNS here.
//  - Provides validation for production.
//  - Stores in Application.storage so any layer can access it.
//
//  Usage (to be wired in configure.swift later):
//    let cfg = AppConfig.load(from: app.environment)
//    try cfg.applyDatabase(to: app)
//    app.config = cfg
//

import Vapor

// MARK: - AppConfig (root)

public struct AppConfig: Sendable {
    public let env: Environment
    public let database: Database
    public let apns: APNs
    public let security: Security
    public let rateLimit: RateLimit

    public init(
        env: Environment,
        database: Database,
        apns: APNs,
        security: Security,
        rateLimit: RateLimit
    ) {
        self.env = env
        self.database = database
        self.apns = apns
        self.security = security
        self.rateLimit = rateLimit
    }

    // Load from process environment (idempotent).
    public static func load(from env: Environment) -> AppConfig {
        let driver = Environment.get("DB_DRIVER")?.lowercased() ?? "sqlite"

        // Database section
        let database: Database = {
            switch driver {
            case "postgres", "psql", "postgresql":
                if let url = Environment.get("DATABASE_URL") {
                    return .postgres(.url(url, tls: .prefer))
                } else {
                    return .postgres(.discrete(
                        host: Environment.get("PGHOST") ?? "127.0.0.1",
                        port: Environment.get("PGPORT").flatMap(Int.init) ?? 5432,
                        username: Environment.get("PGUSER") ?? "postgres",
                        password: Environment.get("PGPASSWORD") ?? "",
                        database: Environment.get("PGDATABASE") ?? "vector",
                        tls: .prefer
                    ))
                }
            default:
                let path = Environment.get("SQLITE_PATH") ?? "vector.sqlite"
                return .sqlite(path: path)
            }
        }()

        // APNs section (no dependency on VaporAPNS here)
        let apns = APNs(
            enabled: Environment.get("APNS_ENABLED").asBool() ?? true,
            teamID: Environment.get("APNS_TEAM_ID"),
            keyID: Environment.get("APNS_KEY_ID"),
            bundleID: Environment.get("APNS_BUNDLE_ID"),
            p8Path: Environment.get("APNS_P8_PATH") ?? "Config/apns-auth-key.p8",
            environment: APNs.Environment(rawValue: (Environment.get("APNS_ENV") ?? "sandbox").lowercased()) ?? .sandbox
        )

        // Security section
        let security = Security(
            requireSecretsInProduction: (Environment.get("REQUIRE_SECRETS_IN_PROD").asBool() ?? true),
            atRestKey: Environment.get("VECTOR_AT_REST_KEY")
        )

        // Rate limit defaults
        let rateLimit = RateLimit(
            windowSeconds: 60,
            emailStartPerEmailPerWindow: 3,
            emailVerifyPerEmailPerWindow: 10,
            authBeginPerAccountPerWindow: 5
        )

        return AppConfig(env: env, database: database, apns: apns, security: security, rateLimit: rateLimit)
    }

    // Validate required secrets in production.
    public func validateForProduction() -> [String] {
        guard env == .production else { return [] }
        var issues: [String] = []

        if security.requireSecretsInProduction {
            if security.atRestKey?.isEmpty ?? true {
                issues.append("VECTOR_AT_REST_KEY is required in production.")
            }
            if apns.enabled {
                if apns.teamID?.isEmpty ?? true { issues.append("APNS_TEAM_ID is required when APNS_ENABLED=true.") }
                if apns.keyID?.isEmpty ?? true { issues.append("APNS_KEY_ID is required when APNS_ENABLED=true.") }
                if apns.bundleID?.isEmpty ?? true { issues.append("APNS_BUNDLE_ID is required when APNS_ENABLED=true.") }
            }
        }
        return issues
    }

    // Apply the configured database to the Vapor Application.
    public func applyDatabase(to app: Application) throws {
        switch database {
        case .sqlite(let path):
            app.databases.use(.sqlite(.file(path)), as: .sqlite)

        case .postgres:
            // When you wire PostgresNIO, plumb it here based on the connection info.
            // For now, keep sqlite only to avoid adding the driver.
            throw Abort(.notImplemented, reason: "Postgres driver not wired yet. Keep DB_DRIVER=sqlite for now.")

            // Example (when driver available):
            // switch conn {
            // case .url(let url, let tls):
            //     app.databases.use(try .postgres(url: url, tlsConfiguration: tls.asTLSConfig()), as: .psql)
            // case .discrete(let host, let port, let username, let password, let database, let tls):
            //     app.databases.use(.postgres(
            //         hostname: host, port: port, username: username, password: password, database: database,
            //         tlsConfiguration: tls.asTLSConfig()
            //     ), as: .psql)
            // }
        }
    }
}

// MARK: - Database

public extension AppConfig {
    enum Database: Sendable {
        case sqlite(path: String)
        case postgres(PostgresConnection)
    }

    /// Unified Postgres connection description (either URL or discrete + TLS).
    enum PostgresConnection: Sendable {
        case url(String, tls: TLSMode)
        case discrete(host: String, port: Int, username: String, password: String, database: String, tls: TLSMode)

        var tls: TLSMode {
            switch self {
            case .url(_, let tls): return tls
            case .discrete(_, _, _, _, _, let tls): return tls
            }
        }
    }

    enum TLSMode: String, Sendable {
        case disable, require, prefer

        // Placeholder: adapt when wiring Postgres driver.
        fileprivate func asTLSConfig() -> NIOSSLSecurity? { nil }
        public struct NIOSSLSecurity: Sendable {}
    }
}

// MARK: - APNs (pure data config; wiring happens in configure.swift)

public extension AppConfig {
    struct APNs: Sendable {
        public enum Environment: String, Sendable { case sandbox, production }

        public let enabled: Bool
        public let teamID: String?
        public let keyID: String?
        public let bundleID: String?
        /// Path relative to repo root (or absolute).
        public let p8Path: String
        public let environment: Environment

        public init(
            enabled: Bool,
            teamID: String?,
            keyID: String?,
            bundleID: String?,
            p8Path: String,
            environment: Environment
        ) {
            self.enabled = enabled
            self.teamID = teamID
            self.keyID = keyID
            self.bundleID = bundleID
            self.p8Path = p8Path
            self.environment = environment
        }

        public var hasAllSecrets: Bool {
            guard enabled else { return false }
            return !(teamID?.isEmpty ?? true) && !(keyID?.isEmpty ?? true) && !(bundleID?.isEmpty ?? true)
        }
    }
}

// MARK: - Security

public extension AppConfig {
    struct Security: Sendable {
        public let requireSecretsInProduction: Bool
        public let atRestKey: String?

        public init(requireSecretsInProduction: Bool, atRestKey: String?) {
            self.requireSecretsInProduction = requireSecretsInProduction
            self.atRestKey = atRestKey
        }
    }
}

// MARK: - Rate Limit

public extension AppConfig {
    struct RateLimit: Sendable {
        public let windowSeconds: Int
        public let emailStartPerEmailPerWindow: Int
        public let emailVerifyPerEmailPerWindow: Int
        public let authBeginPerAccountPerWindow: Int

        public init(
            windowSeconds: Int,
            emailStartPerEmailPerWindow: Int,
            emailVerifyPerEmailPerWindow: Int,
            authBeginPerAccountPerWindow: Int
        ) {
            self.windowSeconds = windowSeconds
            self.emailStartPerEmailPerWindow = emailStartPerEmailPerWindow
            self.emailVerifyPerEmailPerWindow = emailVerifyPerEmailPerWindow
            self.authBeginPerAccountPerWindow = authBeginPerAccountPerWindow
        }
    }
}

// MARK: - Application Storage

private enum AppConfigKey: StorageKey { typealias Value = AppConfig }

public extension Application {
    var config: AppConfig {
        get {
            if let c = self.storage[AppConfigKey.self] { return c }
            let lazy = AppConfig.load(from: self.environment)
            self.storage[AppConfigKey.self] = lazy
            return lazy
        }
        set { self.storage[AppConfigKey.self] = newValue }
    }
}

// MARK: - Tiny helpers

private extension String {
    func trimmedLowercased() -> String { trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
    func asBool() -> Bool? {
        switch trimmedLowercased() {
        case "1","true","yes","y","on": return true
        case "0","false","no","n","off": return false
        default: return nil
        }
    }
}

private extension Optional where Wrapped == String {
    func asBool() -> Bool? { self?.asBool() }
}
