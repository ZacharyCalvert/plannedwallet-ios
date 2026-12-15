# Planned Wallet — Native iPhone App & Quick-Expense Widget

Native SwiftUI iPhone application and WidgetKit extension for **Planned Wallet**, built for fast, privacy-first credit card and bank expense logging directly to `https://www.plannedwallet.com` (Production) or `https://stage.plannedwallet.com` (Stage).

> **New here and want to install on your iPhone right now?** Follow [LOCAL.md](LOCAL.md) for step-by-step Xcode, Apple Developer Portal, and physical iPhone installation instructions.

---

## MVP Capabilities

- **Zero-Email Native Auth**: Sign In (Username + Password + RFC 6238 TOTP), Registration (with CAPTCHA, zero email collected), and 12-Word Recovery Phrase flow matching the strict JSON backend contract.
- **Dynamic Policy Acceptance**: Fetches live PDFs (`/terms-of-use.pdf`, `/privacy-and-security-policy.pdf`), computes their SHA-256 digests on-device with `CryptoKit`, and submits `POST /api/v1/users/{username}/policy-agreements`.
- **6-Month Hardware-Locked Widget Token**: Mints a write-only, device-bound JWT (`POST /api/v1/mobile/token`) bound to a per-device `X-Mobile-Identifier` UUID stored in the shared iOS Keychain.
- **Fast Credit Card & Account Quick Entry**: Credit cards are sorted first, paired with an Expense (`-`) / Deposit (`+`) toggle, decimal keypad, recent-merchant quick chips, date picker, and synced categories (`POST /api/v1/mobile/accounts/{accountId}/records`).
- **Home Screen & Lock Screen Widgets (`WidgetKit`)**:
  - **Small Home Screen**: One-tap launch to your preferred credit card + last logged transaction summary.
  - **Medium Home Screen**: Up to 3 cards/accounts side-by-side with deep links (`plannedwallet://quick-add?accountId=...`).
  - **Lock Screen (`accessoryCircular` & `accessoryRectangular`)**: Privacy-redacted while locked (`.privacySensitive()`).
- **Shortcuts, Siri & Action Button (`AppIntents`)**: `AddMobileExpenseIntent` ("Log Planned Wallet Expense") submits directly via the mobile API once unlocked.
- **App Store–Safe Subscription Status**: Read-only tier pill (`BASIC` / `PREMIUM`) backed by `GET /api/v1/billing/status` plus optional in-session **"Hide Premium Features"** downgrade (`POST /api/v1/users/{username}/token/refresh` with `{"downgrade": true}`), with zero external checkout links.

---

## Security & Privacy Model

1. **Unlock-Required Expense Submission**:
   - The 6-month widget JWT and device identifier are stored in the shared Keychain with `kSecAttrAccessibleWhenUnlockedThisDeviceOnly` — unreadable while the iPhone is locked and never synced to iCloud backups.
   - `AddMobileExpenseIntent` enforces `IntentAuthenticationPolicy.requiresAuthentication` (Face ID, Touch ID, or Passcode).
   - Lock Screen widgets redact card names and recent spend with `.privacySensitive()` and require unlock before opening the quick-add sheet.
2. **Write-Only Mobile Scope & Zero Balances on Device**:
   - The mobile token (`limitation: "mobile"`) can only fetch eligible account names/types + categories (`GET /api/v1/mobile/accounts`) and append new records (`POST /api/v1/mobile/accounts/{accountId}/records`).
   - Account balances, statements, and transaction histories are never cached on the phone.
3. **Strict API Hygiene**:
   - Every HTTP request sends `X-Client-ID` (`plannedwallet-ios` / `plannedwallet-ios-widget`) and a W3C `traceparent` header.
   - Request DTOs strictly emit documented OpenAPI fields (`DisallowUnknownFields` compliant) and handle `401 TOKEN_REVOKED`, `403 POLICY_APPROVAL_REQUIRED`, `403 TIER_LIMIT_EXCEEDED`, `403 ACCOUNT_LIMIT_EXCEEDED`, `413 PAYLOAD_TOO_LARGE`, `429 RATE_LIMIT_EXCEEDED` (with `Retry-After`), and `503 READ_ONLY_MODE`.

