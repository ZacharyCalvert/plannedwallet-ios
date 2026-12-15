import Foundation
import SwiftUI
import WidgetKit

/// Primary tabs in the iPhone app.
enum AppTab: Hashable {
    case quickAdd
    case account
}

/// Single centralized modal presentation state on RootContentView to avoid SwiftUI simultaneous-sheet collisions.
enum ActiveSheet: Identifiable, Equatable {
    case signIn
    case policyApproval

    var id: String {
        switch self {
        case .signIn:
            return "signIn"
        case .policyApproval:
            return "policyApproval"
        }
    }
}

@MainActor
final class SessionStore: ObservableObject {
    // Full 15-minute session (memory-only; never persisted across launches)
    @Published var standardToken: String = ""
    @Published var username: String = ""
    @Published var claims: JWTClaims?
    @Published var profile: UserProfile?
    @Published var billingStatus: BillingStatusResponse?
    @Published var needsPolicyApproval: Bool = false
    @Published var readOnlyBanner: String = ""

    // 6-month hardware-unlocked Keychain widget token state
    @Published var isWidgetEnrolled: Bool = false
    @Published var widgetUsername: String = ""
    @Published var widgetTokenExpiresAt: String = ""
    @Published var widgetTargets: MobileTargetsResponse = MobileTargetsResponse(accounts: [], categories: [])
    @Published var widgetNotice: String = ""

    // Navigation & single centralized sheet router (prevents SignIn -> PolicyApproval collision)
    @Published var selectedTab: AppTab = .quickAdd
    @Published var quickAddPreselectedAccountID: String?
    @Published var quickAddFocusTrigger: Int = 0
    @Published var activeSheet: ActiveSheet?

    private var lastRefreshAttempt: Date = .distantPast
    private var expiryTimer: Timer?

    init() {
        syncWidgetEnrollmentFromKeychain()
        widgetTargets = WidgetDataStore.loadTargets()
        startExpiryWatchdog()
    }

    deinit {
        expiryTimer?.invalidate()
    }

    var isSignedIn: Bool {
        guard !standardToken.isEmpty, let claims else { return false }
        return !claims.isExpired
    }

    var isSubscriber: Bool {
        claims?.subscriber ?? false
    }

    var isSessionDowngraded: Bool {
        claims?.sessionDowngraded ?? false
    }

    var remainingSessionMinutes: Int {
        Int(ceil((claims?.remainingSeconds ?? 0) / 60.0))
    }

    func syncWidgetEnrollmentFromKeychain() {
        if let active = KeychainStore.readActiveMobileWidgetToken() {
            isWidgetEnrolled = true
            widgetUsername = KeychainStore.read(account: KeychainKeys.mobileWidgetUsername) ?? active.claims.username ?? ""
            widgetTokenExpiresAt = KeychainStore.read(account: KeychainKeys.mobileWidgetTokenExpiresAt) ?? ""
        } else {
            isWidgetEnrolled = false
            widgetUsername = ""
            widgetTokenExpiresAt = ""
        }
    }

    func completeSignIn(username: String, token: String) async {
        self.username = username
        self.standardToken = token
        self.claims = JWTClaims.decode(from: token)
        self.needsPolicyApproval = (self.claims?.termsApproved == false)
        self.widgetNotice = ""

        if needsPolicyApproval {
            activeSheet = .policyApproval
        } else {
            if activeSheet == .signIn {
                activeSheet = nil
            }
            await loadSignedInMetadata()
            _ = await enrollMobileWidgetToken()
        }
    }

    func handlePolicyApproved(newToken: String) async {
        self.standardToken = newToken
        self.claims = JWTClaims.decode(from: newToken)
        self.needsPolicyApproval = (self.claims?.termsApproved == false)
        if !needsPolicyApproval {
            if activeSheet == .policyApproval {
                activeSheet = nil
            }
            await loadSignedInMetadata()
            _ = await enrollMobileWidgetToken()
        }
    }

    func loadSignedInMetadata() async {
        guard isSignedIn else { return }
        do {
            let prof = try await APIClient.shared.fetchUserProfile(username: username, token: standardToken)
            profile = prof
        } catch let err as APIError {
            handleGlobalAPIError(err)
        } catch {}

        do {
            billingStatus = try await APIClient.shared.fetchBillingStatus(token: standardToken)
        } catch {
            // Billing status is informational and optional
        }
    }

