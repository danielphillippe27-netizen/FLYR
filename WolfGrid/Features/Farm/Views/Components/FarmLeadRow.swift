import SwiftUI

struct FarmLeadRows: View {
    @ObservedObject var viewModel: FarmDetailViewModel
    var limit: Int = .max

    var body: some View {
        ForEach(viewModel.sortedFarmLeads.prefix(limit)) { lead in
            if let fieldLead = viewModel.fieldLeads.first(where: { $0.id == lead.id }) {
                fieldLeadLink(fieldLead)
            } else {
                NavigationLink {
                    Form {
                        if let address = lead.address, !address.isEmpty {
                            LabeledContent("Address", value: address)
                        }
                        if let phone = lead.phone, !phone.isEmpty {
                            LabeledContent("Phone", value: phone)
                        }
                        if let email = lead.email, !email.isEmpty {
                            LabeledContent("Email", value: email)
                        }
                        LabeledContent("Source", value: lead.leadSource.displayName)
                        LabeledContent("Added", value: lead.createdAt.formatted(date: .abbreviated, time: .omitted))
                    }
                    .navigationTitle(title(name: lead.name, address: lead.address))
                    .navigationBarTitleDisplayMode(.inline)
                } label: {
                    FarmLeadRow(
                        title: title(name: lead.name, address: lead.address),
                        subtitle: lead.leadSource.displayName + " · " + lead.createdAt.formatted(date: .abbreviated, time: .omitted)
                    )
                }
                .buttonStyle(.plain)
            }
        }
        ForEach(viewModel.uniqueFieldLeads.prefix(limit)) { lead in
            fieldLeadLink(lead)
        }
    }

    private func fieldLeadLink(_ lead: FieldLead) -> some View {
        let note = lead.notes?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return NavigationLink {
            FarmFieldLeadDetail(viewModel: viewModel, initialLead: lead)
        } label: {
            FarmLeadRow(
                title: title(name: lead.name, address: lead.listDisplayAddress),
                subtitle: note.isEmpty ? lead.createdAt.formatted(date: .abbreviated, time: .omitted) : note
            )
        }
        .buttonStyle(.plain)
    }

    private func title(name: String?, address: String?) -> String {
        let name = name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !name.isEmpty { return name }
        let address = address?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return address.isEmpty ? "New lead" : address
    }
}

private struct FarmLeadRow: View {
    let title: String
    let subtitle: String

    var body: some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.flyrSubheadline.weight(.semibold))
                    .foregroundStyle(Color.text)
                    .lineLimit(1)
                Text(subtitle)
                    .font(.flyrCaption)
                    .foregroundStyle(Color.muted)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right")
                .font(.caption.weight(.medium))
                .foregroundStyle(Color.muted)
                .accessibilityHidden(true)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .frame(minHeight: 44)
        .contentShape(Rectangle())
    }
}

private struct FarmFieldLeadDetail: View {
    @ObservedObject var viewModel: FarmDetailViewModel
    let initialLead: FieldLead

    var body: some View {
        LeadDetailView(
            lead: viewModel.fieldLeads.first { $0.id == initialLead.id } ?? initialLead,
            onConnectCRM: {},
            onLeadUpdated: { updated in
                if let index = viewModel.fieldLeads.firstIndex(where: { $0.id == updated.id }) {
                    viewModel.fieldLeads[index] = updated
                }
            }
        )
    }
}
