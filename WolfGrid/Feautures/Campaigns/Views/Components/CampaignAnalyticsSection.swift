import SwiftUI

struct CampaignAnalyticsSection: View {
    let activitiesLoaded: Bool
    let presentation: CampaignDetailPresentation?
    let shouldShowFullDemoStatsCard: Bool
    let hasNoActivities: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Analytics")
                .font(.subheading)
                .foregroundColor(.text)

            VStack(alignment: .leading, spacing: 12) {
                if !activitiesLoaded {
                    ProgressView()
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                } else if let presentation, presentation.hasAnalytics {
                    if shouldShowFullDemoStatsCard {
                        DemoCampaignFullStatsCard(presentation: presentation)
                    } else {
                        StatGrid(stats: presentation.analyticsStats, columns: 2)
                    }
                } else if hasNoActivities {
                    Text("No session activity yet")
                        .font(.body)
                        .foregroundColor(.muted)
                        .frame(maxWidth: .infinity, alignment: .center)
                        .padding(.vertical, 12)
                }
            }
            .padding(16)
            .background(Color.bgSecondary)
            .cornerRadius(12)
        }
    }
}
