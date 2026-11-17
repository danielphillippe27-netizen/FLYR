import SwiftUI

struct CampaignOfflineAvailabilitySection: View {
    let campaignID: UUID
    @EnvironmentObject private var campaignDownloadService: CampaignDownloadService

    var body: some View {
        let campaignIdString = campaignID.uuidString
        let downloadState = campaignDownloadService.state(for: campaignIdString)
        let isOfflineAvailable = downloadState?.isAvailableOffline == true && campaignDownloadService.readiness(for: campaignIdString)?.isVerified == true
        let isDownloading = downloadState?.status == "downloading"
        let isFailed = downloadState?.status == "failed"
        let statusTitle = offlineStatusTitle(isReady: isOfflineAvailable, isDownloading: isDownloading, isFailed: isFailed)
        let statusIcon = offlineStatusIcon(isReady: isOfflineAvailable, isDownloading: isDownloading, isFailed: isFailed)
        let statusColor = offlineStatusColor(isReady: isOfflineAvailable, isDownloading: isDownloading, isFailed: isFailed)

        return VStack(alignment: .leading, spacing: 8) {
        HStack(spacing: 12) {
            Image(systemName: statusIcon)
                .font(.subheadline)
                .foregroundColor(statusColor)
                .frame(width: 24, height: 24)

            Text(statusTitle)
                .font(.subheading)
                .foregroundColor(.text)
                .lineLimit(1)
                .minimumScaleFactor(0.82)

            Spacer(minLength: 12)

            if let downloadState, isDownloading {
                Text("\(Int(downloadState.progress * 100))%")
                    .font(.label)
                    .foregroundColor(.muted)
                    .lineLimit(1)
            } else {
                Button(isOfflineAvailable ? "Update" : (isFailed ? "Retry" : "Download")) {
                    Task {
                        await campaignDownloadService.makeAvailableOffline(campaignId: campaignIdString)
                        await campaignDownloadService.refreshState(campaignId: campaignIdString)
                    }
                }
                .font(.label)
                .fontWeight(.medium)
                .foregroundColor(isFailed ? Color.error : Color.text)
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(Color.bgTertiary)
                .clipShape(Capsule())
                .buttonStyle(.plain)
            }
        }
            Text(localDataSummary(
                readiness: campaignDownloadService.readiness(for: campaignIdString),
                isReady: isOfflineAvailable, isDownloading: isDownloading, isFailed: isFailed
            ))
            .font(.caption)
            .foregroundColor(.muted)
            if let bytes = campaignDownloadService.mapTileBytes[campaignIdString], bytes > 0 {
                Text("Map tiles: \(ByteCountFormatter.string(fromByteCount: Int64(clamping: bytes), countStyle: .file))")
                    .font(.caption)
                    .foregroundColor(.muted)
            }
            if let updated = offlineUpdatedText(for: downloadState) {
                Text(updated).font(.caption).foregroundColor(.muted)
            }
        }
        .padding(16)
        .background(Color.bgSecondary)
        .cornerRadius(12)
    }

    private func localDataSummary(readiness: CampaignOfflineReadiness?, isReady: Bool, isDownloading: Bool, isFailed: Bool) -> String {
        if isDownloading {
            return "Downloading homes and map tiles..."
        }
        if isFailed {
            return "Some data could not be saved."
        }
        if let readiness {
            if readiness.isVerified {
                return "\(readiness.addressesCount) homes + map tiles saved on this device."
            }
            return readiness.summary
        }
        if isReady {
            return "Homes + map tiles saved on this device."
        }
        return "Save homes and map tiles on this device."
    }

    private func offlineStatusTitle(isReady: Bool, isDownloading: Bool, isFailed: Bool) -> String {
        if isDownloading {
            return "Preparing Offline"
        }
        if isFailed {
            return "Offline Download Failed"
        }
        return isReady ? "Ready Offline" : "Offline Not Ready"
    }

    private func offlineStatusIcon(isReady: Bool, isDownloading: Bool, isFailed: Bool) -> String {
        if isDownloading {
            return "arrow.down.circle.fill"
        }
        if isFailed {
            return "exclamationmark.triangle.fill"
        }
        return isReady ? "checkmark.circle.fill" : "arrow.down.circle.fill"
    }

    private func offlineStatusColor(isReady: Bool, isDownloading: Bool, isFailed: Bool) -> Color {
        if isDownloading {
            return .info
        }
        if isFailed {
            return .error
        }
        return isReady ? .success : .muted
    }

    private func offlineUpdatedText(for downloadState: CampaignDownloadState?) -> String? {
        let date = downloadState?.lastSyncedAt ?? downloadState?.completedAt
        guard let date else { return nil }

        if abs(date.timeIntervalSinceNow) < 60 {
            return "Updated just now"
        }

        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .short
        return "Updated \(formatter.localizedString(for: date, relativeTo: Date()))"
    }
}
