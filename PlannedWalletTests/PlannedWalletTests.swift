import XCTest
@testable import PlannedWallet

final class PlannedWalletTests: XCTestCase {
    func testUserRegistrationRequestOmitsEmailForStrictJSON() throws {
        let req = UserRegistrationRequest(
            username: "alex_budget",
            password: "StrongPassword123!",
            captchaID: "cap-1",
            captchaSolution: "ABC123"
        )
        let data = try JSONEncoder().encode(req)
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])

        XCTAssertEqual(json["username"] as? String, "alex_budget")
        XCTAssertEqual(json["password"] as? String, "StrongPassword123!")
        XCTAssertEqual(json["captcha_id"] as? String, "cap-1")
        XCTAssertEqual(json["captcha_solution"] as? String, "ABC123")
        XCTAssertNil(json["email"], "Registration DTO must never emit deprecated email field.")
        XCTAssertEqual(Set(json.keys), ["username", "password", "captcha_id", "captcha_solution"])
    }

    func testMobileRecordCreateRequestMatchesStrictMobileContract() throws {
        let req = MobileRecordCreateRequest(
            value: -42.75,
            dateSent: "2026-12-14",
            entity: "Corner Grocery",
            categoryID: "cat-groceries"
        )
        let data = try JSONEncoder().encode(req)
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])

        XCTAssertEqual(json["value"] as? Double, -42.75)
        XCTAssertEqual(json["date_sent"] as? String, "2026-12-14")
        XCTAssertEqual(json["entity"] as? String, "Corner Grocery")
        XCTAssertEqual(json["category_id"] as? String, "cat-groceries")
        XCTAssertEqual(Set(json.keys), ["value", "date_sent", "entity", "category_id"])
    }

    func testJWTClaimsDecodeSupportsSubscriberDowngradeAndMobileLimitation() throws {
        let futureExp = Date().addingTimeInterval(3600).timeIntervalSince1970
        let payload: [String: Any] = [
            "user_id": "u-123",
            "username": "alex_budget",
            "subscriber": false,
            "terms_approved": true,
            "limitation": "mobile",
            "device_hash": "abc123",
            "sd": true,
            "exp": futureExp,
        ]
        let payloadData = try JSONSerialization.data(withJSONObject: payload)
        let encodedPayload = payloadData.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
        let jwt = "eyJhbGciOiJIUzI1NiJ9.\(encodedPayload).signature"

        let claims = try XCTUnwrap(JWTClaims.decode(from: jwt))
        XCTAssertEqual(claims.userID, "u-123")
        XCTAssertEqual(claims.username, "alex_budget")
        XCTAssertEqual(claims.subscriber, false)
        XCTAssertEqual(claims.termsApproved, true)
        XCTAssertEqual(claims.limitation, "mobile")
        XCTAssertEqual(claims.sessionDowngraded, true)
        XCTAssertFalse(claims.isExpired)
        XCTAssertGreaterThan(claims.remainingSeconds, 3500)
    }

    func testFormattersCurrencyAndPositiveAmountParsing() {
        XCTAssertEqual(Formatters.currency(-42.5), "-$42.50")
        XCTAssertEqual(Formatters.currency(1250), "$1,250.00")
        XCTAssertEqual(Formatters.currency(0), "$0.00")

        XCTAssertEqual(Formatters.parsePositiveAmount("$1,234.567"), 1234.57)
        XCTAssertEqual(Formatters.parsePositiveAmount("19.9"), 19.9)
        XCTAssertNil(Formatters.parsePositiveAmount("0"))
        XCTAssertNil(Formatters.parsePositiveAmount("-12.00"))
        XCTAssertNil(Formatters.parsePositiveAmount("abc"))
    }

    func testSortAccountsPrioritizesCreditCardsFirst() {
        let input = [
            MobileAccountSummary(id: "3", name: "Emergency Reserve Savings", type: "savings"),
            MobileAccountSummary(id: "2", name: "Primary Everyday Checking", type: "checking"),
            MobileAccountSummary(id: "1", name: "Travel Credit Card", type: "credit card"),
            MobileAccountSummary(id: "0", name: "Daily Credit Card", type: "credit card"),
        ]
        let sorted = Formatters.sortAccountsPrioritizingCreditCards(input)
        XCTAssertEqual(sorted.map(\.id), ["0", "1", "2", "3"])
        XCTAssertTrue(sorted[0].isCreditCard)
        XCTAssertFalse(sorted[2].isCreditCard)

        let preferredFirst = Formatters.orderAccountsWithPreferredFirst(input, preferredID: "3")
        XCTAssertEqual(preferredFirst.map(\.id), ["3", "0", "1", "2"])
        XCTAssertEqual(Array(preferredFirst.prefix(3)).map(\.id), ["3", "0", "1"])

        // Exact 3-slot assignment
        let exactThree = Formatters.orderAccountsForSlots(input, preferredIDs: ["3", "2", "1"], limit: 3)
        XCTAssertEqual(exactThree.map(\.id), ["3", "2", "1"])

        // Partial slot assignment (only middle slot set -> fills slots 1 & 3 with top remaining)
        let middleOnly = Formatters.orderAccountsForSlots(input, preferredIDs: [nil, "3", nil], limit: 3)
        XCTAssertEqual(middleOnly.map(\.id), ["0", "3", "1"])

        // Duplicate selection deduplicates gracefully
        let duplicate = Formatters.orderAccountsForSlots(input, preferredIDs: ["2", "2", nil], limit: 3)
        XCTAssertEqual(duplicate.map(\.id), ["2", "0", "1"])

        // Explicit `.none` omits the slot instead of auto-filling it
        let twoCardsOnly = Formatters.resolveAccountSlots(
            input,
            choices: [.account("3"), .account("1"), .none]
        )
        XCTAssertEqual(twoCardsOnly.map(\.id), ["3", "1"])
    }

    func testQuickAddDeepLinkRoundTrip() {
        let url = AppConfig.quickAddDeepLink(accountID: "acc-cc-42")
        XCTAssertEqual(url.absoluteString, "plannedwallet://quick-add?accountId=acc-cc-42")

        let parsed = AppConfig.parseQuickAddAccountID(from: url)
        XCTAssertTrue(parsed.isQuickAdd)
        XCTAssertEqual(parsed.accountID, "acc-cc-42")

        let fallback = AppConfig.parseQuickAddAccountID(from: URL(string: "plannedwallet://quick-add")!)
        XCTAssertTrue(fallback.isQuickAdd)
        XCTAssertNil(fallback.accountID)

        let unrelated = AppConfig.parseQuickAddAccountID(from: URL(string: "https://www.plannedwallet.com")!)
        XCTAssertFalse(unrelated.isQuickAdd)
    }

    func testAPIClientErrorMappingCoversHardenedStatusCodes() {
        XCTAssertEqual(
            APIClient.mapHTTPError(status: 401, code: "TOKEN_REVOKED", message: "Revoked", retryAfterHeader: nil),
            .tokenRevoked("Revoked")
        )
        XCTAssertEqual(
            APIClient.mapHTTPError(status: 401, code: "INVALID_MOBILE_IDENTIFIER", message: "Device mismatch", retryAfterHeader: nil),
            .tokenRevoked("Device mismatch")
        )
        XCTAssertEqual(
            APIClient.mapHTTPError(status: 401, code: "UNAUTHORIZED", message: "Expired", retryAfterHeader: nil),
            .tokenRevoked("Expired")
        )
        XCTAssertEqual(
            APIClient.mapHTTPError(status: 401, code: "INVALID_CREDENTIALS", message: "Bad password", retryAfterHeader: nil),
            .httpError(status: 401, code: "INVALID_CREDENTIALS", message: "Bad password")
        )
        XCTAssertEqual(
            APIClient.mapHTTPError(status: 403, code: "POLICY_APPROVAL_REQUIRED", message: "Accept", retryAfterHeader: nil),
            .policyApprovalRequired("Accept")
        )
        XCTAssertEqual(
            APIClient.mapHTTPError(status: 403, code: "TIER_LIMIT_EXCEEDED", message: "Upgrade", retryAfterHeader: nil),
            .tierLimitExceeded("Upgrade")
        )
        XCTAssertEqual(
            APIClient.mapHTTPError(status: 403, code: "ACCOUNT_LIMIT_EXCEEDED", message: "Cap hit", retryAfterHeader: nil),
            .accountLimitExceeded("Cap hit")
        )
        XCTAssertEqual(
            APIClient.mapHTTPError(status: 413, code: "PAYLOAD_TOO_LARGE", message: "Too large", retryAfterHeader: nil),
            .payloadTooLarge("Too large")
        )
        XCTAssertEqual(
            APIClient.mapHTTPError(status: 429, code: "RATE_LIMIT_EXCEEDED", message: "Slow down", retryAfterHeader: "45"),
            .rateLimitExceeded(message: "Slow down", retryAfterSeconds: 45)
        )
        XCTAssertEqual(
            APIClient.mapHTTPError(status: 503, code: "READ_ONLY_MODE", message: "Maintenance", retryAfterHeader: nil),
            .readOnlyMaintenance("Maintenance")
        )
    }

    func testBillingStatusResponseDecodesReadOnlyFields() throws {
        let json = """
        {
          "enabled": true,
          "bypass_mode": false,
          "is_subscriber": true,
          "has_active_subscription": true,
          "session_downgraded": false,
          "status": "active",
          "billing_interval": "year",
          "current_period_end": "2027-06-01T00:00:00Z",
          "cancel_at_period_end": false,
          "has_portal": true
        }
        """.data(using: .utf8)!

        let decoded = try JSONDecoder().decode(BillingStatusResponse.self, from: json)
        XCTAssertTrue(decoded.enabled)
        XCTAssertTrue(decoded.isSubscriber)
        XCTAssertEqual(decoded.billingInterval, "year")
        XCTAssertEqual(decoded.sessionDowngraded, false)
        XCTAssertFalse(decoded.cancelAtPeriodEnd)
    }

    func testComposeKeychainAccessGroupHandlesTeamPrefixAndUnresolvedVars() {
        XCTAssertEqual(
            AppConfig.composeKeychainAccessGroup(teamID: "AB12CD34EF", group: "com.plannedwallet.iphone.shared"),
            "AB12CD34EF.com.plannedwallet.iphone.shared"
        )
        XCTAssertEqual(
            AppConfig.composeKeychainAccessGroup(teamID: "AB12CD34EF", group: "AB12CD34EF.com.plannedwallet.iphone.shared"),
            "AB12CD34EF.com.plannedwallet.iphone.shared"
        )
        XCTAssertNil(AppConfig.composeKeychainAccessGroup(teamID: "", group: "com.plannedwallet.iphone.shared"))
        XCTAssertNil(AppConfig.composeKeychainAccessGroup(teamID: "$(DEVELOPMENT_TEAM)", group: "com.plannedwallet.iphone.shared"))
    }

    func testEncodePathSegmentEscapesSlashesAndQueries() {
        XCTAssertEqual(AppConfig.encodePathSegment("alice/bob?x=1"), "alice%2Fbob%3Fx=1")
        XCTAssertEqual(AppConfig.encodePathSegment("alex_budget-1"), "alex_budget-1")
    }

    func testW3CTraceparentFormatAndNonZeroIDs() {
        let tp = AppConfig.makeW3CTraceparent()
        let parts = tp.split(separator: "-")
        XCTAssertEqual(parts.count, 4)
        XCTAssertEqual(parts[0], "00")
        XCTAssertEqual(parts[1].count, 32)
        XCTAssertEqual(parts[2].count, 16)
        XCTAssertEqual(parts[3], "01")
        XCTAssertNotEqual(String(parts[1]), String(repeating: "0", count: 32))
        XCTAssertNotEqual(String(parts[2]), String(repeating: "0", count: 16))
    }

    func testDisplayDateAndISOFormattingAvoidTimezoneShift() {
        XCTAssertEqual(Formatters.displayDate(fromISO: "2027-06-01T00:00:00Z"), "06/01/2027")
        XCTAssertEqual(Formatters.displayDate(fromISO: "2026-12-14"), "12/14/2026")
        XCTAssertEqual(Formatters.displayDate(fromISO: "not-a-date"), "not-a-date")

        var utcCal = Calendar(identifier: .gregorian)
        utcCal.timeZone = TimeZone(secondsFromGMT: 0)!
        let date = utcCal.date(from: DateComponents(year: 2026, month: 12, day: 14, hour: 12))!
        XCTAssertEqual(Formatters.isoString(from: date, calendar: utcCal), "2026-12-14")
    }
}
