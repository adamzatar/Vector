//  Sources/App/WebAuthn/Routes/PasskeysRoutes.swift
//  Vector2FA
//
//  Route collection for Passkeys/WebAuthn.
//  Mounted under /api/v1 by routes.swift, so this file only adds /webauthn/*:
//
//    - POST /webauthn/registration/begin
//    - POST /webauthn/registration/finish
//    - POST /webauthn/authentication/begin
//    - POST /webauthn/authentication/finish
//
//  Notes
//  -----
//  • Keep this layer boring: bind HTTP → controller methods with concrete response types.
//  • Controller is stateless; safe to construct once here.
//  • Add rate limiting / auth middleware by grouping `base` later.
//

import Vapor

struct PasskeysRoutes: RouteCollection, Sendable {
    func boot(routes: RoutesBuilder) throws {
        // We are already under /api/v1 from routes.swift
        let base = routes.grouped("webauthn")

        // Stateless controller instance
        let ctrl = PasskeysController()

        // MARK: Registration
        let reg = base.grouped("registration")

        reg.post("begin", use: { (req: Request) async throws -> RegBeginResponse in
            try await ctrl.beginRegistration(req)
        })

        reg.post("finish", use: { (req: Request) async throws -> RegFinishResponse in
            try await ctrl.finishRegistration(req)
        })

        // MARK: Authentication
        let auth = base.grouped("authentication")

        auth.post("begin", use: { (req: Request) async throws -> AuthBeginResponse in
            try await ctrl.beginAuthentication(req)
        })

        auth.post("finish", use: { (req: Request) async throws -> AuthFinishResponse in
            try await ctrl.finishAuthentication(req)
        })
    }
}
