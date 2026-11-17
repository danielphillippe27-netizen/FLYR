import SwiftUI

struct WolfySalesHomeSummary: View {
    let workspaceID: UUID
    let weeklyDoors: Int?
    let refreshToken: String?

    @State private var snapshot: Snapshot?
    @State private var loadFailed = false
    @State private var refreshID = UUID()

    private struct Snapshot {
        let appointments: Int?
        let closedAppointments: Int?
        let yearToDateSales: String?
    }

    private struct LoadKey: Equatable {
        let token: String?
        let refreshID: UUID
    }

    var body: some View {
        VStack(spacing: 20) {
            FieldSalesCommissionHomeView(refreshToken: refreshToken, showsHeader: false, showsNote: false)

            HStack(alignment: .top, spacing: 8) {
                metric("Doors", weeklyDoors.map(String.init))
                metric("Appointments", snapshot?.appointments.map(String.init))
                metric("Closed", snapshot?.closedAppointments.map(String.init), accessibilityLabel: "Appointments closed")
                metric("YTD sales", snapshot?.yearToDateSales, accessibilityLabel: "Year-to-date sales value")
            }
            .padding(.vertical, 8)

            if loadFailed {
                Button("Retry sales summary") { refreshID = UUID() }
                    .font(.subheadline)
            }
        }
        .task(id: LoadKey(token: refreshToken, refreshID: refreshID)) { await load() }
        .onReceive(NotificationCenter.default.publisher(for: .fieldSalesChanged)) { _ in
            refreshID = UUID()
        }
    }

    private func metric(_ title: String, _ value: String?, accessibilityLabel: String? = nil) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title.uppercased())
                .font(.caption2.weight(.semibold))
                .tracking(0.5)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.65)
            Text(value ?? "—")
                .font(.title2.weight(.semibold))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.5)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityLabel ?? title)
        .accessibilityValue(value ?? "Unavailable")
    }

    private func load() async {
        loadFailed = false
        do {
            async let week = FieldSalesReport.load(workspaceID, filter: ["period": "week", "scope": "self", "limit": "1"])
            async let year = FieldSalesReport.load(workspaceID, filter: ["period": "year", "scope": "self", "limit": "1"])
            let (weeklyReport, yearlyReport) = try await (week, year)
            guard !Task.isCancelled else { return }
            snapshot = Snapshot(
                appointments: weeklyReport.metrics?.appointments,
                closedAppointments: weeklyReport.metrics?.appointments_converted,
                yearToDateSales: yearlyReport.summary.map {
                    FieldSalesService.money($0.sold_value_minor, currency: yearlyReport.currency)
                }
            )
        } catch {
            guard !Task.isCancelled else { return }
            loadFailed = true
        }
    }
}
