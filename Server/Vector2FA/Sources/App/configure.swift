//  Sources/App/Application/configure.swift
//  Vector2FA
//
//  Central bootstrap for Vapor:
//   • Logging & env-driven server config
//   • Middleware pipeline (request-id → error payloads → CORS → static files in dev)
//   • Database selection (Postgres via DATABASE_URL; SQLite fallback)
//   • Dependency wiring (repositories, email sender, WebAuthn config)
//   • Migration registration (centralized)
//   • Route registration
//
//  Keep this file predictable and side-effect free. App state hangs off `Application` storage.

import Vapor
import Fluent
import FluentSQLiteDriver
import FluentPostgresDriver
import PostgresKit // SQLPostgresConfiguration

public func configure(_ app: Application) async throws {
    // MARK: Logging
    // Env: LOG_LEVEL = trace|debug|info|notice|warning|error|critical
    if let level = Environment.process.LOG_LEVEL,
       let parsed = Logger.Level(rawValue: level) {
        app.logger.logLevel = parsed
    }

    // MARK: HTTP server (HOST / PORT overrides)
    if let hostname = Environment.process.HOST {
        app.http.server.configuration.hostname = hostname
    }
    if let portStr = Environment.process.PORT, let port = Int(portStr) {
        app.http.server.configuration.port = port
    }

    // MARK: Middleware (order matters)
    // 1) Correlate logs    2) Uniform JSON errors    3) CORS
    app.middleware.use(RequestIDMiddleware())
    app.middleware.use(ErrorPayloadMiddleware())
    app.middleware.use(CORSMiddleware(configuration: .init(
        allowedOrigin: .all, // tighten to your frontend origin(s) in prod
        allowedMethods: [.GET, .POST, .PUT, .PATCH, .DELETE, .OPTIONS],
        allowedHeaders: [.accept, .authorization, .contentType, .origin, .xRequestedWith, .userAgent]
    )))
    // 4) Static files (serve demo assets under /webauthn-demo in dev)
    if app.environment != .production {
        app.middleware.use(FileMiddleware(publicDirectory: app.directory.publicDirectory))
    }

    // MARK: Databases
    // DATABASE_URL example: postgres://user:pass@localhost:5432/vector2fa?sslmode=disable
    if let url = Environment.process.DATABASE_URL {
        do {
            let pg = try SQLPostgresConfiguration(url: url) // throws & non-optional
            app.databases.use(
                .postgres(
                    configuration: pg,
                    maxConnectionsPerEventLoop: 4,
                    connectionPoolTimeout: .seconds(10),
                    encodingContext: .default,
                    decodingContext: .default,
                    sqlLogLevel: app.logger.logLevel >= .debug ? .debug : .notice
                ),
                as: .psql
            )
            app.logger.info("Database: using Postgres via DATABASE_URL")
        } catch {
            app.logger.error("DATABASE_URL invalid (\(error)). Falling back to SQLite.")
            app.databases.use(.sqlite(.file("vector2fa.sqlite")), as: .sqlite)
        }
    } else {
        app.databases.use(.sqlite(.file("vector2fa.sqlite")), as: .sqlite)
        app.logger.info("Database: using SQLite (vector2fa.sqlite)")
    }

    // MARK: Feature / service config
    // WebAuthn (Passkeys) — rpId/origin/timeouts/policy derived from env w/ sane defaults.
    app.webAuthn = .forEnvironment(app)

    // MARK: Resource loader (dev hot-reload hint)
    if let override = Environment.process.VECTOR_RESOURCES_ROOT {
        app.logger.info("ResourceLoader: root override set to \(override)")
    }

    // MARK: Email sender DI
    // Prod → SES (if configured). Otherwise log emails (safe default).
    if app.environment == .production,
       let region = Environment.process.SES_REGION,
       let from = Environment.process.SES_FROM
    {
        app.emailSender = SESEmailSenderSoto(
            from: from,
            region: region,
            logger: app.logger,
            eventLoopGroup: app.eventLoopGroup
        )
        app.logger.info("EmailSender: Amazon SES (region=\(region), from=\(from))")
    } else {
        let from = Environment.get("EMAIL_FROM") ?? "no-reply@local.test"
        app.emailSender = LoggingEmailSender(from: from)
        app.logger.info("EmailSender: LoggingEmailSender (from=\(from))")
    }

    // MARK: Repository bindings (Fluent-backed defaults)
    app.useFluentChallengeRepository()
    app.useFluentDeviceRepository()
    app.useFluentSessionRepository()
    // `accounts` and `emailOtps` already default to Fluent via Application extensions.

    // MARK: Migrations (centralized)
    // Keep migration ordering DRY and consistent across app & tests.
    registerMigrations(app)

    // If you prefer automatic migrations on boot in non-prod, uncomment:
    // if app.environment != .production {
    //     try await app.autoMigrate()
    // }

    // MARK: Routes
    try routes(app)

    // Optional: warm email templates asynchronously (non-fatal if missing).
    Task.detached { [weak app] in
        guard let app else { return }
        _ = await app.resources.preload([
            ("otp.txt", .emailTemplates),
            ("otp.html", .emailTemplates)
        ])
    }
}

// MARK: - Env helpers

private extension Environment {
    struct process {
        static let DATABASE_URL           = get("DATABASE_URL")
        static let HOST                   = get("HOST") ?? get("HOSTNAME")
        static let PORT                   = get("PORT")
        static let LOG_LEVEL              = get("LOG_LEVEL")
        static let VECTOR_RESOURCES_ROOT  = get("VECTOR_RESOURCES_ROOT")

        // Email/SES
        static let SES_REGION             = get("SES_REGION") ?? get("AWS_REGION")
        static let SES_FROM               = get("SES_FROM")   ?? get("EMAIL_FROM")

        static func get(_ key: String) -> String? {
            ProcessInfo.processInfo.environment[key]
        }
    }
}
