# Planned Wallet iOS — Feature Roadmap & API Parity Tracker

This roadmap is the single source of truth for the phased expansion of the native **Planned Wallet** iPhone app (`ios-mobile`) from the **Widget & Quick-Add MVP** toward full web-app parity. Whenever backend API contracts, validation rules, payloads, or user-facing web UI workflows change in the main repository, record them here.

---

## Phase 1 — Widget & Quick-Add MVP (Implemented)

### Core MVP Deliverables
- [x] Zero-email authentication (Sign In with Username + Password + RFC 6238 TOTP, Register with CAPTCHA, 12-Word Recovery Phrase).
- [x] Dynamic Policy Agreement flow computing live SHA-256 hashes of `/terms-of-use.pdf` and `/privacy-and-security-policy.pdf`.
- [x] 6-month hardware-locked, write-only Mobile Widget Token (`POST /api/v1/mobile/token`) shared via `keychain-access-groups` (`kSecAttrAccessibleWhenUnlockedThisDeviceOnly`).
- [x] Credit Card–prioritized Quick Expense Entry (`POST /api/v1/mobile/accounts/{accountId}/records`) with strict JSON DTOs, Expense/Deposit toggle, date picker, categories, and recent merchant chips.
- [x] Home Screen (Small & Medium) and Lock Screen (Circular & Rectangular) `WidgetKit` widgets with `.privacySensitive()` and deep linking (`plannedwallet://quick-add?accountId=...`).
- [x] Unlock-required Shortcuts / Siri / Action Button `AppIntent` (`AddMobileExpenseIntent` with `IntentAuthenticationPolicy.requiresAuthentication`).
- [x] Dual Xcode schemes (`PlannedWallet-Prod` and `PlannedWallet-Stage`) + macOS GitHub Actions CI.

### Incorporated Backend Contract Updates (Implemented in MVP)

#### 1. Removal of Account Email Address (`POST /api/v1/users`, `GET /api/v1/users/{username}`) — [x] Done
- **Breaking Backend / API Changes**:
  - Removed `email` from `users` table (`DROP INDEX IF EXISTS uq_users_lower_email`, `ALTER TABLE users DROP COLUMN IF EXISTS email`), `UserRegistrationRequest`, and `UserResponse`.
  - Because all JSON write endpoints use strict JSON decoding (`DisallowUnknownFields`), sending `"email"` to `POST /api/v1/users` returns `400 Bad Request`.
  - `POST /api/v1/billing/checkout` no longer forwards `customer_email` to Polar; Polar collects the billing email directly at hosted checkout and matches users solely via `external_customer_id = user.ID`.
  - Updated `terms-of-use.pdf` and `privacy-and-security-policy.pdf` (new `PW_TERMS` and `PW_PRIVACY` SHA-256 digests).
- **Mobile Implementation**:
  - `email` omitted from Swift `UserRegistrationRequest` and `UserProfile` DTOs and all auth/settings views.
  - Policy acceptance computes the live SHA-256 digests dynamically from `/terms-of-use.pdf` and `/privacy-and-security-policy.pdf` (`reloadIgnoringLocalCacheData`) rather than hardcoding older digests.

#### 2. Strict JSON Decoding & Tightened Request Body Caps (`413 PAYLOAD_TOO_LARGE`) — [x] Done (Bulk Import Deferred to Phase 2)
- **Backend / API Changes (All `/api/v1/*` JSON write endpoints)**:
  - All JSON request bodies are decoded with `DisallowUnknownFields()` and reject trailing JSON tokens with `400`. Any mobile DTO encoding extra/deprecated keys is rejected.
  - `POST /api/v1/accounts/{accountId}/records/bulk` enforces nested element validation (`entity` 1–255 chars, `description` ≤ 500 chars) on every item in `records`.
  - Tightened `http.MaxBytesReader` caps to **100 KiB** (`102,400` bytes) on standard JSON routes and **1 MiB** on `/records/bulk`. Oversized payloads return `413 Payload Too Large` with `error: "PAYLOAD_TOO_LARGE"`.
