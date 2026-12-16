import CryptoKit
import Foundation

final class APIClient {
    static let shared = APIClient()

    private let session: URLSession
    private let decoder = JSONDecoder()
    private let encoder = JSONEncoder()

    init(session: URLSession = .shared) {
        self.session = session
    }

    private func buildURL(_ path: String) throws -> URL {
        guard let url = URL(string: path, relativeTo: AppConfig.baseURL())?.absoluteURL else {
            throw APIError.invalidURL
        }
        return url
    }

    static func mapHTTPError(status: Int, code: String, message: String, retryAfterHeader: String?) -> APIError {
        if status == 401 && (code == "TOKEN_REVOKED" || code == "INVALID_MOBILE_IDENTIFIER" || code == "UNAUTHORIZED") {
            return .tokenRevoked(message)
        }
        if status == 403 && code == "POLICY_APPROVAL_REQUIRED" {
            return .policyApprovalRequired(message)
        }
        if status == 403 && code == "TIER_LIMIT_EXCEEDED" {
            return .tierLimitExceeded(message)
        }
        if status == 403 && code == "ACCOUNT_LIMIT_EXCEEDED" {
            return .accountLimitExceeded(message)
        }
        if status == 413 || code == "PAYLOAD_TOO_LARGE" {
            return .payloadTooLarge(message)
        }
        if status == 429 || code == "RATE_LIMIT_EXCEEDED" {
            let seconds = retryAfterHeader.flatMap { Int($0.trimmingCharacters(in: .whitespaces)) }
            return .rateLimitExceeded(message: message, retryAfterSeconds: seconds)
        }
        if status == 503 && code == "READ_ONLY_MODE" {
            return .readOnlyMaintenance(message)
        }
        return .httpError(status: status, code: code, message: message)
    }

    /// Returns true when an error indicates a connectivity drop, timeout, captive portal,
    /// or non-JSON CDN/edge geo-restriction (e.g., outside US networks) rather than a backend API rejection.
    static func isQueueableNetworkError(_ error: Error) -> Bool {
        if let urlError = error as? URLError {
            return isConnectivityURLErrorCode(urlError.code)
        }
        let nsError = error as NSError
        if nsError.domain == NSURLErrorDomain {
            return isConnectivityURLErrorCode(URLError.Code(rawValue: nsError.code))
        }
        if let apiError = error as? APIError,
           case .httpError(let status, let code, _) = apiError {
            if status == 0 && code == "NETWORK_ERROR" {
                return true
            }
            // Non-JSON HTTP 403 / 502 / 503 / 504 come from edge geo-blocks, captive portals, or transient gateways
            // (real Planned Wallet backend errors always decode as structured JSON APIErrorPayload codes).
            if (status == 403 || status == 502 || status == 503 || status == 504) && code == "HTTP_\(status)" {
                return true
            }
        }
        return false
    }

    private static func isConnectivityURLErrorCode(_ code: URLError.Code) -> Bool {
        switch code {
        case .notConnectedToInternet,
             .networkConnectionLost,
             .timedOut,
             .cannotFindHost,
             .cannotConnectToHost,
             .dnsLookupFailed,
             .dataNotAllowed,
             .internationalRoamingOff,
             .callIsActive,
             .cannotLoadFromNetwork,
             .resourceUnavailable,
             .secureConnectionFailed:
            return true
        default:
            return false
        }
    }

