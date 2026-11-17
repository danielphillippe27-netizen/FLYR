import SwiftUI

struct CampaignSectionHeader: View {
    let title: String
    let icon: String
    let count: Int?
    @Binding var isExpanded: Bool

    var body: some View {
        Button(action: {
            HapticManager.light()
            withAnimation(.easeInOut(duration: 0.2)) {
                isExpanded.toggle()
            }
        }) {
            HStack {
                Image(systemName: icon)
                    .font(.subheadline)
                    .foregroundColor(.accent)
                Text(title)
                    .font(.subheading)
                    .foregroundColor(.text)
                Spacer()
                if let count {
                    Text("\(count) total")
                        .font(.label)
                        .foregroundColor(.muted)
                }
                Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                    .font(.caption)
                    .fontWeight(.medium)
                    .foregroundColor(.muted)
            }
            .padding(16)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
