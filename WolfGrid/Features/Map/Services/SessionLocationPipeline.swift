import CoreLocation
import Foundation

/// One quality gate for the live position, camera, presence and visit inference.
/// Display stabilization never changes the raw fixes used for recorded evidence.
struct SessionLocationPipeline {
    enum Quality: Equatable {
        case searching, tracking, weakSignal, reducedAccuracy, stale

        var message: String? {
            switch self {
            case .searching: return "Finding your location…"
            case .tracking: return nil
            case .weakSignal: return "GPS signal is weak. Waiting for a reliable position."
            case .reducedAccuracy: return "Turn on Precise Location for accurate walking routes."
            case .stale: return "GPS signal lost. Waiting to reconnect…"
            }
        }
    }

    enum Rejection: String {
        case invalid, stale, outOfOrder, poorAccuracy, reducedAccuracy, jump
    }

    struct Update {
        let raw: CLLocation
        let display: CLLocation
        let trackPoint: CLLocation?
        let startsNewSegment: Bool
        let addedDistance: Double
    }

    enum Result {
        case accepted(Update)
        case rejected(Rejection)
    }

    static let maximumFixAge: TimeInterval = 10
    static let maximumLiveAccuracy = 25.0
    static let maximumRecordingAccuracy = 15.0
    private(set) var quality: Quality = .searching
    private(set) var latestRaw: CLLocation?
    private(set) var displayLocation: CLLocation?
    private(set) var rejectionCounts: [Rejection: Int] = [:]
    private(set) var acceptedCount = 0
    private var lastObservedTimestamp: Date?
    private var lastRecorded: CLLocation?
    private var needsSegmentBreak = true
    private var recoveryAnchor: CLLocation?
    private var recoveryCount = 0

    static func isFresh(_ location: CLLocation, now: Date = Date()) -> Bool {
        let age = now.timeIntervalSince(location.timestamp)
        return age.isFinite && age >= -2 && age <= maximumFixAge
    }

    mutating func reset() { self = Self() }

    mutating func markUnavailable() {
        quality = .weakSignal
        lastRecorded = nil
        needsSegmentBreak = true
        recoveryAnchor = nil
        recoveryCount = 0
    }

    /// Called on a timer as well as updates: a lost signal must not look like a live fix.
    mutating func refresh(now: Date, precise: Bool) {
        if !precise {
            quality = .reducedAccuracy
            latestRaw = nil
            displayLocation = nil
            lastRecorded = nil
            needsSegmentBreak = true
        } else if let latestRaw, !Self.isFresh(latestRaw, now: now) {
            quality = .stale
            displayLocation = nil
            lastRecorded = nil
            needsSegmentBreak = true
        } else if quality == .reducedAccuracy {
            quality = .searching
        }
    }

    mutating func process(_ location: CLLocation, now: Date, precise: Bool) -> Result {
        refresh(now: now, precise: precise)
        guard precise else { return reject(.reducedAccuracy) }
        guard CLLocationCoordinate2DIsValid(location.coordinate),
              location.coordinate.latitude.isFinite, location.coordinate.longitude.isFinite,
              location.horizontalAccuracy.isFinite, location.horizontalAccuracy > 0 else {
            return reject(.invalid)
        }
        guard Self.isFresh(location, now: now) else { return reject(.stale) }
        if let lastObservedTimestamp, location.timestamp <= lastObservedTimestamp {
            return reject(.outOfOrder)
        }
        lastObservedTimestamp = location.timestamp
        guard location.horizontalAccuracy <= Self.maximumLiveAccuracy else {
            return reject(.poorAccuracy)
        }

        var discontinuity = false
        if let previous = latestRaw {
            let elapsed = location.timestamp.timeIntervalSince(previous.timestamp)
            let distance = location.distance(from: previous)
            let uncertainty = min(15, hypot(previous.horizontalAccuracy, location.horizontalAccuracy))
            let reliableSpeed = location.speed.isFinite && location.speed >= 0 &&
                location.speedAccuracy.isFinite && location.speedAccuracy >= 0 && location.speedAccuracy <= 1.5
            let plausibleSpeed = reliableSpeed ? min(10, max(3, location.speed + 3 * location.speedAccuracy)) : 10
            let jump = distance > max(12, elapsed * plausibleSpeed + uncertainty)
            let relocatedAfterGap = elapsed > Self.maximumFixAge && distance > max(20, uncertainty)
            if jump || relocatedAfterGap {
                // Recover from an initially wrong fix or a real relocation only after
                // several fresh, accurate fixes agree. Never connect that gap as walking.
                guard confirmsRecovery(location) else { return reject(.jump, resetRecovery: false) }
                discontinuity = true
            }
            if elapsed > Self.maximumFixAge { discontinuity = true }
        }
        recoveryAnchor = nil
        recoveryCount = 0
        if discontinuity {
            displayLocation = nil
            lastRecorded = nil
            needsSegmentBreak = true
        }

        let display = stabilizedDisplay(for: location)
        latestRaw = location
        displayLocation = display
        acceptedCount += 1
        quality = location.horizontalAccuracy <= Self.maximumRecordingAccuracy ? .tracking : .weakSignal

        var trackPoint: CLLocation?
        var addedDistance = 0.0
        var startsNewSegment = false
        if location.horizontalAccuracy <= Self.maximumRecordingAccuracy {
            if let previous = lastRecorded {
                let distance = location.distance(from: previous)
                let elapsed = location.timestamp.timeIntervalSince(previous.timestamp)
                let hasSpeed = location.speed.isFinite && location.speed >= 0
                let stationary = hasSpeed && location.speed < 0.2
                let movementFloor = hasSpeed ? 3.0 : max(4, min(8, location.horizontalAccuracy * 0.65))
                if !stationary && distance >= movementFloor {
                    trackPoint = location
                    // A sparse trail does not itself mean GPS was lost; refresh/process
                    // set needsSegmentBreak when the trusted fix stream actually stops.
                    startsNewSegment = needsSegmentBreak
                    addedDistance = startsNewSegment ? 0 : distance
                    if elapsed <= 0 { trackPoint = nil }
                }
            } else {
                trackPoint = location
                startsNewSegment = true
            }
        } else {
            // Do not invent distance through an interval too uncertain to record.
            needsSegmentBreak = true
            lastRecorded = nil
        }
        if trackPoint != nil {
            lastRecorded = location
            needsSegmentBreak = false
        }
        return .accepted(Update(raw: location, display: display, trackPoint: trackPoint,
                                startsNewSegment: startsNewSegment, addedDistance: addedDistance))
    }

