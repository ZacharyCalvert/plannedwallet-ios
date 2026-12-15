import SwiftUI
import UIKit

enum AuthMode: String, CaseIterable {
    case signIn = "Sign In"
    case register = "Register"
    case recover = "Recover"
}

enum SignInStep {
    case credentials
    case mfa
}

struct AuthView: View {
    @EnvironmentObject private var store: SessionStore
    @State private var mode: AuthMode = .signIn

    // Sign In (2-step so iOS AutoFill triggers ASOneTimeCodeCredential on Step 2)
    @State private var signInStep: SignInStep = .credentials
    @State private var username = ""
    @State private var password = ""
    @State private var totpCode = ""

    // Register & Recover (Zero Email)
    @State private var recoveryPhrase = ""
    @State private var newPassword = ""
    @State private var captcha: CaptchaResponse?
    @State private var captchaSolution = ""

    @FocusState private var mfaFocused: Bool
    @State private var loading = false
    @State private var errorMessage = ""
    @State private var enrollmentProfile: UserProfile?
    @State private var recoveryResult: AccountRecoveryResponse?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    brandHeader

                    Picker("Mode", selection: $mode) {
                        ForEach(AuthMode.allCases, id: \.self) { m in
                            Text(m.rawValue).tag(m)
                        }
                    }
                    .pickerStyle(.segmented)
                    .onChange(of: mode) { _, next in
                        errorMessage = ""
                        signInStep = .credentials
                        if next != .signIn && captcha == nil {
                            Task { await loadCaptcha() }
                        }
                    }

                    if !store.widgetNotice.isEmpty && errorMessage.isEmpty {
                        Text(store.widgetNotice)
                            .font(.footnote)
                            .foregroundStyle(.orange)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(10)
                            .background(Color.orange.opacity(0.1))
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                    }

                    if !errorMessage.isEmpty {
                        Text(errorMessage)
                            .font(.footnote)
                            .foregroundStyle(.red)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(10)
                            .background(Color.red.opacity(0.1))
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                    }