- **Mobile Implementation**:
  - All Swift `Encodable` DTOs emit strictly documented OpenAPI fields only (covered by `PlannedWalletTests`).
  - `APIClient` maps HTTP `413` / `PAYLOAD_TOO_LARGE` cleanly to `APIError.payloadTooLarge`.

#### 3. Backend Security Hardening (Session Invalidation, RBAC, Non-Enumeration & Rate Limits) — [x] Core Done
- **Backend / API Changes**:
  - **Web JWT Refresh Invalidation (`401 TOKEN_REVOKED`)**: Password changes (`POST /api/v1/users/{username}/password`), account recovery (`POST /api/v1/users/{username}/recover`), and account deletion increment/remove `users.token_version`, verified on `POST /api/v1/users/{username}/token/refresh`.
  - **Checking/Savings/Credit Card Read-Only Enforcement (`403 FORBIDDEN`)**: Single-record mutations (`POST`, `PUT`, `PATCH`, `DELETE /api/v1/accounts/{accountId}/records*`) strictly require `edit` or `admin` access. *(Applies to Phase 2 full ledger UI.)*
  - **Non-Enumeration (`404`)**: Unauthorized probes against private accounts, assets, or categories consistently return `404` instead of `400`/`403`.
  - **Auth Rate Limiting (`429 RATE_LIMIT_EXCEEDED`)**: Login, registration, recovery, CAPTCHA, password change, and recovery-key rotation endpoints enforce per-IP and per-username rate limits with `Retry-After`.
- **Mobile Implementation**:
  - `401 TOKEN_REVOKED` (and `401 UNAUTHORIZED` / `401 INVALID_MOBILE_IDENTIFIER` on mobile routes) clears cached session/widget tokens and prompts re-authentication.
  - `429 RATE_LIMIT_EXCEEDED` parses `Retry-After` and displays a retry countdown notice.

#### 4. Backend Tier Usage Limits & Authenticated Rate Limiting (`LIMITS.md`) — [x] Done
- **Backend / API Changes**:
  - Enforced Basic vs. Premium entity quotas, per-account monthly/yearly record caps, historical/future date bounds, active mobile token caps (`5` Basic / `10` Premium), idempotent `POST /users/{username}/policy-agreements`, and tier-aware per-user authenticated rate limiting (all startup-overrideable via `PW_LIMIT_*` env vars documented in `LIMITS.md`).
  - Limit rejections return `403 Forbidden` with `error: "TIER_LIMIT_EXCEEDED"` (Basic users) or `error: "ACCOUNT_LIMIT_EXCEEDED"` (Premium hard ceiling), and `429 Too Many Requests` (`RATE_LIMIT_EXCEEDED`) with `Retry-After`.
  - Downgraded Premium → Basic users remain grandfathered on existing accounts/entities and can still view, edit, and add within Basic record/date limits; only creating new entities at/above Basic caps is rejected.
- **Mobile Implementation**:
  - Surfaces `403 TIER_LIMIT_EXCEEDED`, `403 ACCOUNT_LIMIT_EXCEEDED`, and `429 RATE_LIMIT_EXCEEDED` clearly across quick-entry and widget enrollment flows, including active mobile token cap rejections on `POST /api/v1/mobile/token`.

#### 5. Session Downgrade Token Exchange & Tier Pill Indicator — [x] Done
- **Backend / API Changes (`POST /api/v1/users/{username}/token/refresh`)**:
  - Extended `POST /api/v1/users/{username}/token/refresh` with an optional downgrade parameter (`?downgrade=true` query param or JSON body `{"downgrade": true}`; unknown JSON fields are rejected with `400 BAD_REQUEST`).
  - Issuing a downgraded JWT sets `subscriber: false` for the rest of the session. There is **no in-session upgrade path**: subsequent token refreshes preserve `subscriber: false`, and all premium-gated endpoints (`/users/{username}/settings`, `/accounts/{accountId}/flows*`, recurring transfers) return `403 PREMIUM_REQUIRED` until the user signs out and re-authenticates with password + TOTP.
