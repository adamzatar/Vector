//
//  main.swift
//  Vector2FA (Run target)
//

import App
import Vapor
import Logging

@main
enum Vector2FAApp {
    static func main() async throws {
        var env = try Environment.detect()
        try LoggingSystem.bootstrap(from: &env)

        let app = try await Application.make(env)
        do {
            try await configure(app)     // ⬅️ add await (configure is async)
            try await app.execute()
        } catch {
            try await app.asyncShutdown()
            throw error
        }
        try await app.asyncShutdown()
    }
}
