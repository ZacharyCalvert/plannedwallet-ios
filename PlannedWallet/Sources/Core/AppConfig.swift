import Foundation
import Security

enum AppConfig {
    static let defaultHost = "www.plannedwallet.com"
    static let defaultAppGroup = "group.com.plannedwallet.iphone"

    private static let pathSegmentAllowed: CharacterSet = {
        var allowed = CharacterSet.urlPathAllowed
        allowed.remove(charactersIn: "/?")
        return allowed
    }()

    static var targetHost: String {
        if let raw = Bundle.main.object(forInfoDictionaryKey: "PWTargetHost") as? String {
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty, !trimmed.contains("$(") {
                return trimmed
            }
        }
        return defaultHost
    }

    static var appGroupID: String {
        if let raw = Bundle.main.object(forInfoDictionaryKey: "PWAppGroupID") as? String {
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty, !trimmed.contains("$(") {
                return trimmed
            }
        }
        return defaultAppGroup
    }

    /// Returns the team-prefixed Keychain Access Group (e.g. "AB12CD34EF.com.plannedwallet.iphone.shared")
    /// or nil when running unsigned on a simulator where DEVELOPMENT_TEAM is empty.
    static var keychainAccessGroup: String? {
        let teamID = Bundle.main.object(forInfoDictionaryKey: "PWTeamID") as? String
        let group = Bundle.main.object(forInfoDictionaryKey: "PWKeychainAccessGroup") as? String
        return composeKeychainAccessGroup(teamID: teamID, group: group)
    }

    static func composeKeychainAccessGroup(teamID: String?, group: String?) -> String? {
        guard let rawTeam = teamID?.trimmingCharacters(in: .whitespacesAndNewlines),
              let rawGroup = group?.trimmingCharacters(in: .whitespacesAndNewlines),
              !rawTeam.isEmpty, !rawGroup.isEmpty,
              !rawTeam.contains("$("), !rawGroup.contains("$(") else {
            return nil
        }
        if rawGroup.hasPrefix("\(rawTeam).") {
            return rawGroup
        }
        return "\(rawTeam).\(rawGroup)"
    }

    static func baseURL(forHost host: String = targetHost) -> URL {
        let scheme = (host.hasPrefix("localhost") || host.hasPrefix("127.0.0.1")) ? "http" : "https"
        return URL(string: "\(scheme)://\(host)") ?? URL(string: "https://\(defaultHost)")!
    }

    static var isStaging: Bool {
        targetHost.caseInsensitiveCompare("stage.plannedwallet.com") == .orderedSame
    }

    static var environmentLabel: String {
        if targetHost.hasPrefix("localhost") || targetHost.hasPrefix("127.0.0.1") {
            return "Local"
        }
        return isStaging ? "Stage" : "Production"
    }

    static func clientID(isWidget: Bool = false) -> String {
        isWidget ? "plannedwallet-ios-widget" : "plannedwallet-ios"
    }

    static func encodePathSegment(_ raw: String) -> String {
        raw.addingPercentEncoding(withAllowedCharacters: pathSegmentAllowed) ?? raw
    }

    static func makeW3CTraceparent() -> String {
        let traceID = nonZeroRandomHex(byteCount: 16)
        let spanID = nonZeroRandomHex(byteCount: 8)
        return "00-\(traceID)-\(spanID)-01"
    }

    static func quickAddDeepLink(accountID: String?) -> URL {
        if let accountID, !accountID.isEmpty,
           let encoded = accountID.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
           let url = URL(string: "plannedwallet://quick-add?accountId=\(encoded)") {
            return url
        }
        return URL(string: "plannedwallet://quick-add")!
    }

    static func parseQuickAddAccountID(from url: URL) -> (isQuickAdd: Bool, accountID: String?) {
        guard url.scheme?.lowercased() == "plannedwallet",
              url.host?.lowercased() == "quick-add" else {
            return (false, nil)
        }
        let comps = URLComponents(url: url, resolvingAgainstBaseURL: false)
        let accID = comps?.queryItems?.first(where: { $0.name == "accountId" })?.value
        let trimmed = accID?.trimmingCharacters(in: .whitespacesAndNewlines)
        return (true, (trimmed?.isEmpty == false) ? trimmed : nil)
    }

    private static func nonZeroRandomHex(byteCount: Int) -> String {
        var bytes = [UInt8](repeating: 0, count: byteCount)
        let status = SecRandomCopyBytes(kSecRandomDefault, byteCount, &bytes)
        if status == errSecSuccess, bytes.contains(where: { $0 != 0 }) {
            return bytes.map { String(format: "%02x", $0) }.joined()
        }
        // Fallback using UUID hex characters if SecRandomCopyBytes fails or returns all zeros
        let fallback = (UUID().uuidString + UUID().uuidString)
            .replacingOccurrences(of: "-", with: "")
            .lowercased()
        return String(fallback.prefix(byteCount * 2))
    }
}