    /// Mints and saves a 6-month hardware-locked mobile widget token. Returns nil on success or an error message.
    @discardableResult
    func enrollMobileWidgetToken() async -> String? {
        guard isSignedIn, !needsPolicyApproval else {
            let msg = "Sign in and accept the active policy before enrolling the widget."
            widgetNotice = msg
            return msg
        }
        let deviceID = KeychainStore.getOrCreateMobileDeviceIdentifier()
        do {
            let issued = try await APIClient.shared.issueMobileToken(
                standardToken: standardToken,
                mobileIdentifier: deviceID
            )
            let saveStatus = KeychainStore.saveMobileWidgetToken(
                token: issued.accessToken,
                expiresAtISO: issued.expiresAt,
                username: username
            )
            syncWidgetEnrollmentFromKeychain()
            if !isWidgetEnrolled {
                let msg = saveStatus != errSecSuccess
                    ? "Failed to save mobile token to iPhone Keychain (OSStatus \(saveStatus))."
                    : "Mobile token was issued by the server but could not be verified in Keychain."
                widgetNotice = msg
                return msg
            }
            widgetNotice = ""
            if let syncErr = await refreshWidgetTargets() {
                widgetNotice = "Widget linked, but syncing accounts failed: \(syncErr)"
            }
            return nil
        } catch let err as APIError {
            handleGlobalAPIError(err)
            widgetNotice = err.localizedDescription
            return err.localizedDescription
        } catch {
            widgetNotice = error.localizedDescription
            return error.localizedDescription
        }
    }

    /// Fetches editable cards/accounts and categories for the widget. Returns nil on success or an error message.
    @discardableResult
    func refreshWidgetTargets() async -> String? {
        syncWidgetEnrollmentFromKeychain()
        guard let active = KeychainStore.readActiveMobileWidgetToken() else {
            widgetTargets = MobileTargetsResponse(accounts: [], categories: [])
            return APIError.missingMobileToken.localizedDescription
        }
        let deviceID = KeychainStore.getOrCreateMobileDeviceIdentifier()
        do {
            let fetched = try await APIClient.shared.fetchMobileTargets(
                mobileToken: active.token,
                mobileIdentifier: deviceID
            )
            let sorted = MobileTargetsResponse(
                accounts: Formatters.sortAccountsPrioritizingCreditCards(fetched.accounts),
                categories: fetched.categories
            )
            widgetTargets = sorted
            WidgetDataStore.saveTargets(sorted)
            WidgetCenter.shared.reloadAllTimelines()
            return nil
        } catch let err as APIError {
            if case .tokenRevoked(let msg) = err {
                clearWidgetEnrollment()
                widgetNotice = msg
            } else {
                handleGlobalAPIError(err)
            }
            return err.localizedDescription
        } catch {
            return error.localizedDescription
        }
    }

    func downgradeSessionToBasic() async throws {
        guard isSignedIn else { return }
        let refreshed = try await APIClient.shared.refreshToken(
            username: username,
            token: standardToken,
            downgrade: true
        )
        standardToken = refreshed.accessToken
        claims = JWTClaims.decode(from: refreshed.accessToken)
        await loadSignedInMetadata()
    }

    func recordActivityAndMaybeRefresh() {
        guard isSignedIn, let claims else { return }
        let remaining = claims.remainingSeconds
        guard remaining > 0 && remaining < 300 else { return }
        guard Date().timeIntervalSince(lastRefreshAttempt) > 30 else { return }
        lastRefreshAttempt = Date()

        Task {
            do {
                let res = try await APIClient.shared.refreshToken(username: username, token: standardToken)
                self.standardToken = res.accessToken
                self.claims = JWTClaims.decode(from: res.accessToken)
            } catch let err as APIError {
                handleGlobalAPIError(err)
            } catch {}
        }
    }

    func handleGlobalAPIError(_ error: APIError) {
        switch error {
        case .tokenRevoked:
            signOutStandardSession()
        case .policyApprovalRequired:
            needsPolicyApproval = true
            activeSheet = .policyApproval
        case .readOnlyMaintenance(let msg):
            readOnlyBanner = msg
        default:
            break
        }
    }

    func signOutStandardSession() {
        standardToken = ""
        username = ""
        claims = nil
        profile = nil
        billingStatus = nil
        needsPolicyApproval = false
        if activeSheet == .policyApproval {
            activeSheet = nil
        }
    }

    func clearWidgetEnrollment() {
        KeychainStore.clearMobileWidgetToken()
        WidgetDataStore.clearAll()
        syncWidgetEnrollmentFromKeychain()
        widgetTargets = MobileTargetsResponse(accounts: [], categories: [])
        quickAddPreselectedAccountID = nil
        WidgetCenter.shared.reloadAllTimelines()
    }

    func signOutAll() {
        signOutStandardSession()
        clearWidgetEnrollment()
    }

    func handleIncomingURL(_ url: URL) {
        let parsed = AppConfig.parseQuickAddAccountID(from: url)
        guard parsed.isQuickAdd else { return }
        syncWidgetEnrollmentFromKeychain()
        guard isWidgetEnrolled else {
            widgetNotice = "Sign in once to link this iPhone's widget before logging purchases."
            return
        }
        if needsPolicyApproval {
            activeSheet = .policyApproval
            return
        }
        if activeSheet == .signIn {
            activeSheet = nil
        }
        selectedTab = .quickAdd
        quickAddPreselectedAccountID = parsed.accountID
        quickAddFocusTrigger += 1
    }

    private func startExpiryWatchdog() {
        expiryTimer?.invalidate()
        expiryTimer = Timer.scheduledTimer(withTimeInterval: 15, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self, !self.standardToken.isEmpty else { return }
                if self.claims?.isExpired == true {
                    self.signOutStandardSession()
                }
            }
        }
    }
}
