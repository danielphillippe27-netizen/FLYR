import SwiftUI

struct CampaignActivitySection: View {
    let campaignActivities: [SessionRecord]
    let activityCount: Int
    let activitiesLoaded: Bool
    @Binding var isActivityExpanded: Bool
    @Binding var selectedSessionForShare: SessionRecord?

    var body: some View {
        // Activity Section (collapsible, below Addresses)
        VStack(alignment: .leading, spacing: 0) {
            CampaignSectionHeader(
                title: "Activity", icon: "figure.walk", count: activityCount,
                isExpanded: $isActivityExpanded
            )

            if isActivityExpanded {
                if !campaignActivities.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(Array(campaignActivities.prefix(5).enumerated()), id: \.offset) { index, session in
                            Button(action: {
                                HapticManager.light()
                                selectedSessionForShare = session
                            }) {
                                CampaignActivityRow(session: session, index: index + 1)
                            }
                            .buttonStyle(.plain)
                        }
                        if campaignActivities.count > 5 {
                            Button("See all \(campaignActivities.count) sessions") {
                                // TODO: Show full sessions list
                            }
                            .font(.label)
                            .foregroundColor(.accent)
                        }
                    }
                    .padding(12)
                    .background(Color.bgTertiary)
                    .cornerRadius(8)
                    .padding(.horizontal, 16)
                    .padding(.bottom, 16)
                } else if activitiesLoaded {
                    Text("No activity yet")
                        .font(.body)
                        .foregroundColor(.muted)
                        .frame(maxWidth: .infinity, alignment: .center)
                        .padding(20)
                        .background(Color.bgTertiary)
                        .cornerRadius(8)
                        .padding(.horizontal, 16)
                        .padding(.bottom, 16)
                } else {
                    ProgressView()
                        .frame(maxWidth: .infinity)
                        .padding(20)
                        .background(Color.bgTertiary)
                        .cornerRadius(8)
                        .padding(.horizontal, 16)
                        .padding(.bottom, 16)
                }
            }
        }
        .background(Color.bgSecondary)
        .cornerRadius(12)
    }
}
