import SwiftUI

struct CampaignProgressSection: View {
    let progress: Double?

    var body: some View {
        // Progress Section
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Progress")
                    .font(.subheading)
                    .foregroundColor(.text)

                Spacer()

                if let progress = progress {
                    Text("\(Int((progress * 100).rounded()))% completed")
                        .font(.label)
                        .fontWeight(.medium)
                        .foregroundColor(.text)
                }
            }

            if let progress = progress {
                ProgressBar(value: progress)
            } else {
                Text("Progress unavailable")
                    .font(.flyrCaption)
                    .foregroundColor(.muted)
            }
        }
        .padding(16)
        .background(Color.bgSecondary)
        .cornerRadius(12)
    }
}