- **Mobile Implementation**:
  - Displays a `PREMIUM` / `BASIC` tier pill in `SettingsView` and offers **"Hide Premium Features (This Session)"** with confirmation when JWT `subscriber == true`.

#### 6. Subscription Billing Endpoints & Feature Flags (Read-Only in iOS) — [x] Read-Only Done
- **Backend API Additions**:
  - `GET /api/v1/features` emits `"billing_enabled"` (and `"billing_bypass"` in non-production `BYPASS_POLAR=true` mode).
  - Authenticated billing endpoints: `GET /api/v1/billing/status`, `POST /api/v1/billing/checkout`, `POST /api/v1/billing/checkout/confirm`, and `POST /api/v1/billing/portal`.
  - Signed webhook endpoint `POST /api/v1/webhooks/polar` syncs `subscriptions` (`polar_subscription_id`, `polar_customer_id`, `status`, `billing_interval`, `cancel_at_period_end`) while keeping existing free-trial and manual comp grants intact.
- **Mobile Implementation & App Store Policy Note**:
  - Displays read-only plan status from `GET /api/v1/billing/status` in `SettingsView`.
  - Intentionally omits external Polar checkout/portal links to remain Apple App Store IAP policy compliant; revisit if/when adding StoreKit 2 IAP or App Store–approved external purchase flows.

---

## Phase 2 — Full Account Ledgers, Reminders, Recurring & Reconciliation

### 1. Account List & Full Checking / Savings / Credit Card Ledger Views
- [ ] Full account list and detail views (`checking`, `savings`, `credit card`) with bottom-up running balance calculation, category management, read-only shared-account UI enforcement (`403 FORBIDDEN` on mutations), and bulk import validation (`entity` 1–255 chars, `description` ≤ 500 chars).
- [ ] In-app **Change Password** (`POST /api/v1/users/{username}/password`) and **Rotate Recovery Key** (`POST /api/v1/users/{username}/recovery-key/rotate`) in Account Settings, clearing stale sessions cleanly on `token_version` bump.

### 2. Checking / Savings / Credit Card Transaction Split Workflow
- **Web UI Behavior (No backend API changes; uses existing `POST /api/v1/accounts/{accountId}/records` and `PUT /api/v1/accounts/{accountId}/records/{recordId}`)**:
  - When editing an unreconciled `checking`, `savings`, or `credit card` transaction, users can tap **Split** to open a modal with:
    - Editable top split row(s) (`Amount`, `Sent` date, optional `Cleared` date) starting at `0.00` and the original sent date, plus a **Split** button to add additional split rows.
    - A read-only bottom row showing the live remaining balance on the original record.
    - **Save Split** validates non-zero same-sign amounts, creates the new split records preserving merchant (`entity`), `category_id`, and `description`, and updates the original record to the remaining balance.
- **Required Mobile UI Work**:
  - [ ] Add a **Split** action to the transaction editor sheet for unreconciled records and replicate the multi-row split modal UX.

### 3. Merchant / Recipient Typeahead Autocomplete on New Records
- **Backend / API Contract (`GET /api/v1/mobile/accounts/{accountId}/vendors`)**:
  - Uses the mobile widget token (`limitation: "mobile"` Bearer JWT + `X-Mobile-Identifier`) and requires `edit` or `admin` access on a `checking`, `savings`, or `credit card` account (`400 INVALID_ACCOUNT_TYPE` for `snapshot`/`asset`/`loan`, `403` for `read`-only or non-mobile token, `404` for unauthorized account).
  - Returns `{ "account_id": "<uuid>", "vendors": [ { "entity": "Corner Grocery", "category_id": "<uuid or null>" } ] }` containing all distinct merchants (trimmed & case-insensitively deduplicated) with `date_sent` within the last **365 days**, paired with each merchant's most recently used `category_id`, ordered most-recently-used first without exposing balances, amounts, or descriptions.
- **Web UI Behavior (No backend API changes; filters existing account `records`)**:
  - When adding a new checking, savings, or credit card record, typing 2+ characters in the `Recipient`/`Sender` field opens a non-blocking case-insensitive dropdown with the top 5 closest matching merchants (prefix matches ranked ahead of mid-string matches, then frequency and recency).
  - Selecting a suggestion populates the field and auto-fills the merchant's most recent category while still allowing free-form typing.