                    if let enrolled = enrollmentProfile {
                        enrollmentCard(
                            title: "Account Created",
                            username: enrolled.username,
                            totpSecret: enrolled.totpSecret ?? "",
                            recoveryPhrase: enrolled.recoveryPhrase ?? ""
                        )
                    } else if let recovered = recoveryResult {
                        enrollmentCard(
                            title: "Account Recovered",
                            username: recovered.username,
                            totpSecret: recovered.totpSecret,
                            recoveryPhrase: recovered.recoveryPhrase
                        )
                    } else {
                        activeModeForm
                    }
                }
                .padding()
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    EnvironmentBadgeView()
                }
            }
        }
    }

    private var brandHeader: some View {
        VStack(spacing: 8) {
            Image("BrandLogo")
                .resizable()
                .scaledToFit()
                .frame(width: 64, height: 64)
                .clipShape(RoundedRectangle(cornerRadius: 14))
            Text("Planned Wallet")
                .font(.title2.bold())
            Text("Every Account. Zero Bank Logins.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Text("Connected to \(AppConfig.targetHost)")
                .font(.caption2)
                .foregroundStyle(.tertiary)
        }
        .padding(.top, 8)
    }

    @ViewBuilder
    private var activeModeForm: some View {
        switch mode {
        case .signIn:
            signInForm
        case .register:
            registerForm
        case .recover:
            recoverForm
        }
    }

    @ViewBuilder
    private var signInForm: some View {
        switch signInStep {
        case .credentials:
            signInCredentialsStep
        case .mfa:
            signInMFAStep
        }
    }

    private var signInCredentialsStep: some View {
        VStack(spacing: 12) {
            TextField("Username", text: $username)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .textContentType(.username)
                .submitLabel(.next)
                .textFieldStyle(.roundedBorder)

            SecureField("Password", text: $password)
                .textContentType(.password)
                .submitLabel(.continue)
                .onSubmit {
                    advanceToMFAStep()
                }
                .textFieldStyle(.roundedBorder)

            Button {
                advanceToMFAStep()
            } label: {
                Text("Continue to MFA")
                    .fontWeight(.semibold)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
            }
            .buttonStyle(.borderedProminent)
            .disabled(username.trimmingCharacters(in: .whitespaces).isEmpty || password.isEmpty)

            Text("Sign in once to link this iPhone's 6-month device-bound widget token.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
    }

    /// Standalone MFA screen (no username/password fields mounted) so iOS AutoFill
    /// triggers One-Time Code suggestions (ASOneTimeCodeCredential) in 1Password and Apple Passwords.
    private var signInMFAStep: some View {
        VStack(spacing: 12) {
            HStack {
                Text("Signing in as **\(username.trimmingCharacters(in: .whitespacesAndNewlines))**")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Back") {
                    errorMessage = ""
                    totpCode = ""
                    signInStep = .credentials
                }
                .font(.subheadline)
            }

            HStack(spacing: 8) {
                TextField("6-Digit Authenticator Code (MFA)", text: $totpCode)
                    .keyboardType(.numberPad)
                    .textContentType(.oneTimeCode)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .focused($mfaFocused)
                    .textFieldStyle(.roundedBorder)
                    .onChange(of: totpCode) { _, next in
                        let digits = next.filter(\.isNumber)
                        if digits != next || digits.count > 6 {
                            totpCode = String(digits.prefix(6))
                        }
                    }

                PasteButton(payloadType: String.self) { items in
                    if let raw = items.first {
                        let digits = raw.filter(\.isNumber)
                        if !digits.isEmpty {
                            totpCode = String(digits.prefix(6))
                        }
                    }
                }
                .labelStyle(.iconOnly)
                .buttonBorderShape(.roundedRectangle)
            }

            Button {
                Task { await submitSignIn() }
            } label: {
                Text(loading ? "Signing In..." : "Sign In & Link iPhone Widget")
                    .fontWeight(.semibold)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
            }
            .buttonStyle(.borderedProminent)
            .disabled(loading || totpCode.count < 6)
        }
        .onAppear {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                mfaFocused = true
            }
        }
    }

    private func advanceToMFAStep() {
        guard !username.trimmingCharacters(in: .whitespaces).isEmpty, !password.isEmpty else { return }
        errorMessage = ""
        signInStep = .mfa
    }

    private var registerForm: some View {
        VStack(spacing: 12) {
            TextField("Choose a Username", text: $username)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .textFieldStyle(.roundedBorder)

            Text("No email address required — save your username and 12-word recovery phrase carefully.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)

            VStack(alignment: .leading, spacing: 4) {
                Text("Password")
                    .font(.subheadline.weight(.medium))
                Text("At least 10 characters with uppercase, lowercase, a number, and a special character.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                SecureField("Enter password", text: $password)
                    .textContentType(.newPassword)
                    .textFieldStyle(.roundedBorder)
                    .onChange(of: password) { _, next in
                        if next.count > 72 {
                            password = String(next.prefix(72))
                        }
                    }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            captchaSection

            Button {
                Task { await submitRegister() }
            } label: {
                Text(loading ? "Creating Account..." : "Create Account")
                    .fontWeight(.semibold)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
            }
            .buttonStyle(.borderedProminent)
            .disabled(
                loading
                || username.trimmingCharacters(in: .whitespaces).count < 3
                || password.count < 10
                || (captcha != nil && captchaSolution.trimmingCharacters(in: .whitespaces).isEmpty)
            )
        }
    }

    private var recoverForm: some View {
        VStack(spacing: 12) {
            TextField("Username", text: $username)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .textFieldStyle(.roundedBorder)

            TextField("12-Word Recovery Phrase", text: $recoveryPhrase, axis: .vertical)
                .lineLimit(2...4)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .textFieldStyle(.roundedBorder)

            VStack(alignment: .leading, spacing: 4) {
                Text("New Password")
                    .font(.subheadline.weight(.medium))
                Text("At least 10 characters with uppercase, lowercase, a number, and a special character.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                SecureField("Enter new password", text: $newPassword)
                    .textContentType(.newPassword)
                    .textFieldStyle(.roundedBorder)
                    .onChange(of: newPassword) { _, next in
                        if next.count > 72 {
                            newPassword = String(next.prefix(72))
                        }
                    }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            captchaSection

            Button {
                Task { await submitRecover() }
            } label: {
                Text(loading ? "Recovering..." : "Reset Password & Rotate MFA")
                    .fontWeight(.semibold)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
            }
            .buttonStyle(.borderedProminent)
            .disabled(
                loading
                || username.trimmingCharacters(in: .whitespaces).isEmpty
                || recoveryPhrase.trimmingCharacters(in: .whitespaces).isEmpty
                || newPassword.count < 10
                || (captcha != nil && captchaSolution.trimmingCharacters(in: .whitespaces).isEmpty)
            )
        }
    }

    private var captchaSection: some View {
        VStack(spacing: 8) {
            HStack {
                if let img = decodeBase64DataURI(captcha?.image) {
                    Image(uiImage: img)
                        .resizable()
                        .scaledToFit()
                        .frame(height: 56)
                        .clipShape(RoundedRectangle(cornerRadius: 6))
                } else {
                    Text("Loading CAPTCHA...")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("Refresh") {
                    Task { await loadCaptcha() }
                }
                .buttonStyle(.bordered)
            }
            TextField("6-character CAPTCHA code", text: $captchaSolution)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .textFieldStyle(.roundedBorder)
        }
    }

    private func enrollmentCard(title: String, username: String, totpSecret: String, recoveryPhrase: String) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title).font(.headline)
            Text("Save both your 12-word recovery phrase and MFA authenticator secret before signing in. Planned Wallet does not collect email addresses and cannot email recovery links.")
                .font(.caption)
                .foregroundStyle(.secondary)

            VStack(alignment: .leading, spacing: 4) {
                Text("12-Word Recovery Phrase").font(.caption.bold())
                Text(recoveryPhrase)
                    .font(.system(.footnote, design: .monospaced))
                    .textSelection(.enabled)
                    .padding(8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color(.secondarySystemBackground))
                    .clipShape(RoundedRectangle(cornerRadius: 8))
            }

            VStack(alignment: .leading, spacing: 4) {
                Text("Authenticator Secret (Base32)").font(.caption.bold())
                Text(totpSecret)
                    .font(.system(.footnote, design: .monospaced))
                    .textSelection(.enabled)
                    .padding(8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color(.secondarySystemBackground))
                    .clipShape(RoundedRectangle(cornerRadius: 8))
            }

            Button {
                self.username = username
                self.enrollmentProfile = nil
                self.recoveryResult = nil
                self.mode = .signIn
            } label: {
                Text("I Saved These — Proceed to Sign In")
                    .fontWeight(.semibold)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
            }
            .buttonStyle(.borderedProminent)
        }
        .padding()
        .background(Color(.tertiarySystemBackground))
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }

    private func loadCaptcha() async {
        do {
            captcha = try await APIClient.shared.fetchCaptcha()
            captchaSolution = ""
        } catch {
            // Optional in dev mode when REQUIRE_CAPTCHA=false
        }
    }

    private func submitSignIn() async {
        loading = true
        errorMessage = ""
        defer { loading = false }
        let user = username.trimmingCharacters(in: .whitespacesAndNewlines)
        let code = totpCode.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            let res = try await APIClient.shared.exchangeToken(username: user, password: password, totpCode: code)
            password = ""
            totpCode = ""
            signInStep = .credentials
            await store.completeSignIn(username: user, token: res.accessToken)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func submitRegister() async {
        loading = true
        errorMessage = ""
        defer { loading = false }
        let user = username.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            let created = try await APIClient.shared.registerUser(
                UserRegistrationRequest(
                    username: user,
                    password: password,
                    captchaID: captcha?.id,
                    captchaSolution: captchaSolution.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                        ? nil
                        : captchaSolution.trimmingCharacters(in: .whitespacesAndNewlines)
                )
            )
            enrollmentProfile = created
            password = ""
            captchaSolution = ""
        } catch {
            errorMessage = error.localizedDescription
            await loadCaptcha()
        }
    }

    private func submitRecover() async {
        loading = true
        errorMessage = ""
        defer { loading = false }
        let user = username.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            let res = try await APIClient.shared.recoverAccount(
                username: user,
                payload: AccountRecoveryRequest(
                    recoveryPhrase: recoveryPhrase.trimmingCharacters(in: .whitespacesAndNewlines),
                    newPassword: newPassword,
                    captchaID: captcha?.id,
                    captchaSolution: captchaSolution.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                        ? nil
                        : captchaSolution.trimmingCharacters(in: .whitespacesAndNewlines)
                )
            )
            recoveryResult = res
            recoveryPhrase = ""
            newPassword = ""
            captchaSolution = ""
        } catch {
            errorMessage = error.localizedDescription
            await loadCaptcha()
        }
    }

    private func decodeBase64DataURI(_ uri: String?) -> UIImage? {
        guard let uri, let commaIdx = uri.firstIndex(of: ",") else { return nil }
        let b64 = String(uri[uri.index(after: commaIdx)...])
        guard let data = Data(base64Encoded: b64) else { return nil }
        return UIImage(data: data)
    }
}
