import Foundation

struct APIErrorPayload: Codable {
    let error: String
    let message: String
    let timestamp: String?
}

enum APIError: LocalizedError, Equatable {
    case invalidURL
    case httpError(status: Int, code: String, message: String)
    case decodingError(String)
    case missingMobileToken
    case tokenRevoked(String)
    case policyApprovalRequired(String)
    case readOnlyMaintenance(String)
    case tierLimitExceeded(String)
    case accountLimitExceeded(String)
    case rateLimitExceeded(message: String, retryAfterSeconds: Int?)
    case payloadTooLarge(String)

    var errorDescription: String? {
        switch self {
        case .invalidURL:
            return "Invalid backend URL."
        case .httpError(_, _, let message):
            return message
        case .decodingError(let msg):
            return "Unexpected server response: \(msg)"
        case .missingMobileToken:
            return "Unlock your iPhone and sign in once in Planned Wallet to activate your 6-month widget token."
        case .tokenRevoked(let msg):
            return msg.isEmpty ? "Your session or mobile token was revoked. Please sign in again." : msg
        case .policyApprovalRequired(let msg):
            return msg
        case .readOnlyMaintenance(let msg):
            return msg
        case .tierLimitExceeded(let msg):
            return msg
        case .accountLimitExceeded(let msg):
            return msg
        case .rateLimitExceeded(let msg, let retryAfter):
            if let retryAfter, retryAfter > 0 {
                return "\(msg) Please wait \(retryAfter) seconds and try again."
            }
            return msg
        case .payloadTooLarge(let msg):
            return msg.isEmpty ? "Request payload exceeded the maximum allowed size." : msg
        }
    }
}

struct JWTClaims: Codable, Equatable {
    let userID: String?
    let username: String?
    let subscriber: Bool?
    let termsApproved: Bool?
    let limitation: String?
    let deviceHash: String?
    let sessionDowngraded: Bool?
    let exp: TimeInterval?

    enum CodingKeys: String, CodingKey {
        case userID = "user_id"
        case username
        case subscriber
        case termsApproved = "terms_approved"
        case limitation
        case deviceHash = "device_hash"
        case sessionDowngraded = "sd"
        case exp
    }

    static func decode(from jwt: String) -> JWTClaims? {
        let parts = jwt.split(separator: ".")
        guard parts.count >= 2 else { return nil }
        var base64 = String(parts[1])
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        while base64.count % 4 != 0 {
            base64.append("=")
        }
        guard let data = Data(base64Encoded: base64) else { return nil }
        return try? JSONDecoder().decode(JWTClaims.self, from: data)
    }

    var isExpired: Bool {
        guard let exp else { return true }
        return Date().timeIntervalSince1970 >= exp
    }

    var remainingSeconds: TimeInterval {
        guard let exp else { return 0 }
        return max(0, exp - Date().timeIntervalSince1970)
    }
}

struct EmptyResponse: Decodable {}

// MARK: - Auth & User DTOs (Strict JSON: No email field)

struct CaptchaResponse: Codable {
    let id: String
    let image: String
}

struct FeaturesResponse: Codable {
    let features: [String]
}

struct TokenExchangeRequest: Encodable {
    let password: String
    let totpCode: String

    enum CodingKeys: String, CodingKey {
        case password
        case totpCode = "totp_code"
    }
}

struct TokenRefreshRequest: Encodable {
    let downgrade: Bool?
}

struct TokenResponse: Codable {
    let accessToken: String
    let tokenType: String
    let expiresIn: Int

    enum CodingKeys: String, CodingKey {
        case accessToken = "access_token"
        case tokenType = "token_type"
        case expiresIn = "expires_in"
    }
}

struct UserRegistrationRequest: Encodable {
    let username: String
    let password: String
    let captchaID: String?
    let captchaSolution: String?

    enum CodingKeys: String, CodingKey {
        case username
        case password
        case captchaID = "captcha_id"
        case captchaSolution = "captcha_solution"
    }
}

struct UserProfile: Codable, Identifiable {
    let id: String
    let username: String
    let totpSecret: String?
    let totpURL: String?
    let recoveryPhrase: String?
    let recoveryKeyHint: String?
    let createdAt: String

    enum CodingKeys: String, CodingKey {
        case id
        case username
        case totpSecret = "totp_secret"
        case totpURL = "totp_url"
        case recoveryPhrase = "recovery_phrase"
        case recoveryKeyHint = "recovery_key_hint"
        case createdAt = "created_at"
    }
}

struct PolicyAgreementRequest: Encodable {
    let termsApproved: Bool
    let privacyApproved: Bool
    let usAdultConsumerConfirmed: Bool
    let termsSHA256: String
    let privacySHA256: String

    enum CodingKeys: String, CodingKey {
        case termsApproved = "terms_approved"
        case privacyApproved = "privacy_approved"
        case usAdultConsumerConfirmed = "us_adult_consumer_confirmed"
        case termsSHA256 = "terms_sha256"
        case privacySHA256 = "privacy_sha256"
    }
}

struct PolicyAgreementResponse: Codable, Identifiable {
    let id: String
    let userID: String
    let termsSHA256: String
    let privacySHA256: String
    let termsApproved: Bool
    let privacyApproved: Bool
    let usAdultConsumerConfirmed: Bool
    let active: Bool
    let agreedAt: String