- **Required Mobile UI Work**:
  - [x] Add `MobileVendorSummary` / `MobileVendorsResponse` DTOs, call `GET /api/v1/mobile/accounts/{accountId}/vendors` in Quick Add (mobile token) with App Group offline caching, show a case-insensitive dropdown after 2+ characters that auto-assigns the vendor's last-used category, and queue network/out-of-US failed Quick Add submissions for automatic replay on app open, widget refresh, or Shortcuts run.
  - [ ] Add matching typeahead suggestion chips/dropdown on the payee field in full account detail creation views.

### 4. Credit Card Monthly Payment Alert Reminders (`accounts.alert_on`, `accounts.alert_day`)
- **Backend / API Contract (`POST /api/v1/accounts`, `PATCH /api/v1/accounts/{accountId}`, `POST /api/v1/accounts/{accountId}/alert/paid`)**:
  - Nullable `alert_on` (`YYYY-MM-DD` date) and `alert_day` (`1..31` integer) on `Account` / `AccountResponse`, plus optional `as_of_date` (`YYYY-MM-DD`) on create/patch/paid.
  - Only `credit card` (and `loan`) accounts support alert fields (`400 INVALID_ACCOUNT_TYPE` on other account types); `alert_day` outside `1..31` returns `400 INVALID_ALERT_DAY`.
  - Setting `alert_on: null` or `alert_day: null` on `PATCH /api/v1/accounts/{accountId}` clears both fields and disables the reminder.
  - `POST /api/v1/accounts/{accountId}/alert/paid` requires `edit` or `admin` access (`403 FORBIDDEN` for `read`-only shared users) and advances `alert_on` by **strictly 1 calendar month** while preserving `alert_day` clamped to the target month's last day (e.g., `2026-01-31` → `2026-02-28` → `2026-03-31`).
- **Required Mobile UI Work**:
  - [ ] Add `alertOn: String?` (`alert_on`) and `alertDay: Int?` (`alert_day`) to Swift `Account` / `AccountCreationRequest` / `AccountPatchRequest` DTOs.
  - [ ] On Credit Card creation and Account Detail header, add optional monthly payment reminder toggle + day-of-month (`1..31`) editor and a **Paid** action when due/overdue (`today >= alert_on`).
  - [ ] Surface due/overdue credit card reminder banners (including for `read`-only shared accounts) with **Paid** and session **Hide** buttons, sending client-local `as_of_date`.

### 5. Reconcile Creation Tab Default Cutoff Date & Cutoff Select-All
- **Web UI Behavior (No backend API changes; uses `/api/v1/accounts/{accountId}/reconcile-reports*`)**:
  - Upon the first opening of an account's Reconcile report creation tab, the Sent Cutoff Date filter defaults to the first day of the previous local calendar month (e.g., `11/01/2026` when opened on `12/09/2026`). Subsequent tab switches, clearing filters, or editing the date on that account preserve the user's chosen/cleared value rather than re-applying the default.
  - When a valid Sent Cutoff Date is set, an `[ ] All` select-all checkbox is displayed in the reconcile table header to check/uncheck all matching unreconciled records; it is hidden when no cutoff date is set.
- **Required Mobile UI Work**:
  - [ ] Implement mobile account reconciliation matching this first-open default cutoff date and cutoff-gated select-all checkbox behavior.

### 6. Recurring Transactions Custom Reminder Lead Time (`notify_days`)
- **Backend / API Contract (`POST /api/v1/recurring-transactions`, `PUT /api/v1/recurring-transactions/{recurringId}`, `GET /api/v1/recurring-transactions*`)**:
  - Nullable integer field `notify_days` (`1..90`, or `null`).
  - **Validation Rules**:
    - Rejects `notify_days < 1` (`0` or negative) or `notify_days > 90` with `400 Bad Request` (`INVALID_NOTIFY_DAYS`).
    - Rejects any non-null `notify_days` when `reminder == false` with `400 Bad Request` (`INVALID_NOTIFY_DAYS`).
    - When `reminder == true` and `notify_days == null`, frequency defaults apply (`weekly=2`, `bi-monthly=3`, `monthly=7`, `yearly=30` days).
  - Backend `due_status` (`upcoming`) and `GET /api/v1/recurring-transactions/reminders` evaluate against `notify_days` (or the per-frequency default when `null`).
