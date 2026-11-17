import Foundation

/// Integer thresholds avoid requiring an exact percentage (e.g. 2 of 7).
enum SessionMilestone: Int, CaseIterable, Identifiable, Codable {
    case momentum = 25, halfway = 50, finishInSight = 75, bringItHome = 90, complete = 100
    var id: Int { rawValue }
    var headline: String {
        switch self {
        case .momentum: return "MOMENTUM\nBUILT."
        case .halfway: return "HALFWAY\nTHERE."
        case .finishInSight: return "FINISH\nIN SIGHT."
        case .bringItHome: return "BRING\nIT HOME."
        case .complete: return "TARGET\nCRUSHED."
        }
    }
    static func reached(_ progress: Double) -> Self? {
        guard progress.isFinite else { return nil }
        return allCases.last { progress >= Double($0.rawValue) / 100 }
    }
}

/// Persist per session, not per view. Target edits rebaseline without awarding progress.
struct SessionMilestoneLedger: Codable {
    var target: Int
    var metric: String
    var highest: Int

    init(target: Int, metric: String, progress: Double) {
        self.target = target
        self.metric = metric
        highest = SessionMilestone.reached(progress)?.rawValue ?? 0
    }

    mutating func advance(target: Int, metric: String, progress: Double) -> SessionMilestone? {
        guard target > 0, progress.isFinite else { return nil }
        let reached = SessionMilestone.reached(progress)?.rawValue ?? 0
        guard self.target == target, self.metric == metric else {
            self.target = target
            self.metric = metric
            highest = max(highest, reached)
            return nil
        }
        guard reached > highest else { return nil }
        highest = reached
        return SessionMilestone(rawValue: reached)
    }
}
