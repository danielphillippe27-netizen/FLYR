import SwiftUI

struct FarmOfflineCard: View {
    let campaignId: UUID
    @EnvironmentObject private var campaignDownloadService: CampaignDownloadService

    var body: some View {
        let id = campaignId.uuidString
        let state = campaignDownloadService.state(for: id)
        let ready = state?.isAvailableOffline == true && campaignDownloadService.readiness(for: id)?.isVerified == true
        let downloading = state?.status == "downloading"
        let failed = state?.status == "failed"
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Image(systemName: ready ? "checkmark.circle.fill" : (failed ? "exclamationmark.circle" : "arrow.down.circle"))
                    .foregroundStyle(ready ? Color.success : Color.primary)
                Text(ready ? "Ready offline" : (downloading ? "Downloading" : (failed ? "Download failed" : "Not downloaded")))
                    .font(.subheading)
                Spacer()
                Button(ready ? "Update" : (failed ? "Retry" : "Download")) {
                    Task {
                        await campaignDownloadService.makeAvailableOffline(campaignId: id)
                        await campaignDownloadService.refreshState(campaignId: id)
                    }
                }
                .font(.label).padding(.horizontal, 14).padding(.vertical, 8)
                .background(Color.bgTertiary).clipShape(Capsule()).buttonStyle(.plain)
                .disabled(downloading)
            }
            if downloading, let state {
                if state.progress <= 0.05 {
                    ProgressView()
                    Text("Preparing the map for offline use. This can take a few minutes.")
                        .font(.caption).foregroundColor(.muted)
                } else {
                    ProgressView(value: state.progress)
                    Text("Downloading and verifying offline data: \(Int(state.progress * 100))%")
                    .font(.caption).foregroundColor(.muted)
                }
            } else {
                Text(ready ? "Map and homes verified on this device." : (failed ? (state?.errorMessage ?? "Download could not be verified. Try again while connected.") : "Download the map and homes before working without service."))
                .font(.caption).foregroundColor(.muted)
            }
        }
        .padding(16).background(Color.bgSecondary).cornerRadius(12)
        .task(id: id) { await campaignDownloadService.refreshState(campaignId: id) }
    }
}