- **Required Mobile UI Work**:
  - [ ] Add `notifyDays: Int?` (`notify_days`) to Swift `RecurringTransaction` and `RecurringTransactionRequest` DTOs.
  - [ ] When `reminder` is enabled on recurring create/edit forms, show a **"Notify [x] days in advance"** numeric input (`1..90`) pre-populated with the frequency default (`2`, `3`, `7`, or `30` days); when toggled off, hide/clear and send `notify_days: nil`.
  - [ ] Honor `notify_days` in client-side reminder filtering and preserve it during `"Paid"` updates.

### 7. Bill Earmarking (`recurring_transactions.earmark` & `perspective_settings.show_earmarks`)
- **Backend / API Contract**:
  - Added `earmark` boolean (default `false`) to `RecurringTransaction` (`POST/PUT /api/v1/recurring-transactions*`), rejected with `400 Bad Request` (`INVALID_EARMARK`) if `earmark == true` on positive income (`amount > 0`). Responses also return computed `cycle_start_date` and `earmarked_amount`.
  - Added `show_earmarks` boolean (default `false`) to `PerspectiveSettings` (`GET/PUT /api/v1/perspectives/{perspectiveId}/settings`).
  - When `show_earmarks == true` and the perspective owner is viewing (`owner-only`, stripped for shared viewers), `GET /api/v1/perspectives/{perspectiveId}/view` applies current-cycle linear earmark deductions (`clamped [0%, 100%]`) for bills explicitly linked to that perspective (`perspective_recurring_transactions`).
- **Required Mobile UI Work**:
  - [ ] Add **"Earmark toward balance"** toggle for bills (`amount < 0` only) in recurring creation/edit views.
  - [ ] When ≥ 1 earmarked bill links to an account, display **Amount cleared**, **Amount sent**, and **Sent + Earmarks** in account detail plus a **"Show with Earmarks"** toggle on account trend charts (defaulted on).
  - [ ] When a Perspective links ≥ 1 earmarked bill, display a **"Show with Earmarks"** quick toggle on Perspective detail updating `show_earmarks`.

### 8. Recurring Transfer Bills (`recurring_transactions.transfer_account_id` — Premium)
- **Backend / API Contract**:
  - Nullable `transfer_account_id` (UUID) on `RecurringTransaction`, `RecurringTransactionRequest`, and `RecurringTransactionResponse` (`POST/PUT/GET /api/v1/recurring-transactions*`).
  - **Validation Rules**:
    - Allowed on bills (`amount < 0`) only (`400 INVALID_TRANSFER_ACCOUNT` on positive income).
    - Requires a linked source `account_id` and must differ from `account_id` (`400 INVALID_TRANSFER_ACCOUNT`).
    - Setting a new or changed `transfer_account_id` (any destination type: `checking`, `savings`, `credit card`, `snapshot`, or `asset`) requires an active premium subscription (`403 PREMIUM_REQUIRED` for basic users). Preserving an existing unchanged `transfer_account_id` on update/Mark Paid or clearing it to `null` remains permitted for lapsed users.
  - **Atomic Apply (`POST /api/v1/recurring-transactions/{recurringId}/apply`)**:
    - For active premium subscribers, response includes optional `transfer_record` (`CheckingRecordResponse` with `+abs(amount)` on destination `checking`/`savings`/`credit card`) or `transfer_snapshot_flow` (`AccountSnapshotFlowResponse` with `+abs(amount)` money-in flow on destination `snapshot` or `asset` account), created atomically in the same DB transaction as the source deduction and `last_date_applied` update.
    - For basic/lapsed users (`subscriber == false`), applying an existing transfer bill still creates the source deduction (`record`) and updates `last_date_applied`, while skipping the destination transfer leg.
