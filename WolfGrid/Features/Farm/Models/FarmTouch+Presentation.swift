import Foundation

extension FarmTouch {
    private var titleContainsPopBy: Bool {
        let normalized = title
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        return normalized.contains("pop by")
            || normalized.contains("pop-by")
            || normalized.contains("popby")
    }

    var displayTitleForFarm: String {
        if effectiveModeRawValue == "pop_by" || effectiveModeRawValue == "popby" || titleContainsPopBy {
            return "Pop-By"
        }
        return effectiveDisplayTitle
    }
}