    func request<T: Decodable>(
        method: String,
        path: String,
        token: String? = nil,
        mobileIdentifier: String? = nil,
        isWidget: Bool = false,
        body: Encodable? = nil
    ) async throws -> T {
        let url = try buildURL(path)
        var req = URLRequest(url: url)
        req.httpMethod = method
        req.timeoutInterval = 20
        req.cachePolicy = .reloadIgnoringLocalCacheData
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.setValue(AppConfig.clientID(isWidget: isWidget), forHTTPHeaderField: "X-Client-ID")
        req.setValue(AppConfig.makeW3CTraceparent(), forHTTPHeaderField: "traceparent")
        if let token, !token.isEmpty {
            req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        if let mobileIdentifier, !mobileIdentifier.isEmpty {
            req.setValue(mobileIdentifier, forHTTPHeaderField: "X-Mobile-Identifier")
        }
        if let body {
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = try encoder.encode(AnyEncodable(body))
        }

        let (data, response) = try await session.data(for: req)
        guard let http = response as? HTTPURLResponse else {
            throw APIError.httpError(status: 0, code: "NETWORK_ERROR", message: "No HTTP response.")
        }
        if (200..<300).contains(http.statusCode) {
            if let empty = EmptyResponse() as? T {
                return empty
            }
            do {
                return try decoder.decode(T.self, from: data)
            } catch {
                throw APIError.decodingError(error.localizedDescription)
            }
        }

        let retryAfter = http.value(forHTTPHeaderField: "Retry-After")
        if let errPayload = try? decoder.decode(APIErrorPayload.self, from: data) {
            throw Self.mapHTTPError(
                status: http.statusCode,
                code: errPayload.error,
                message: errPayload.message,
                retryAfterHeader: retryAfter
            )
        }
        throw Self.mapHTTPError(
            status: http.statusCode,
            code: "HTTP_\(http.statusCode)",
            message: "Request failed with status \(http.statusCode).",
            retryAfterHeader: retryAfter
        )
    }

    // MARK: - System, CAPTCHA & Dynamic Policy PDF SHA-256

    func fetchFeatures() async throws -> FeaturesResponse {
        try await request(method: "GET", path: "/api/v1/features")
    }

    func fetchCaptcha() async throws -> CaptchaResponse {
        try await request(method: "GET", path: "/api/v1/captcha")
    }

    func fetchPDFSHA256(path: String) async throws -> String {
        let url = try buildURL(path)
        var req = URLRequest(url: url)
        req.httpMethod = "GET"
        req.timeoutInterval = 20
        req.cachePolicy = .reloadIgnoringLocalCacheData
        req.setValue(AppConfig.clientID(), forHTTPHeaderField: "X-Client-ID")
        req.setValue(AppConfig.makeW3CTraceparent(), forHTTPHeaderField: "traceparent")
        let (data, response) = try await session.data(for: req)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw APIError.httpError(status: 0, code: "PDF_LOAD_ERROR", message: "Failed to load policy document \(path).")
        }
        let digest = SHA256.hash(data: data)
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    // MARK: - Authentication & Users (Zero Email)

    func registerUser(_ payload: UserRegistrationRequest) async throws -> UserProfile {
        try await request(method: "POST", path: "/api/v1/users", body: payload)
    }

    func exchangeToken(username: String, password: String, totpCode: String) async throws -> TokenResponse {
        let encoded = AppConfig.encodePathSegment(username)
        return try await request(
            method: "POST",
            path: "/api/v1/users/\(encoded)/token",
            body: TokenExchangeRequest(password: password, totpCode: totpCode)
        )
    }

    func refreshToken(username: String, token: String, downgrade: Bool = false) async throws -> TokenResponse {
        let encoded = AppConfig.encodePathSegment(username)
        return try await request(
            method: "POST",
            path: "/api/v1/users/\(encoded)/token/refresh",
            token: token,
            body: downgrade ? TokenRefreshRequest(downgrade: true) : nil
        )
    }

    func fetchUserProfile(username: String, token: String) async throws -> UserProfile {
        let encoded = AppConfig.encodePathSegment(username)
        return try await request(method: "GET", path: "/api/v1/users/\(encoded)", token: token)
    }

    func submitPolicyAgreement(
        username: String,
        token: String,
        payload: PolicyAgreementRequest
    ) async throws -> PolicyAgreementResponse {
        let encoded = AppConfig.encodePathSegment(username)
        return try await request(
            method: "POST",
            path: "/api/v1/users/\(encoded)/policy-agreements",
            token: token,
            body: payload
        )
    }

    func recoverAccount(username: String, payload: AccountRecoveryRequest) async throws -> AccountRecoveryResponse {
        let encoded = AppConfig.encodePathSegment(username)
        return try await request(method: "POST", path: "/api/v1/users/\(encoded)/recover", body: payload)
    }

    func changePassword(username: String, token: String, payload: ChangePasswordRequest) async throws {
        let encoded = AppConfig.encodePathSegment(username)
        let _: EmptyResponse = try await request(
            method: "POST",
            path: "/api/v1/users/\(encoded)/password",
            token: token,
            body: payload
        )
    }

    // MARK: - Read-Only Billing Status (App Store Safe)

    func fetchBillingStatus(token: String) async throws -> BillingStatusResponse {
        try await request(method: "GET", path: "/api/v1/billing/status", token: token)
    }

    // MARK: - Dedicated Mobile Widget Endpoints

    func issueMobileToken(standardToken: String, mobileIdentifier: String) async throws -> MobileTokenResponse {
        try await request(
            method: "POST",
            path: "/api/v1/mobile/token",
            token: standardToken,
            mobileIdentifier: mobileIdentifier
        )
    }

    func fetchMobileTargets(
        mobileToken: String,
        mobileIdentifier: String,
        isWidget: Bool = false
    ) async throws -> MobileTargetsResponse {
        try await request(
            method: "GET",
            path: "/api/v1/mobile/accounts",
            token: mobileToken,
            mobileIdentifier: mobileIdentifier,
            isWidget: isWidget
        )
    }

    func fetchMobileAccountVendors(
        mobileToken: String,
        mobileIdentifier: String,
        accountID: String,
        isWidget: Bool = false
    ) async throws -> MobileVendorsResponse {
        let encoded = AppConfig.encodePathSegment(accountID)
        return try await request(
            method: "GET",
            path: "/api/v1/mobile/accounts/\(encoded)/vendors",
            token: mobileToken,
            mobileIdentifier: mobileIdentifier,
            isWidget: isWidget
        )
    }

    func createMobileRecord(
        mobileToken: String,
        mobileIdentifier: String,
        accountID: String,
        payload: MobileRecordCreateRequest,
        isWidget: Bool = false
    ) async throws -> MobileRecordCreateResponse {
        let encoded = AppConfig.encodePathSegment(accountID)
        return try await request(
            method: "POST",
            path: "/api/v1/mobile/accounts/\(encoded)/records",
            token: mobileToken,
            mobileIdentifier: mobileIdentifier,
            isWidget: isWidget,
            body: payload
        )
    }
}
