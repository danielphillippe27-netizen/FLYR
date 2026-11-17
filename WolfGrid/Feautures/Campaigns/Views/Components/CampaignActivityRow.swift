import SwiftUI
import CoreLocation

// MARK: - Campaign Activity Row

struct CampaignActivityRow: View {
    let session: SessionRecord
    let index: Int

    private static let shortDateTimeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateStyle = .short
        f.timeStyle = .short
        return f
    }()

    private var countLabel: String {
        return "\(session.doorsCount) doors"
    }

    private var distanceLabel: String? {
        guard let m = session.distance_meters, m > 0 else { return nil }
        return String(format: "%.1f km", m / 1000.0)
    }

    private var summaryText: String {
        var parts = [Self.shortDateTimeFormatter.string(from: session.start_time), countLabel]
        if let d = distanceLabel { parts.append(d) }
        return parts.joined(separator: " · ")
    }

    var body: some View {
        HStack {
            Text("\(index).")
                .font(.flyrCaption)
                .foregroundColor(.muted)
                .frame(width: 20, alignment: .leading)
            Text(summaryText)
                .font(.body)
                .foregroundColor(.text)
            Spacer()
        }
    }
}
