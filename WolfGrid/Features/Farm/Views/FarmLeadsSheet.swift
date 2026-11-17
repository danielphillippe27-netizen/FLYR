import SwiftUI

struct FarmLeadsSheet: View {
    @ObservedObject var viewModel: FarmDetailViewModel
    @Binding var showAllLeads: Bool

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(spacing: 8) {
                    FarmLeadRows(viewModel: viewModel)
                }
                .padding(16)
            }
            .navigationTitle("Farm Leads")
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Done") { showAllLeads = false } } }
        }
    }
}
