import SwiftUI

struct AccountDetailView: View {
    let account: AccountDTO

    var body: some View {
        Group {
            switch account.kind {
            case .checking, .savings, .creditCard:
                CheckingAccountDetailView(account: account)
            case .snapshot:
                SnapshotAccountDetailView(account: account)
            case .asset:
                AssetAccountDetailView(account: account)
            case .loan:
                LoanAccountDetailView(account: account)
            case .unknown:
                ContentUnavailableView(
                    account.name,
                    systemImage: "folder",
                    description: Text("Account type \"\(account.type)\" is not supported on iOS yet.")
                )
            }
        }
        .navigationTitle(account.name)
        .navigationBarTitleDisplayMode(.inline)
    }
}
