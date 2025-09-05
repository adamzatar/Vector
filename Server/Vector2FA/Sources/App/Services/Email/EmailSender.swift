// Sources/App/Services/Email/EmailSender.swift
// Vector2FA
//
// Abstraction for sending OTP codes via email.
// Implementations:
//   - LoggingEmailSender (dev/local): logs OTPs instead of sending
//   - SESEmailSenderSoto (prod): AWS SES via Soto (defined in SESEmailSenderSoto.swift)
//

import Vapor

/// Protocol to send OTP codes over email.
protocol EmailSender: Sendable {
    /// Sends a one-time code to the given recipient email address.
    func sendOTP(to email: String, code: String, on req: Request) async throws
}

/// Development sender: logs OTPs instead of actually sending.
struct LoggingEmailSender: EmailSender {
    let from: String

    init(from: String) { self.from = from }

    func sendOTP(to email: String, code: String, on req: Request) async throws {
        // Build a nice dev body so previews look decent.
        let subject = "[DEV] Your Vector2FA code"
        let bodyText = try await EmailTemplates.otpText(code: code)
        let bodyHTML = try await EmailTemplates.otpHTML(code: code)

        req.logger.info("""
        [Email OTP - DEV]
        from=\(from)
        to=\(email)
        subject=\(subject)
        text=\(bodyText.replacingOccurrences(of: "\n", with: "\\n"))
        html.length=\(bodyHTML.utf8.count)
        """)
    }
}

/// Centralized template helpers.
enum EmailTemplates {
    /// Plain-text OTP body

    static func otpText(code: String) async throws -> String {
        let template = try await ResourceLoader.shared.text(
            file: "otp.txt",
            in: .emailTemplates          // ⬅️ was "Email/Templates"
        )
        return render(template, ["CODE": code])
    }

    static func otpHTML(code: String) async throws -> String {
        let template = try await ResourceLoader.shared.text(
            file: "otp.html",
            in: .emailTemplates          // ⬅️ was "Email/Templates"
        )
        return render(template, ["CODE": code])
    }

    /// Very tiny mustache-style replacement for {{KEY}} placeholders.
    private static func render(_ template: String, _ vars: [String: String]) -> String {
        var out = template
        for (k, v) in vars {
            out = out.replacingOccurrences(of: "{{\(k)}}", with: v)
        }
        return out
    }
}
