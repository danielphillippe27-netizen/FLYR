import SwiftUI
import CoreLocation

// MARK: - Full Addresses Sheet

struct FullAddressesSheet: View {
    let addresses: [CampaignAddress]
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                ForEach(Array(addresses.enumerated()), id: \.element.id) { index, address in
                    HStack(alignment: .top, spacing: 12) {
                        Text("\(index + 1).")
                            .font(.flyrCaption)
                            .foregroundColor(.muted)
                            .frame(width: 24, alignment: .leading)
                        Text(address.address)
                            .font(.body)
                            .foregroundColor(.text)
                        Spacer(minLength: 0)
                    }
                    .listRowBackground(Color.bgTertiary)
                    .listRowSeparatorTint(.muted.opacity(0.3))
                }
            }
            .listStyle(.plain)
            .background(Color.bg)
            .navigationTitle("\(addresses.count) Addresses")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        HapticManager.light()
                        dismiss()
                    }
                    .font(.label)
                    .foregroundColor(.accent)
                }
            }
        }
    }
}