---

## Project Structure

```
ios-mobile/
├── Config/
│   └── Base.xcconfig                 # Shared build settings (includes optional Local.xcconfig)
├── Local.xcconfig.example            # Template for local Apple Development Team ID
├── Makefile                          # generate, open, test, build-prod, build-stage, clean
├── project.yml                       # XcodeGen spec (PlannedWallet-Prod & PlannedWallet-Stage)
├── PlannedWallet/
│   ├── Assets.xcassets/              # Brand icon, logo, and AccentColor
│   ├── Info.plist                    # URL scheme (plannedwallet://), PWTargetHost, group IDs
│   ├── PlannedWallet.entitlements    # App Group + Keychain Sharing
│   └── Sources/
│       ├── App/PlannedWalletApp.swift
│       ├── Core/                     # AppConfig, KeychainStore, Models, Formatters, APIClient, SessionStore
│       └── Features/                 # Auth, QuickAdd, Settings
├── PlannedWalletWidget/
│   ├── Info.plist                    # WidgetKit extension plist
│   ├── PlannedWalletWidget.entitlements
│   └── Sources/                      # WidgetDataStore, AddExpenseIntent, PlannedWalletWidget
├── PlannedWalletTests/
│   └── PlannedWalletTests.swift      # Unit tests for DTOs, JWT decoding, formatters, errors, deep links
├── .github/workflows/
│   └── ios-iphone.yml                # macOS CI: XcodeGen, simulator tests, unsigned/signed IPA
├── LOCAL.md                          # Local macOS → physical iPhone installation guide
└── ROADMAP.md                        # Phased parity roadmap for post-MVP native features
```

---

## Xcode Schemes & Bundle Identifiers

| Scheme | Default Host | Build Configs |
| :--- | :--- | :--- |
| **`PlannedWallet-Prod`** | `www.plannedwallet.com` | `Debug-Prod`, `Release-Prod` |
| **`PlannedWallet-Stage`** | `stage.plannedwallet.com` | `Debug-Stage`, `Release-Stage` |

- **Main App Bundle ID**: `com.plannedwallet.iphone`
- **Widget Extension Bundle ID**: `com.plannedwallet.iphone.widget`
- **Unit Test Bundle ID**: `com.plannedwallet.iphone.tests`
- **App Group**: `group.com.plannedwallet.iphone`
- **Shared Keychain Group**: `$(AppIdentifierPrefix)com.plannedwallet.iphone.shared`

---

## CI / CD Workflow

`.github/workflows/ios-iphone.yml` runs on `macos-latest` with least-privilege `permissions: contents: read`, SHA-pinned GitHub Actions, and a strict two-job security boundary suited for a **public repository**:
- **`test-and-build-unsigned`** (PRs, branch pushes, and dispatches — **zero signing secrets**): generates the Xcode project via XcodeGen, lints all `.plist` and `.entitlements` files, runs `PlannedWalletTests` on an iPhone Simulator, and uploads only an **unsigned** Release `.ipa` artifact (containing no certificates, provisioning profiles, or device UDIDs).
- **`sign-and-upload-testflight`** (restricted to `v*` tags on `main` or explicit `workflow_dispatch` with `release_to_testflight: true`, gated by the protected **`ios-release`** GitHub Environment and operator allowlist): reads signing and App Store Connect API secrets strictly from Environment Secrets via `env:`, exports a signed `.ipa` into `$RUNNER_TEMP`, uploads directly to Apple TestFlight (`xcrun altool`), never publishes signed `.ipa` files as public artifacts, and wipes the temporary keychain, `.p12`, `.p8`, and provisioning profiles in `if: always()`.

See [ROADMAP.md](ROADMAP.md) for planned post-MVP native iOS features.
