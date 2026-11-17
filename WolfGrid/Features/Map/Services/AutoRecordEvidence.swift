import CoreLocation
import Foundation

/// A timer is not new GPS evidence. Require a continuous sequence of distinct fixes
/// at one target, and movement away from the last automatic completion before another.
struct AutoRecordEvidence {
    static let defaultDwellSeconds: TimeInterval = 4

    private var sessionId: UUID?
    private var targetId: String?
    private var first: CLLocation?
    private var latest: CLLocation?
    private var count = 0
    private var completionAnchor: CLLocation?
    private var completionTargetId: String?

    mutating func resetDwell() {
        targetId = nil
        first = nil
        latest = nil
        count = 0
    }

    mutating func observe(sessionId: UUID?, targetId: String, location: CLLocation,
                          dwellSeconds: TimeInterval = Self.defaultDwellSeconds) -> Bool {
        if self.sessionId != sessionId {
            self = Self()
            self.sessionId = sessionId
        }
        guard location.horizontalAccuracy.isFinite, location.horizontalAccuracy > 0,
              location.horizontalAccuracy <= 15,
              location.speed.isFinite, location.speed < 2.5 else {
            resetDwell()
            return false
        }
        if let anchor = completionAnchor, completionTargetId != targetId {
            let requiredMovement = max(10, hypot(anchor.horizontalAccuracy, location.horizontalAccuracy))
            guard location.distance(from: anchor) >= requiredMovement else {
                resetDwell()
                return false
            }
        }
        if let latest, location.timestamp <= latest.timestamp { return false }
        if self.targetId != targetId || latest.map({ location.timestamp.timeIntervalSince($0.timestamp) > 3 }) == true
            || first.map({ location.distance(from: $0) > 8 }) == true {
            resetDwell()
        }
        if first == nil {
            self.targetId = targetId
            first = location
        }
        latest = location
        count += 1
        return count >= 3 && location.timestamp.timeIntervalSince(first!.timestamp) >= dwellSeconds
    }

    mutating func didComplete(at location: CLLocation) {
        completionAnchor = location
        completionTargetId = targetId
        resetDwell()
    }
}
