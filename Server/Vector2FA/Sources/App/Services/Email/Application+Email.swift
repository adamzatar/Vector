//  Application+Email.swift
//  Vector2FA
//
//  Provides typed access to the EmailSender service bound in configure.swift.
//

import Vapor

private struct EmailSenderKey: StorageKey {
    typealias Value = EmailSender
}

extension Application {
    /// The active EmailSender implementation (SES in prod, LoggingEmailSender in dev).
    var emailSender: EmailSender {
        get {
            guard let sender = storage[EmailSenderKey.self] else {
                fatalError("EmailSender not configured. Did you forget to call app.emailSender = ... in configure.swift?")
            }
            return sender
        }
        set {
            storage[EmailSenderKey.self] = newValue
        }
    }
}

extension Request {
    /// Shortcut: access the app’s EmailSender from a request.
    var emailSender: EmailSender { application.emailSender }
}