    private mutating func reject(_ reason: Rejection, resetRecovery: Bool = true) -> Result {
        rejectionCounts[reason, default: 0] += 1
        // Delayed/duplicate deliveries must not overwrite the quality of a newer fix.
        if reason != .outOfOrder && reason != .stale && reason != .reducedAccuracy {
            quality = .weakSignal
            needsSegmentBreak = true
            lastRecorded = nil
        }
        if resetRecovery { recoveryAnchor = nil; recoveryCount = 0 }
        return .rejected(reason)
    }

    private mutating func confirmsRecovery(_ location: CLLocation) -> Bool {
        guard location.horizontalAccuracy <= Self.maximumRecordingAccuracy else {
            recoveryAnchor = nil
            recoveryCount = 0
            return false
        }
        if let anchor = recoveryAnchor,
           location.timestamp.timeIntervalSince(anchor.timestamp) <= 8,
           location.distance(from: anchor) <= max(8, location.horizontalAccuracy) {
            recoveryCount += 1
            return recoveryCount >= 3 && location.timestamp.timeIntervalSince(anchor.timestamp) >= 2
        }
        recoveryAnchor = location
        recoveryCount = 1
        return false
    }

    private func stabilizedDisplay(for raw: CLLocation) -> CLLocation {
        guard let previous = displayLocation else { return raw }
        let distance = raw.distance(from: previous)
        let moving = raw.speed.isFinite && raw.speed >= 0.35 &&
            (raw.speedAccuracy < 0 || raw.speedAccuracy <= 1.5)
        let reliablyStationary = raw.speed >= 0 && raw.speed < 0.2 &&
            raw.speedAccuracy >= 0 && raw.speedAccuracy <= 0.5
        let deadband = moving ? 0.6 : (reliablyStationary
            ? max(4, min(12, raw.horizontalAccuracy * 1.5))
            : max(3, min(6, raw.horizontalAccuracy * 0.65)))
        let coordinate: CLLocationCoordinate2D
        // Compare raw accuracies: the display radius includes stabilization offset
        // and must never be mistaken for the sensor becoming more accurate.
        let accuracyImproved = raw.horizontalAccuracy < (latestRaw?.horizontalAccuracy ?? raw.horizontalAccuracy) * 0.6
        if distance <= deadband && !accuracyImproved {
            coordinate = previous.coordinate
        } else {
            // Short time-based smoothing while moving; no road/parcel snapping.
            let elapsed = max(0, raw.timestamp.timeIntervalSince(previous.timestamp))
            let weight = moving ? 1 - exp(-elapsed / 0.35) : 1
            var longitudeDelta = raw.coordinate.longitude - previous.coordinate.longitude
            if longitudeDelta > 180 { longitudeDelta -= 360 }
            if longitudeDelta < -180 { longitudeDelta += 360 }
            let longitude = previous.coordinate.longitude + longitudeDelta * weight
            coordinate = CLLocationCoordinate2D(
                latitude: previous.coordinate.latitude + (raw.coordinate.latitude - previous.coordinate.latitude) * weight,
                longitude: longitude > 180 ? longitude - 360 : (longitude < -180 ? longitude + 360 : longitude))
        }
        let offset = raw.distance(from: CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude))
        return CLLocation(coordinate: coordinate, altitude: raw.altitude,
                          horizontalAccuracy: raw.horizontalAccuracy + offset, verticalAccuracy: raw.verticalAccuracy,
                          course: raw.course, courseAccuracy: raw.courseAccuracy,
                          speed: raw.speed, speedAccuracy: raw.speedAccuracy, timestamp: raw.timestamp)
    }
}
