import SwiftUI

struct FarmLeadsSection: View {
    @ObservedObject var viewModel: FarmDetailViewModel
    @Binding var isLeadsExpanded: Bool
    @Binding var showAllLeads: Bool

    var body: some View {
        FarmExpandableSection(
            title: "Leads",
            icon: "tray.full.fill",
            count: viewModel.leadsLoadFailed || viewModel.activityLoadFailed || viewModel.isLoading ? nil : viewModel.totalLeadCount,
            expanded: $isLeadsExpanded,
            contentVerticalPadding: 4
        ) {
            if viewModel.isLoading {
                ProgressView().frame(maxWidth: .infinity).padding()
            } else if viewModel.leadsLoadFailed || viewModel.activityLoadFailed {
                Text("Farm leads could not be loaded. Pull down to retry.").foregroundColor(.muted)
            } else if viewModel.totalLeadCount == 0 {
                Text("No farm leads yet").foregroundColor(.muted)
            } else {
                FarmLeadRows(viewModel: viewModel, limit: 5)
                if viewModel.totalLeadCount > 5 {
                    Button("See all \(viewModel.totalLeadCount) leads") { showAllLeads = true }.foregroundColor(.accent)
                }
            }
        }
    }
}
