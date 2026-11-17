import SwiftUI
import CoreLocation

struct DemoCampaignFullStatsCard: View {
    let presentation: CampaignDetailPresentation

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Just Listed Mearns")
                        .font(.label)
                        .fontWeight(.semibold)
                        .foregroundColor(.text)
                    Text("Demo Performance Snapshot")
                        .font(.flyrCaption)
                        .foregroundColor(.muted)
                }
                Spacer()
                Text("\(presentation.progressPercent)%")
                    .font(.title3)
                    .fontWeight(.bold)
                    .foregroundColor(.accent)
            }

            ProgressBar(value: presentation.progressValue)

            StatGrid(
                stats: [
                    StatPill(value: "\(presentation.totalDoors)", label: "Total Doors"),
                    StatPill(value: "\(presentation.doorsHit)", label: "Doors Hit", hasAccentHighlight: true),
                    StatPill(value: "\(presentation.conversations)", label: "Conversations"),
                    StatPill(value: "\(presentation.leads)", label: "Leads"),
                    StatPill(value: "\(presentation.appointments)", label: "Appointments"),
                    StatPill(value: "\(presentation.sessionsCount)", label: "Sessions")
                ],
                columns: 2
            )

            Rectangle()
                .fill(Color.muted.opacity(0.2))
                .frame(height: 1)

            StatGrid(
                stats: [
                    StatPill(value: String(format: "%.1f%%", presentation.conversationPerDoorRate), label: "Convo / Door"),
                    StatPill(value: String(format: "%.1f%%", presentation.leadPerConversationRate), label: "Lead / Convo"),
                    StatPill(value: presentation.timeLabel, label: "Time"),
                    StatPill(value: String(format: "%.1f km", presentation.distanceKm), label: "Distance")
                ],
                columns: 2
            )
        }
        .padding(16)
        .background(Color.bgTertiary)
        .cornerRadius(12)
    }
}
