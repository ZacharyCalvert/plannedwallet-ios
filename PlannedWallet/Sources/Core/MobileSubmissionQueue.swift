import Darwin
import Foundation
import os
import WidgetKit

struct QueueFlushResult: Equatable {
    let sentCount: Int
    let remainingCount: Int
    let tokenRevoked: Bool
    let lastSentSummary: String?
    let droppedCount: Int
}

/// Serialized offline queue for Quick Add submissions shared across PlannedWallet and PlannedWalletWidget.
/// When a submission fails due to a network or out-of-US connectivity issue, it is persisted in App Group storage
/// and automatically replayed on subsequent app launches, foreground resumes, and widget refreshes.
actor MobileSubmissionQueue {
    static let shared = MobileSubmissionQueue()

    private static let logger = Logger(subsystem: "com.plannedwallet.iphone", category: "QuickAddQueue")

    typealias RecordSender = (
        _ mobileToken: String,
        _ mobileIdentifier: String,
        _ accountID: String,
        _ payload: MobileRecordCreateRequest,
        _ isWidget: Bool
    ) async throws -> MobileRecordCreateResponse

    func enqueue(_ submission: QueuedMobileSubmission, in userDefaults: UserDefaults? = nil) {
        WidgetDataStore.enqueuePendingSubmission(submission, in: userDefaults)
        WidgetDataStore.upsertCachedVendor(
            MobileVendorSummary(entity: submission.payload.entity, categoryID: submission.payload.categoryID),
            forAccountID: submission.accountID,
            in: userDefaults
        )
        let summary = Self.formatSummary(for: submission)
        Self.logger.notice(
            "Queued offline Quick Add submission \(submission.id, privacy: .public) for account \(submission.accountID, privacy: .public): record will be sent when network access on US networks is restored."
        )
        if userDefaults == nil {
            WidgetDataStore.recordRecentMerchant(submission.payload.entity)
            WidgetDataStore.saveLastStatus("Queued: \(summary)")
            WidgetCenter.shared.reloadAllTimelines()
        }
    }

    func flushPendingSubmissions(
        isWidget: Bool,
        tokenOverride: String? = nil,
        deviceIDOverride: String? = nil,
        in userDefaults: UserDefaults? = nil,
        sender: RecordSender? = nil
    ) async -> QueueFlushResult {
        let initial = WidgetDataStore.loadPendingSubmissions(in: userDefaults)
        guard !initial.isEmpty else {
            return QueueFlushResult(sentCount: 0, remainingCount: 0, tokenRevoked: false, lastSentSummary: nil, droppedCount: 0)
        }

        let token: String
        if let tokenOverride {
            token = tokenOverride
        } else if let active = KeychainStore.readActiveMobileWidgetToken() {
            token = active.token
        } else {
            Self.logger.info("Skipping queued Quick Add flush (\(initial.count, privacy: .public) pending): mobile token unavailable while device is locked or unenrolled.")
            return QueueFlushResult(sentCount: 0, remainingCount: initial.count, tokenRevoked: false, lastSentSummary: nil, droppedCount: 0)
        }

        let lockFD = userDefaults == nil ? Self.tryAcquireCrossProcessLock() : -1
        if userDefaults == nil && lockFD == Self.lockBusySentinel {
            Self.logger.info("Skipping queued Quick Add flush: another process is already flushing pending submissions.")
            return QueueFlushResult(sentCount: 0, remainingCount: initial.count, tokenRevoked: false, lastSentSummary: nil, droppedCount: 0)
        }
        defer { Self.releaseCrossProcessLock(lockFD) }

        let deviceID = deviceIDOverride ?? KeychainStore.getOrCreateMobileDeviceIdentifier()
        let sendRecord = sender ?? { tok, dev, accID, payload, widget in
            try await APIClient.shared.createMobileRecord(
                mobileToken: tok,
                mobileIdentifier: dev,
                accountID: accID,
                payload: payload,
                isWidget: widget
            )
        }

        let currentQueue = WidgetDataStore.loadPendingSubmissions(in: userDefaults)
        var sentCount = 0
        var droppedCount = 0
        var tokenRevoked = false
        var lastSentSummary: String?

        queueLoop: for item in currentQueue {
            do {
                _ = try await sendRecord(token, deviceID, item.accountID, item.payload, isWidget)
                WidgetDataStore.removePendingSubmission(id: item.id, in: userDefaults)
                WidgetDataStore.upsertCachedVendor(
                    MobileVendorSummary(entity: item.payload.entity, categoryID: item.payload.categoryID),
                    forAccountID: item.accountID,
                    in: userDefaults
                )
                let summary = Self.formatSummary(for: item)
                lastSentSummary = summary
                sentCount += 1
                Self.logger.notice("Sent queued Quick Add submission \(item.id, privacy: .public) and removed from queue.")
            } catch {
                if APIClient.isQueueableNetworkError(error) {
                    Self.logger.info("Network/US-access still unavailable while flushing queued Quick Add submission \(item.id, privacy: .public); keeping remaining items queued.")
                    break queueLoop
                }
                if let apiErr = error as? APIError {
                    switch apiErr {
                    case .tokenRevoked:
                        tokenRevoked = true
                        Self.logger.warning("Stopped queued Quick Add flush: mobile token revoked.")
                        break queueLoop
                    case .policyApprovalRequired, .readOnlyMaintenance, .rateLimitExceeded:
                        Self.logger.info("Temporarily paused queued Quick Add flush due to recoverable server state: \(apiErr.localizedDescription, privacy: .public)")
                        break queueLoop
                    default:
                        WidgetDataStore.removePendingSubmission(id: item.id, in: userDefaults)
                        droppedCount += 1
                        Self.logger.error("Removed unrecoverable queued Quick Add submission \(item.id, privacy: .public): \(apiErr.localizedDescription, privacy: .public)")
                        continue queueLoop
                    }
                }
                Self.logger.info("Paused queued Quick Add flush on unexpected error: \(error.localizedDescription, privacy: .public)")
                break queueLoop
            }
        }

        let remaining = WidgetDataStore.loadPendingSubmissions(in: userDefaults).count
        if userDefaults == nil && sentCount > 0 {
            if let lastSentSummary {
                WidgetDataStore.saveLastStatus(remaining > 0 ? "Synced (\(remaining) queued)" : lastSentSummary)
            }
            WidgetCenter.shared.reloadAllTimelines()
        }

        return QueueFlushResult(
            sentCount: sentCount,
            remainingCount: remaining,
            tokenRevoked: tokenRevoked,
            lastSentSummary: lastSentSummary,
            droppedCount: droppedCount
        )
    }

    static func formatSummary(for submission: QueuedMobileSubmission) -> String {
        "\(Formatters.currency(submission.payload.value)) at \(submission.payload.entity) (\(submission.accountName))"
    }

    // MARK: - Best-Effort Cross-Process Lock (App <-> Widget Extension)

    private static let lockBusySentinel: Int32 = -2

    private static func tryAcquireCrossProcessLock() -> Int32 {
        guard let containerURL = FileManager.default.containerURL(
            forSecurityApplicationGroupIdentifier: AppConfig.appGroupID
        ) else {
            return -1
        }
        let lockPath = containerURL.appendingPathComponent("pw_queue_flush.lock").path
        let fd = open(lockPath, O_CREAT | O_RDWR, 0o600)
        guard fd >= 0 else { return -1 }
        if flock(fd, LOCK_EX | LOCK_NB) != 0 {
            close(fd)
            return lockBusySentinel
        }
        return fd
    }

    private static func releaseCrossProcessLock(_ fd: Int32) {
        guard fd >= 0 else { return }
        flock(fd, LOCK_UN)
        close(fd)
    }
}
