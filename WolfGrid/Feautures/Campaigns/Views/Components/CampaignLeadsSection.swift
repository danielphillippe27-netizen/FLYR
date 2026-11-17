import SwiftUI

struct CampaignLeadsSection: View {
    let effectiveCampaignLeads: [FieldLead]
    let effectiveCampaignLeadsCount: Int
    let leadsLoaded: Bool
    @Binding var isLeadsExpanded: Bool
    @Binding var campaignOutreachMode: ContactOutreachMode?
    @Binding var selectedLead: FieldLead?

    var body: some View {
        // Leads Section (collapsible, same style as Addresses)
        VStack(alignment: .leading, spacing: 0) {
            CampaignSectionHeader(
                title: "Leads", icon: "tray.full.fill", count: effectiveCampaignLeadsCount,
                isExpanded: $isLeadsExpanded
            )

            if isLeadsExpanded {
                if !effectiveCampaignLeads.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Button { campaignOutreachMode = .call } label: { Label("Call list", systemImage: "phone") }
                            Button { campaignOutreachMode = .text } label: { Label("Message list", systemImage: "message") }
                        }
                        .buttonStyle(.bordered)
                        ForEach(Array(effectiveCampaignLeads.prefix(5).enumerated()), id: \.element.id) { index, lead in
                            Button {
                                HapticManager.light()
                                selectedLead = lead
                            } label: {
                                HStack {
                                    Text("\(index + 1).")
                                        .font(.flyrCaption)
                                        .foregroundColor(.muted)
                                        .frame(width: 20, alignment: .leading)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(lead.address)
                                            .font(.body)
                                            .foregroundColor(.text)
                                        if let name = lead.name, !name.isEmpty {
                                            Text(name)
                                                .font(.flyrCaption)
                                                .foregroundColor(.muted)
                                        }
                                    }
                                    Spacer()
                                }
                            }
                            .contentShape(Rectangle())
                            .buttonStyle(.plain)
                        }
                        if effectiveCampaignLeads.count > 5 {
                            Button("See all \(effectiveCampaignLeads.count) leads") {
                                // TODO: Show full leads list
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
                } else if leadsLoaded {
                    Text("No leads yet")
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
