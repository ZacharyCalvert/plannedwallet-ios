import SwiftUI

struct PolicyAgreementSheet: View {
    @EnvironmentObject private var store: SessionStore
    @State private var termsAccepted = false
    @State private var privacyAccepted = false
    @State private var adultConfirmed = false
    @State private var submitting = false
    @State private var errorMessage = ""

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text("Legal & Privacy Acceptance")
                        .font(.title3.bold())
                    Text("Review and accept the active Terms of Use and Privacy & Security Policy before accessing Planned Wallet.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)

                    if !errorMessage.isEmpty {
                        Text(errorMessage)
                            .font(.footnote)
                            .foregroundStyle(.red)
                            .padding(10)
                            .background(Color.red.opacity(0.1))
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                    }

                    Link("Read Terms of Use (PDF)", destination: AppConfig.baseURL().appendingPathComponent("terms-of-use.pdf"))
                    Link("Read Privacy & Security Policy (PDF)", destination: AppConfig.baseURL().appendingPathComponent("privacy-and-security-policy.pdf"))

                    Toggle("I accept the Terms of Use", isOn: $termsAccepted)
                    Toggle("I accept the Privacy & Security Policy", isOn: $privacyAccepted)
                    Toggle("I confirm I am an adult US consumer (18+)", isOn: $adultConfirmed)

                    Button {
                        Task { await acceptPolicies() }
                    } label: {
                        Text(submitting ? "Submitting..." : "Accept & Continue")
                            .fontWeight(.semibold)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(submitting || !termsAccepted || !privacyAccepted || !adultConfirmed)

                    Button("Sign Out", role: .destructive) {
                        store.signOutStandardSession()
                    }
                    .frame(maxWidth: .infinity)
                }
                .padding()
            }
            .navigationTitle("Policy Approval")
            .navigationBarTitleDisplayMode(.inline)
        }
    }

    private func acceptPolicies() async {
        submitting = true
        errorMessage = ""
        defer { submitting = false }
        do {
            async let tSha = APIClient.shared.fetchPDFSHA256(path: "/terms-of-use.pdf")
            async let pSha = APIClient.shared.fetchPDFSHA256(path: "/privacy-and-security-policy.pdf")
            let (termsSHA, privacySHA) = try await (tSha, pSha)

            _ = try await APIClient.shared.submitPolicyAgreement(
                username: store.username,
                token: store.standardToken,
                payload: PolicyAgreementRequest(
                    termsApproved: true,
                    privacyApproved: true,
                    usAdultConsumerConfirmed: true,
                    termsSHA256: termsSHA,
                    privacySHA256: privacySHA
                )
            )
            let refreshed = try await APIClient.shared.refreshToken(username: store.username, token: store.standardToken)
            await store.handlePolicyApproved(newToken: refreshed.accessToken)
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