    enum CodingKeys: String, CodingKey {
        case id
        case userID = "user_id"
        case termsSHA256 = "terms_sha256"
        case privacySHA256 = "privacy_sha256"
        case termsApproved = "terms_approved"
        case privacyApproved = "privacy_approved"
        case usAdultConsumerConfirmed = "us_adult_consumer_confirmed"
        case active
        case agreedAt = "agreed_at"
    }
}

struct AccountRecoveryRequest: Encodable {
    let recoveryPhrase: String
    let newPassword: String
    let captchaID: String?
    let captchaSolution: String?

    enum CodingKeys: String, CodingKey {
        case recoveryPhrase = "recovery_phrase"
        case newPassword = "new_password"
        case captchaID = "captcha_id"
        case captchaSolution = "captcha_solution"
    }
}

struct AccountRecoveryResponse: Codable {
    let username: String
    let totpSecret: String
    let totpURL: String
    let recoveryPhrase: String
    let recoveryKeyHint: String

    enum CodingKeys: String, CodingKey {
        case username
        case totpSecret = "totp_secret"
        case totpURL = "totp_url"
        case recoveryPhrase = "recovery_phrase"
        case recoveryKeyHint = "recovery_key_hint"
    }
}

struct ChangePasswordRequest: Encodable {
    let oldPassword: String
    let newPassword: String
    let newPasswordConfirm: String
    let totpCode: String
    let captchaID: String?
    let captchaSolution: String?

    enum CodingKeys: String, CodingKey {
        case oldPassword = "old_password"
        case newPassword = "new_password"
        case newPasswordConfirm = "new_password_confirm"
        case totpCode = "totp_code"
        case captchaID = "captcha_id"
        case captchaSolution = "captcha_solution"
    }
}

// MARK: - Read-Only Subscription Status (App Store Safe)

struct BillingStatusResponse: Codable {
    let enabled: Bool
    let bypassMode: Bool?
    let isSubscriber: Bool
    let hasActiveSubscription: Bool
    let sessionDowngraded: Bool?
    let status: String
    let billingInterval: String?
    let currentPeriodEnd: String?
    let cancelAtPeriodEnd: Bool
    let hasPortal: Bool

    enum CodingKeys: String, CodingKey {
        case enabled
        case bypassMode = "bypass_mode"
        case isSubscriber = "is_subscriber"
        case hasActiveSubscription = "has_active_subscription"
        case sessionDowngraded = "session_downgraded"
        case status
        case billingInterval = "billing_interval"
        case currentPeriodEnd = "current_period_end"
        case cancelAtPeriodEnd = "cancel_at_period_end"
        case hasPortal = "has_portal"
    }
}

// MARK: - Mobile Widget & Quick-Add DTOs

struct MobileTokenResponse: Codable {
    let accessToken: String
    let tokenType: String
    let expiresIn: Int
    let expiresAt: String
    let limitation: String

    enum CodingKeys: String, CodingKey {
        case accessToken = "access_token"
        case tokenType = "token_type"
        case expiresIn = "expires_in"
        case expiresAt = "expires_at"
        case limitation
    }
}

struct MobileAccountSummary: Codable, Identifiable, Hashable {
    let id: String
    let name: String
    let type: String

    var isCreditCard: Bool {
        let lower = type.lowercased()
        return lower == "credit card" || lower == "credit_card"
    }
}

struct MobileCategorySummary: Codable, Identifiable, Hashable {
    let id: String
    let name: String
    let isDefault: Bool

    enum CodingKeys: String, CodingKey {
        case id
        case name
        case isDefault = "is_default"
    }
}

struct MobileTargetsResponse: Codable {
    let accounts: [MobileAccountSummary]
    let categories: [MobileCategorySummary]
}

struct MobileRecordCreateRequest: Codable, Equatable {
    let value: Double
    let dateSent: String
    let entity: String
    let categoryID: String?

    enum CodingKeys: String, CodingKey {
        case value
        case dateSent = "date_sent"
        case entity
        case categoryID = "category_id"
    }
}

struct MobileRecordCreateResponse: Codable {
    let id: String
    let accountID: String
    let createdAt: String

    enum CodingKeys: String, CodingKey {
        case id
        case accountID = "account_id"
        case createdAt = "created_at"
    }
}

struct MobileVendorSummary: Codable, Hashable, Identifiable {
    let entity: String
    let categoryID: String?

    var id: String { entity.lowercased() }

    enum CodingKeys: String, CodingKey {
        case entity
        case categoryID = "category_id"
    }
}

struct MobileVendorsResponse: Codable, Equatable {
    let accountID: String
    let vendors: [MobileVendorSummary]

    enum CodingKeys: String, CodingKey {
        case accountID = "account_id"
        case vendors
    }
}

struct QueuedMobileSubmission: Codable, Identifiable, Equatable {
    let id: String
    let accountID: String
    let accountName: String
    let payload: MobileRecordCreateRequest
    let queuedAt: Date

    init(
        id: String = UUID().uuidString,
        accountID: String,
        accountName: String,
        payload: MobileRecordCreateRequest,
        queuedAt: Date = Date()
    ) {
        self.id = id
        self.accountID = accountID
        self.accountName = accountName
        self.payload = payload
        self.queuedAt = queuedAt
    }
}

struct AnyEncodable: Encodable {
    private let _encode: (Encoder) throws -> Void

    init(_ wrapped: Encodable) {
        self._encode = wrapped.encode
    }

    func encode(to encoder: Encoder) throws {
        try _encode(encoder)
    }
}
