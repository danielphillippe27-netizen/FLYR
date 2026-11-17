import SwiftUI

struct CampaignAddressesSection: View {
    let campaign: CampaignV2?
    @Binding var isAddressesExpanded: Bool
    @Binding var showFullAddressesSheet: Bool

    var body: some View {
        // Addresses Section (collapsible, at bottom, hidden by default)
        VStack(alignment: .leading, spacing: 0) {
            CampaignSectionHeader(
                title: "Addresses", icon: "house.fill", count: campaign?.houseCount,
                isExpanded: $isAddressesExpanded
            )

            if isAddressesExpanded {
                if let campaign, !campaign.addresses.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(Array(campaign.addresses.prefix(5).enumerated()), id: \.offset) { index, address in
                            HStack {
                                Text("\(index + 1).")
                                    .font(.flyrCaption)
                                    .foregroundColor(.muted)
                                    .frame(width: 20, alignment: .leading)
                                Text(address.address)
                                    .font(.body)
                                    .foregroundColor(.text)
                                Spacer()
                            }
                        }
                        if campaign.addresses.count > 5 {
                            Button("See all \(campaign.addresses.count) addresses") {
                                HapticManager.light()
                                showFullAddressesSheet = true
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
                } else {
                    Text("No addresses added yet")
                        .font(.body)
                        .foregroundColor(.muted)
                        .frame(maxWidth: .infinity, alignment: .center)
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