- **Required Mobile UI Work**:
  - [ ] Add `transferAccountId: String?` (`transfer_account_id`) to Swift `RecurringTransaction` / `RecurringTransactionRequest` DTOs and preserve it on `"Mark Paid"` / bill edits even when lapsed.
  - [ ] Show the **"Transfer To (Optional)"** picker and `Source → Destination` badge on Bills only when `subscriber == true`.

---

## Phase 3 — Budgets, Loans, Snapshots/Cash Flows, Assets, Perspectives & Export Parity

### 1. Hide Perspectives & Budgets Until At Least One Account Exists
- **Web UI Behavior (No backend API changes)**:
  - Perspective and Budget creation options, sidebar Perspectives/Budgets lists, pinned perspective balances, and direct perspective/budget views are hidden until the user has at least 1 account.
- **Required Mobile UI Work**:
  - [ ] Hide Perspective and Budget creation/list entry points whenever the user has 0 accounts.

### 2. Decoupled Budgets (`Budget by Spend` & `Budget by Ledger`)
- **Backend / API Contract (`POST/GET /api/v1/budgets`, `GET/PUT/DELETE /api/v1/budgets/{budgetId}`, `POST/GET/PUT/DELETE /api/v1/budgets/{budgetId}/entries*`)**:
  - Decoupled `budgets` CRUD endpoints available to both basic and premium users (`budget_type: "spend"` or `"ledger"`).
  - `ledger` budgets store `start_date` (`YYYY-MM-DD`) and own independent mutable rows in `budget_ledger_entries` (`source_account_id` and `category_id` use `ON DELETE SET NULL`).
  - Accounts (`checking`, `savings`, `credit card`, including shared `read`-only accounts) and categories remain unaware of budgets; deleting an account or category unlinks only the association without deleting the budget or historical ledger entries.
  - Window slicing (`7d`/`30d`/`90d`/`1y`), spend ledger filtering (`value < 0` excluding `excluded_category_ids`), and daily/cumulative savings vs. overspend calculations run client-side.
- **Required Mobile UI Work**:
  - [ ] Add Swift `Budget`, `BudgetRequest`, `BudgetLedgerEntry`, and `BudgetLedgerEntryRequest` DTOs and a dedicated Budgets view supporting both Budget by Spend and Budget by Ledger (with Trend, Ledger/Spend Ledger, and Expense Pie tabs synchronized to the selected window, excluded categories hidden from new/edit ledger entry dropdowns, a confirmation modal warning of N ledger records to be removed and resulting adjusted spend when adding category exclusions, client-side `DELETE` cleanup + post-confirmation banner `"Removed X ledger records resulting in an adjusted spend of Y"`, and per-budget + full-archive CSV export parity).
  - [ ] On new account record creation (`checking`, `savings`, `credit card`), when the entered record is negative spend on a linked account in a non-excluded category matching one or more `ledger` budgets, show an inline **"Skip ledger"** toggle (no blocking modal) and automatically `POST` matching ledger entries on submit unless skipped.

### 3. Loan Accounts & Principal/Payment Tracking (`type: "loan"`)
- **Backend / API Contract (`POST /api/v1/accounts`, `PATCH /api/v1/accounts/{accountId}`, `POST /api/v1/accounts/{accountId}/alert/paid`, `POST/GET/PUT/DELETE /api/v1/accounts/{accountId}/loan-records*`)**:
  - Account type `"loan"` with 1:1 `loan_details` (`start_date`, `original_principal > 0`, optional paired mid-term baseline `tracking_start_date` + `tracking_start_principal >= 0`, and nullable `last_paid_date`).
  - Reuses `accounts.alert_on` and `accounts.alert_day` (1–31) identically to `credit card` accounts; `POST /api/v1/accounts/{accountId}/alert/paid` advances `alert_on` by 1 calendar month and stamps `last_paid_date`.
  - `/api/v1/accounts/{accountId}/loan-records` CRUD stores user-entered `(payment_date, payment_amount >= 0, principal_remaining >= 0, description)` with optional `advance_alert: true` on `POST` returning `{ record, account }`.
  - Budgets, checking records, snapshots, flows, asset stores, and recurring transactions reject `"loan"` with `400 INVALID_ACCOUNT_TYPE`.
  - Perspectives support linking `"loan"` accounts (both at creation via `account_ids` and via `POST /api/v1/perspectives/{perspectiveId}/accounts`); linked loans contribute `-principal_remaining` as negative liability values in `current_total_value` and `trend`.
