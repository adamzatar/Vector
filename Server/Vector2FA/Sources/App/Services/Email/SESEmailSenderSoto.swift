//  SESEmailSenderSoto.swift
//  Vector2FA
//
//  Amazon SES-backed implementation of EmailSender using Soto.
//  Requires AWS_ACCESS_KEY_ID / AWS_SECRET_ACCESS_KEY / AWS_REGION / VECTOR_EMAIL_FROM in .env
//

import Vapor
import SotoCore
import SotoSESv2

/// AWS SES-backed email sender using Soto v6.
struct SESEmailSenderSoto: EmailSender {
    let client: AWSClient
    let ses: SESv2
    let from: String
    let logger: Logger

    // MARK: - Inits

    init(client: AWSClient, ses: SESv2, from: String, logger: Logger) {
        self.client = client
        self.ses = ses
        self.from = from
        self.logger = logger
    }

    /// Convenience init (legacy call-sites). Creates its own AWSClient/SESv2.
    init(from: String, region: String, logger: Logger, eventLoopGroup: EventLoopGroup) {
        _ = eventLoopGroup // kept for compatibility
        let aws = AWSClient(httpClientProvider: .createNew)
        let r = Region(rawValue: region) // Soto v6 Region init is non-optional
        let svc = SESv2(client: aws, region: r)
        self.init(client: aws, ses: svc, from: from, logger: logger)
    }

    // MARK: - EmailSender

    func sendOTP(to email: String, code: String, on req: Request) async throws {
        let subject = "Your Vector2FA Code"
        let bodyText = "Your one-time login code is: \(code)\nIt expires in 5 minutes."

        let destination = SESv2.Destination(toAddresses: [email])
        let subjectContent = SESv2.Content(data: subject)
        let textContent = SESv2.Content(data: bodyText)
        let body = SESv2.Body(text: textContent)
        let message = SESv2.Message(body: body, subject: subjectContent)

        let input = SESv2.SendEmailRequest(
            content: .init(simple: message),
            destination: destination,
            fromEmailAddress: from
        )

        do {
            let res = try await ses.sendEmail(input, logger: logger)
            logger.info("SES Email sent to \(email). messageId=\(res.messageId ?? "nil")")
        } catch {
            logger.error("SES Email send failed to \(email): \(error)")
            throw Abort(.badGateway, reason: "SES send failed: \(error)")
        }
    }

    // MARK: - Lifecycle

    /// Non-blocking shutdown (call from Application lifecycle).
    func shutdown() {
        Task {
            do { try await client.shutdown() }
            catch { logger.warning("SES/AWSClient shutdown failed: \(error)") }
        }
    }
}
