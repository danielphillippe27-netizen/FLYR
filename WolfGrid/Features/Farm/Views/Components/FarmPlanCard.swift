import SwiftUI

struct FarmPlanCard: View {
    @Binding var expanded: Bool
    let round: Int?
    let homeCount: Int?
    let visitedCount: Int?
    let isLoading: Bool
    let onManageRound: () -> Void
    let onOpenPlanner: () -> Void

    var body: some View {
        FarmExpandableSection(
            title: "Farm Plan",
            icon: "calendar",
            count: nil,
            expanded: $expanded,
            summary: round.map { "Round \($0)" }
        ) {
            if round != nil {
                if let homeCount, let visitedCount {
                    if homeCount > 0 {
                        ProgressBar(value: min(Double(visitedCount) / Double(homeCount), 1))
                    }
                    Text("\(visitedCount) of \(homeCount) homes visited")
                        .font(.flyrCaption)
                        .foregroundStyle(Color.muted)
                } else if isLoading {
                    ProgressView("Loading round progress…")
                } else {
                    Text("Round progress unavailable")
                        .font(.flyrCaption)
                        .foregroundStyle(Color.muted)
                }
            } else {
                Text(isLoading ? "Loading saved round…" : "Saved round unavailable. Pull to refresh.")
                    .font(.flyrSubheadline)
                    .foregroundStyle(Color.muted)
            }

            ViewThatFits(in: .horizontal) {
                HStack(spacing: 20) {
                    roundButton
                    plannerButton
                }
                VStack(alignment: .leading, spacing: 0) {
                    roundButton
                    plannerButton
                }
            }
        }
    }

    private var roundButton: some View {
        Button("Manage Round", action: onManageRound)
            .frame(minHeight: 44)
    }

    private var plannerButton: some View {
        Button("Touch Planner", action: onOpenPlanner)
            .frame(minHeight: 44)
    }
}
