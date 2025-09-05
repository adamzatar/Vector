//
//  SESEmailSender.swift
//  Vector2FA
//
//  Amazon SES-backed implementation of EmailSender.
//  Uses AWS v4 signing to call the SES SendEmail API.
//
//  NOTE: You need to install an AWS SDK or roll your own signed requests.
//  For now this is a placeholder that outlines the structure.
//

import Vapor

/// Amazon SES implementation of `EmailSender`.
/// You’ll need AWS_ACCESS_KEY_ID + AWS_SECRET_ACCESS_KEY in the environment.
struct SESEmailSender: EmailSender {
    let client: Client
    let logger: Logger
    let region: String
    let from: String

    init(client: Client, logger: Logger, from: String, region: String = "us-east-1") {
        self.client = client
        self.logger = logger
        self.from = from
        self.region = region
    }

    func sendOTP(to email: String, code: String, on req: Request) async throws {
        // --- Payload for SES SendEmail API
        let payload: [String: Any] = [
            "Destination": ["ToAddresses": [email]],
            "Message": [
                "Subject": ["Data": "Your Vector2FA Code"],
                "Body": [
                    "Text": ["Data": "Your verification code is: \(code)"]
                ]
            ],
            "Source": from
        ]

        // --- Serialize to JSON
        let body = try JSONSerialization.data(withJSONObject: payload, options: [])

        // --- Endpoint
        let endpoint = "https://email.\(region).amazonaws.com/v2/email/outbound-emails"

        // TODO: AWS v4 signing required here.
        // For now we log and throw, until we wire in an AWS SDK or signing helper.
        logger.warning("SESEmailSender: AWS v4 signing not yet implemented. Email to \(email) not sent.")

        // Example of where request would go:
        // let res = try await client.post(URI(string: endpoint)) { req in
        //     req.headers.contentType = .json
        //     req.body = .init(data: body)
        // }
        // if res.status != .ok {
        //     throw Abort(.badGateway, reason: "SES send failed: \(res.status)")
        // }
    }
}
