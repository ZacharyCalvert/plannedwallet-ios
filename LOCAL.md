# Building & Installing Planned Wallet on Your iPhone (Local macOS Guide)

This guide walks through building and installing the native **Planned Wallet** iPhone app and **Quick Expense Entry** widget directly onto your physical iPhone targeting production (`https://www.plannedwallet.com`) using **Events and APIs LLC**'s Apple Developer Program membership.

---

## 1. Mac Prerequisites

1. **Install Full Xcode (16.0 or newer)** from the Mac App Store (or Apple Developer Downloads).
2. Open Xcode once to accept the license agreement and finish installing the iOS platform runtime.
3. Point `xcode-select` to full Xcode (not Command Line Tools):
   ```bash
   sudo xcode-select -s /Applications/Xcode.app/Contents/Developer
   xcodebuild -version
   ```
4. Install **XcodeGen** via Homebrew:
   ```bash
   brew install xcodegen
   ```
5. **Sign into Xcode with your Apple Developer account**:
   - Open **Xcode → Settings → Accounts**.
   - Click **`+`** → **Apple Account** and sign in with the Apple ID enrolled in **Events and APIs LLC**.
   - Confirm **Events and APIs LLC** appears under your Teams list.

---

## 2. One-Time Apple Developer Portal Setup

Sign in at `https://developer.apple.com/account` under **Events and APIs LLC** → **Certificates, Identifiers & Profiles**:

1. **Copy your 10-character Team ID** from **Membership details** (e.g., `AB12CD34EF`).
2. **Register the Shared App Group**:
   - Go to **Identifiers → `+` → App Groups → Continue**.
   - **Description**: `Planned Wallet iPhone Shared Group`
   - **Identifier**: `group.com.plannedwallet.iphone`
   - Click **Continue → Register**.
3. **Register the Main App ID**:
   - Go to **Identifiers → `+` → App IDs → App → Continue**.
   - **Description**: `Planned Wallet iPhone`
   - **Bundle ID (Explicit)**: `com.plannedwallet.iphone`
   - Under **Capabilities**, check **App Groups** and **Associated Domains** (enables 1Password / Apple Passwords autofill for `www.plannedwallet.com`), then click **Continue → Register**. *(Apple does not show the **Configure** button during initial App ID creation.)*
   - Back in the **Identifiers** list, click the newly created `com.plannedwallet.iphone` App ID to edit it, click **Configure** next to **App Groups**, check `group.com.plannedwallet.iphone`, click **Continue**, and click **Save**.
4. **Register the Widget Extension App ID**:
   - Go to **Identifiers → `+` → App IDs → App → Continue**.
   - **Description**: `Planned Wallet Quick Expense Widget`
   - **Bundle ID (Explicit)**: `com.plannedwallet.iphone.widget`
   - Under **Capabilities**, check **App Groups**, then click **Continue → Register**.
   - Re-open `com.plannedwallet.iphone.widget` from the **Identifiers** list, click **Configure** next to **App Groups**, check `group.com.plannedwallet.iphone`, click **Continue**, and click **Save**.

> **Note on Keychain Sharing**: Both targets declare `keychain-access-groups` (`$(AppIdentifierPrefix)com.plannedwallet.iphone.shared`) in their `.entitlements` files. No extra Developer Portal identifier is needed—Xcode Automatic Signing embeds the shared keychain group into both provisioning profiles automatically.

---

## 3. Configure Local Signing (`Local.xcconfig`)

From inside the `ios-mobile/` directory:

```bash
cp Local.xcconfig.example Local.xcconfig
```

Open `Local.xcconfig` and paste your 10-character **Events and APIs LLC** Team ID:

```xcconfig
DEVELOPMENT_TEAM = AB12CD34EF
```

`Local.xcconfig` is listed in `.gitignore`, so your personal Team ID is never committed to Git.

---

## 4. Prepare Your iPhone

1. Connect your iPhone to your Mac with a USB-C / Lightning cable and tap **Trust** on the iPhone if prompted.
2. Enable **Developer Mode** on your iPhone:
   - Open **Settings → Privacy & Security → Developer Mode** and toggle it **On**.
   - Allow the iPhone to restart and confirm enabling Developer Mode after unlock.

---

## 5. Generate the Xcode Project & Install (Production)

From inside `ios-mobile/`:

```bash
make open
```

This runs `xcodegen generate` to create `PlannedWallet.xcodeproj` and opens it in Xcode.

In Xcode:

1. **Choose the Production Scheme**:
   - In the top toolbar scheme selector, pick **`PlannedWallet-Prod`** (baked target host: `https://www.plannedwallet.com`).
   - *(Switch to **`PlannedWallet-Stage`** anytime you want to test against `https://stage.plannedwallet.com`.)*
2. **Choose Your iPhone**:
   - Click the run destination picker next to the scheme and select your connected physical iPhone.
3. **Verify Signing & Capabilities**:
   - Select the **PlannedWallet** project in the left navigator.
   - Check the **Signing & Capabilities** tab for both **`PlannedWallet`** and **`PlannedWalletWidget`**:
     - **Automatically manage signing**: Checked
     - **Team**: `Events and APIs LLC`
     - **App Groups**: `group.com.plannedwallet.iphone`
     - **Keychain Sharing**: `com.plannedwallet.iphone.shared`
