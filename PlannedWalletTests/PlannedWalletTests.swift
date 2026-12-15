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

    func testCheckingRecordWriteRequestEncodesExplicitNullsForStrictJSON() throws {
        let req = CheckingRecordWriteRequest(
            value: -35.20,
            dateSent: "2026-12-15",
            dateCleared: nil,
            categoryID: nil,
            entity: "Corner Grocery",
            description: "Weekly produce"
        )
        let data = try JSONEncoder().encode(req)
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])

        XCTAssertEqual(json["value"] as? Double, -35.20)
        XCTAssertEqual(json["date_sent"] as? String, "2026-12-15")
        XCTAssertTrue(json["date_cleared"] is NSNull)
        XCTAssertTrue(json["category_id"] is NSNull)
        XCTAssertEqual(json["entity"] as? String, "Corner Grocery")
        XCTAssertEqual(json["description"] as? String, "Weekly produce")
        XCTAssertEqual(
            Set(json.keys),
            ["value", "date_sent", "date_cleared", "category_id", "entity", "description"]
        )
    }

    func testCheckingRunningBalancesTotalsAndExpenseBreakdown() {
        // Newest-first order matching backend GET /accounts/{id}/records
        let records = [
            CheckingRecordDTO(
                id: "r3", accountID: "a1", categoryID: "c-food", reconcileReportID: nil,
                value: -25.50, dateSent: "2026-12-15", dateCleared: nil,
                entity: "Coffee Shop", description: "", createdAt: "2026-12-15T12:00:00Z", updatedAt: "2026-12-15T12:00:00Z"
            ),
            CheckingRecordDTO(
                id: "r2", accountID: "a1", categoryID: "c-food", reconcileReportID: nil,
                value: -74.50, dateSent: "2026-12-10", dateCleared: "2026-12-11",
                entity: "Supermarket", description: "", createdAt: "2026-12-10T12:00:00Z", updatedAt: "2026-12-10T12:00:00Z"
            ),
            CheckingRecordDTO(
                id: "r1", accountID: "a1", categoryID: nil, reconcileReportID: "rep-1",
                value: 1000.00, dateSent: "2026-12-01", dateCleared: "2026-12-01",
                entity: "Employer Payroll", description: "", createdAt: "2026-12-01T12:00:00Z", updatedAt: "2026-12-01T12:00:00Z"
            ),
        ]

        let rows = LedgerCalculations.computeCheckingRows(records)
        XCTAssertEqual(rows.map(\.record.id), ["r3", "r2", "r1"])
        XCTAssertEqual(rows[2].runningBalance, 1000.00)
        XCTAssertEqual(rows[1].runningBalance, 925.50)
        XCTAssertEqual(rows[0].runningBalance, 900.00)
        XCTAssertTrue(rows[2].record.isReconciled)
        XCTAssertFalse(rows[0].record.isCleared)

        let totals = LedgerCalculations.computeCheckingTotals(records)
        XCTAssertEqual(totals.sentBalance, 900.00)
        XCTAssertEqual(totals.clearedBalance, 925.50)
        XCTAssertEqual(totals.pendingCount, 1)
        XCTAssertEqual(totals.clearedCount, 2)

        let trend = LedgerCalculations.computeCheckingTrend(records)
        XCTAssertEqual(trend.map(\.isoDate), ["2026-12-01", "2026-12-10", "2026-12-15"])
        XCTAssertEqual(trend.map(\.value), [1000.00, 925.50, 900.00])

        let categories = [
            CategoryDTO(id: "c-food", userID: nil, name: "Groceries", isDefault: true, createdAt: "", updatedAt: "")
        ]
        let breakdown = LedgerCalculations.computeExpenseBreakdown(records: records, categories: categories)
        XCTAssertEqual(breakdown.count, 1)
        XCTAssertEqual(breakdown[0].name, "Groceries")
        XCTAssertEqual(breakdown[0].totalAmount, 100.00)
        XCTAssertEqual(breakdown[0].recordCount, 2)
        XCTAssertEqual(breakdown[0].sharePercentage, 100.0, accuracy: 0.01)
    }

    func testSnapshotFlowAndLoanSummaryCalculations() {
        let flows = [
            AccountSnapshotFlowDTO(
                id: "f1", accountID: "s1", amount: 1000, flowDate: "2026-01-01",
                description: "Initial", createdAt: "", updatedAt: ""
            ),
            AccountSnapshotFlowDTO(
                id: "f2", accountID: "s1", amount: -200, flowDate: "2026-06-01",
                description: "Withdrawal", createdAt: "", updatedAt: ""
            ),
        ]
        let flowSummary = LedgerCalculations.computeSnapshotFlowSummary(latestValuation: 950, flows: flows)
        XCTAssertEqual(flowSummary?.totalIn, 1000)
        XCTAssertEqual(flowSummary?.totalOut, 200)
        XCTAssertEqual(flowSummary?.netContributed, 800)
        XCTAssertEqual(flowSummary?.netGainLoss, 150)
        XCTAssertEqual(flowSummary?.returnPercentage ?? 0, 15.0, accuracy: 0.01)

        let loanDetails = LoanDetailsDTO(
            startDate: "2024-01-01",
            originalPrincipal: 20000,
            trackingStartDate: "2026-01-01",
            trackingStartPrincipal: 10000,
            lastPaidDate: "2026-02-01"
        )
        let loanRecords = [
            LoanRecordDTO(
                id: "l1", accountID: "loan-1", paymentDate: "2026-02-01",
                paymentAmount: 600, principalRemaining: 9500, description: "Feb payment",
                createdAt: "", updatedAt: ""
            ),
        ]
        let loanMetrics = LedgerCalculations.computeLoanSummary(details: loanDetails, records: loanRecords)
        XCTAssertEqual(loanMetrics.currentPrincipal, 9500)
        XCTAssertEqual(loanMetrics.percentPaidDown, 52.5, accuracy: 0.01)
        XCTAssertEqual(loanMetrics.observedInterestPaid, 100)
        XCTAssertTrue(loanMetrics.isBaselineScoped)
    }

    func testPerspectiveViewDecodesTrendAndAccountContributions() throws {
        let json = """
        {
          "perspective": {
            "id": "p-1",
            "user_id": "u-1",
            "name": "Net Worth",
            "description": "All accounts",
            "access_level": "admin",
            "created_at": "2026-01-01T00:00:00Z",
            "updated_at": "2026-12-15T00:00:00Z"
          },
          "settings": {
            "id": "ps-1",
            "perspective_id": "p-1",
            "show_financial_trend": true,
            "show_categories": true,
            "show_earmarks": false,
            "calculate_average_daily_spend": true,
            "track_ruined_date": false
          },
          "accounts": [],
          "current_total_value": 12450.75,
          "trend": [
            {
              "date": "2026-12-15",
              "total_value": 12450.75,
              "account_values": { "a-1": 15000.0, "a-loan": -2549.25 }
            }
          ],
          "average_daily_spend": 65.25
        }
        """.data(using: .utf8)!

        let decoded = try JSONDecoder().decode(PerspectiveViewDTO.self, from: json)
        XCTAssertEqual(decoded.perspective.name, "Net Worth")
        XCTAssertEqual(decoded.currentTotalValue, 12450.75)
        XCTAssertEqual(decoded.trend?.first?.accountValues?["a-loan"], -2549.25)
        XCTAssertEqual(decoded.averageDailySpend, 65.25)
    }
}
