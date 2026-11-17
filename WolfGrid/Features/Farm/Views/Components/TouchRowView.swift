import SwiftUI
import CoreLocation

struct TouchRowView: View {
    let touch: FarmTouch

    private var dateFormatter: DateFormatter {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        return formatter
    }

    var body: some View {
        HStack {
            Image(systemName: touch.effectiveIconName)
                .foregroundColor(colorForTouch(touch))
                .frame(width: 30)

            VStack(alignment: .leading, spacing: 4) {
                Text(touch.displayTitleForFarm)
                    .font(.flyrSubheadline)

                Text(touch.date, formatter: dateFormatter)
                    .font(.flyrCaption)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            if touch.completed {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundColor(.green)
            }
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 12)
                .fill(Color(.systemGray6))
        )
    }

    private func colorForTouch(_ touch: FarmTouch) -> Color {
        switch touch.effectiveColorName {
        case "blue": return .blue
        case "green": return .green
        case "orange": return .flyrPrimary
        case "purple": return .purple
        case "yellow": return .yellow
        case "teal": return .teal
        case "indigo": return .indigo
        default: return .gray
        }
    }
}