4. **Build & Install**:
   - Press **⌘R** (**Product → Run**).
   - Xcode compiles both the main app and the WidgetKit extension, signs them with your **Events and APIs LLC** development certificate, and installs them onto your iPhone.
   - Once installed, you can unplug your iPhone—apps signed with a paid Apple Developer membership stay active on your device for **1 year** (versus 7 days for free Apple IDs).

---

## 6. Link Your Account & Add the Credit Card Widget

### A. Enroll the 6-Month Hardware-Locked Widget Token

1. Open **Planned Wallet** on your iPhone.
2. Sign in with your **Username**, **Password**, and **6-Digit Authenticator Code (TOTP)** (no email required).
3. If prompted, review and accept the active Terms of Use and Privacy & Security Policy (verified dynamically via SHA-256).
4. Planned Wallet automatically calls `POST /api/v1/mobile/token` to mint a **6-month, write-only, device-bound mobile token** stored in the shared iOS Keychain under `kSecAttrAccessibleWhenUnlockedThisDeviceOnly`, and caches your Credit Card, Checking, and Savings names and categories (never balances or history).

### B. Add the Home Screen Widget

1. Touch and hold an empty area on your iPhone Home Screen until icons jiggle.
2. Tap **Edit → Add Widget** (top-left) and search for **Planned Wallet**.
3. Choose a widget size:
   - **Small**: One-tap shortcut for your primary credit card + last logged expense summary.
   - **Medium**: Up to 3 cards/accounts side-by-side (credit cards sorted first) — tap any card to jump straight into Quick Expense with that card pre-selected.
4. *(Optional)* Long-press the widget → **Edit Widget** to pin a specific credit card as the default.

### C. Add the Lock Screen Widget

1. Touch and hold your iPhone Lock Screen → **Customize → Lock Screen**.
2. Tap the widget strip below the clock and add **Planned Wallet** (**Circular** or **Rectangular**).
3. Because the widget uses `.privacySensitive()` and the token is protected by `kSecAttrAccessibleWhenUnlockedThisDeviceOnly`, sensitive labels stay hidden while locked and tapping the widget requires **Face ID, Touch ID, or Passcode** before opening the purchase entry screen.

### D. Floating Home Screen Prompt (Shortcuts Widget, Siri & Action Button — Never Opens the App)

1. Open Apple's **Shortcuts** app → scroll to **App Shortcuts → Planned Wallet** (or tap **`+`** → search **Log Expense** under **Planned Wallet**).
2. *(Optional)* Create a custom shortcut using **Log Expense** with **Account** pre-filled for your favorite credit card (leaving **Amount**, **Merchant**, and **Category** set to **Ask Each Time**).
3. Put it right on your Home Screen without ever launching Planned Wallet:
   - Long-press your Home Screen → **Edit → Add Widget → Shortcuts** → choose a 1-button or multi-button Shortcuts widget and assign **Log Expense**.
   - On supported iPhones, you can also assign it to **Settings → Action Button → Shortcut** or add it to **Control Center**.
4. Tapping it displays a compact floating system prompt over your Home Screen for **Amount → Merchant → Account → Category** (dated today, uncleared, negative expense) and enforces Face ID / Touch ID / Passcode unlock (`IntentAuthenticationPolicy.requiresAuthentication`).

---

## 7. Running Unit Tests Locally

From inside `ios-mobile/`:

```bash
make test
```

To target a specific simulator installed on your Mac:

```bash
make test SIMULATOR="platform=iOS Simulator,name=iPhone 16 Pro"
```

---

## 8. Troubleshooting

| Symptom | Cause & Fix |
| :--- | :--- |
| `xcodebuild requires Xcode, but active developer directory '/Library/Developer/CommandLineTools'` | Full Xcode is not installed or not selected. Run `sudo xcode-select -s /Applications/Xcode.app/Contents/Developer`. |
| `Signing for "PlannedWalletWidget" requires a development team` | Verify `Local.xcconfig` contains `DEVELOPMENT_TEAM = <YOUR_10_CHAR_TEAM_ID>` and re-run `make generate`. |
| `App Group 'group.com.plannedwallet.iphone' is not registered` | Complete Step 2 in Apple Developer Portal for both `com.plannedwallet.iphone` and `com.plannedwallet.iphone.widget`, then refresh signing profiles in Xcode. |
| Widget says **"Sign in to link"** even after signing in | Verify both targets have matching **Keychain Sharing** (`com.plannedwallet.iphone.shared`) and **App Groups** (`group.com.plannedwallet.iphone`) capabilities, then tap **Refresh Cards & Categories** in the app's **Account** tab. |
| `TIER_LIMIT_EXCEEDED` when linking a new phone | Basic accounts allow up to 5 active mobile tokens (`10` for Premium). Revoke unused mobile tokens in the Planned Wallet Web UI Settings and tap **Re-Enroll 6-Month Widget Token**. |
| `TOKEN_REVOKED` after password change or recovery | Password changes and account recovery intentionally invalidate prior sessions. Sign back in on the **Account** tab to mint a fresh 6-month widget token. |