- **Required Mobile UI Work**:
  - [ ] Add Swift `LoanDetails`, `LoanRecord`, `LoanRecordRequest`, and `LoanRecordCreateResponse` DTOs and a Loan account creation/detail view (Payment Ledger, Principal Trend, Loan Details tabs) showing current principal, % paid down, payments logged, observed interest paid (scoped to `tracking_start_*` when set, with non-advisory disclaimer), optional `advance_alert` toggle when logging a payment, monthly payment reminder banners (`Loan Due` / `Loan Payment Due`), pinned principal support, CSV export parity, allowing `loan` accounts in Perspective pickers (with negative principal values in perspective trends), and excluding `loan` accounts from Budget/Recurring pickers.

### 4. Snapshot & Asset Account Cash Flows (Money In / Money Out & Net Gain/Loss — Premium)
- **Backend / API Contract**:
  - `account_snapshot_flows` table (`id`, `account_id`, `amount <> 0`, `flow_date`, `description`, `created_at`, `updated_at`) permitting multiple flows per day on both `snapshot` and `asset` accounts.
  - Premium-gated (`subscriber == true`, otherwise `403 PREMIUM_REQUIRED`) CRUD endpoints:
    - `POST /api/v1/accounts/{accountId}/flows` (`amount` positive=money in / negative=money out, `flow_date`, optional `description <= 255` chars; requires `edit`/`admin`).
    - `GET /api/v1/accounts/{accountId}/flows` (optional `start_date`, `end_date`; ordered `flow_date ASC, created_at ASC`; requires `read`).
    - `GET /api/v1/accounts/{accountId}/flows/{flowId}` (requires `read`).
    - `PUT /api/v1/accounts/{accountId}/flows/{flowId}` (requires `edit`/`admin`).
    - `DELETE /api/v1/accounts/{accountId}/flows/{flowId}` (requires `edit`/`admin`).
- **Required Mobile UI Work**:
  - [ ] Gate cash-flow API calls and UI behind JWT `subscriber == true`.
  - [ ] Add a **Cash Flows** tab on Snapshot/Asset detail views with a **Money In / Money Out** toggle, amount, date, optional note, and chronological running net-contributed history.
  - [ ] Adapt the snapshot header: show **Latest Valuation** + **Total Snapshots** when no flows exist (or non-subscriber), and switch to **Latest Valuation**, **Net Contributed** (`+In / -Out`), and **Net Gain / Loss** (`(Latest Valuation + Total Out) - Total In` and `Net Gain / Total In %`) once flows exist.
  - [ ] Enhance the snapshot trend graph with a **Worth vs. Invested** dual-line overlay and a **Net Gain / Loss** chart mode evaluated at each snapshot date using cumulative flows on or before that snapshot date.
  - [ ] Update single-account snapshot export so premium users with recorded cash flows receive a ZIP containing both snapshots and cash-flow CSVs (non-subscribers or zero-flow accounts export snapshot CSV only).

### 5. Asset Portfolios, Perspectives, Today's Numbers & Data Export Parity
- [ ] **Asset Portfolios & Valuations**: `asset_stores`, `asset_store_records`, `asset_values` management and **Today's Numbers** daily update workflow gated to `subscriber == true`.
- [ ] **Perspectives**: Multi-account portfolio views, `show_earmarks` toggle, pinned balances (`GET/PATCH /api/v1/users/{username}/settings` for premium users), and multi-user access management (`read` / `edit` / `admin`).
- [ ] **Data Export Parity**: Per-account CSV and full-account ZIP archive export via iOS `ShareLink` / `UIActivityViewController` covering all account types, cash flows, loan records, and budgets.
