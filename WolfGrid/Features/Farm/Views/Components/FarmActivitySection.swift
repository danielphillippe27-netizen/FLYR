import SwiftUI

struct FarmActivitySection: View {
    @ObservedObject var viewModel: FarmDetailViewModel
    @Binding var isActivityExpanded: Bool

    var body: some View {
        FarmExpandableSection(title: "Activity", icon: "clock.arrow.circlepath", count: viewModel.activityLoadFailed || viewModel.isLoading ? nil : viewModel.sessions.count, expanded: $isActivityExpanded) {
            if viewModel.isLoading {
                ProgressView().frame(maxWidth: .infinity).padding()
            } else if viewModel.activityLoadFailed {
                Text("Activity could not be loaded. Pull down to retry.").foregroundColor(.muted)
            } else if viewModel.sessions.isEmpty {
                Text("No farm sessions yet").foregroundColor(.muted)
            } else {
                ForEach(viewModel.sessions, id: \.id) { session in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(session.start_time, style: .date).font(.flyrSubheadline.weight(.semibold)).foregroundColor(.text)
                        Text("\(session.doorsCount) homes visited · \(session.conversations ?? 0) conversations · \(session.leadsCreated) leads")
                            .font(.flyrCaption).foregroundColor(.muted)
                    }.frame(maxWidth: .infinity, alignment: .leading).padding(10)
                        .background(Color.bgTertiary).clipShape(RoundedRectangle(cornerRadius: 12))
                }
            }
        }
    }
}
