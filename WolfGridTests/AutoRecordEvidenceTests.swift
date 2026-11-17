import CoreLocation
import XCTest
@testable import WolfGrid

final class AutoRecordEvidenceTests: XCTestCase {
    private let session = UUID()
    private func fix(_ t: Double, meters: Double = 0, accuracy: Double = 5, speed: Double = 0) -> CLLocation {
        CLLocation(coordinate: .init(latitude: 43.9 + meters / 111_320, longitude: -78.8),
                   altitude: 0, horizontalAccuracy: accuracy, verticalAccuracy: 5,
                   course: 0, speed: speed, timestamp: Date(timeIntervalSince1970: 1_800_000_000 + t))
    }
    func testRepeatedTimerReadCannotCompleteVisit() {
        var evidence = AutoRecordEvidence()
        for _ in 0..<30 {
            XCTAssertFalse(evidence.observe(sessionId: session, targetId: "A", location: fix(0)))
        }
    }
    func testFreshStationaryFixesCompleteVisit() {
        var evidence = AutoRecordEvidence()
        for t in 0..<4 {
            XCTAssertFalse(evidence.observe(sessionId: session, targetId: "A", location: fix(Double(t))))
        }
        XCTAssertTrue(evidence.observe(sessionId: session, targetId: "A", location: fix(4)))
    }
    func testEightNearbyHomesCannotCompleteWithoutMovement() {
        var evidence = AutoRecordEvidence()
        evidence.didComplete(at: fix(0))
        for home in 1...8 {
            for t in 0...6 {
                XCTAssertFalse(evidence.observe(sessionId: nil, targetId: "\(home)",
                    location: fix(Double(home * 10 + t), meters: Double(t % 3))))
            }
        }
    }
    func testMovementAndFreshDwellAllowNextHome() {
        var evidence = AutoRecordEvidence()
        _ = evidence.observe(sessionId: session, targetId: "A", location: fix(0))
        evidence.didComplete(at: fix(0))
        for t in 1...4 {
            XCTAssertFalse(evidence.observe(sessionId: session, targetId: "B", location: fix(Double(t), meters: 15)))
        }
        XCTAssertTrue(evidence.observe(sessionId: session, targetId: "B", location: fix(5, meters: 15)))
    }
    func testGapCannotCountAsDwell() {
        var evidence = AutoRecordEvidence()
        for t in [0.0, 1, 2, 8, 9, 10] {
            XCTAssertFalse(evidence.observe(sessionId: session, targetId: "A", location: fix(t)))
        }
    }
    func testTargetSwitchCannotReuseDwell() {
        var evidence = AutoRecordEvidence()
        for t in 0...3 { _ = evidence.observe(sessionId: session, targetId: "A", location: fix(Double(t))) }
        XCTAssertFalse(evidence.observe(sessionId: session, targetId: "B", location: fix(4)))
    }
    func testFastOrPoorFixResetsDwell() {
        for invalid in [fix(4, accuracy: 20), fix(4, speed: 3)] {
            var evidence = AutoRecordEvidence()
            for t in 0...3 { _ = evidence.observe(sessionId: session, targetId: "A", location: fix(Double(t))) }
            XCTAssertFalse(evidence.observe(sessionId: session, targetId: "A", location: invalid))
            XCTAssertFalse(evidence.observe(sessionId: session, targetId: "A", location: fix(5)))
        }
    }
    func testFailedSaveCanRetrySameTargetWithoutMovement() {
        var evidence = AutoRecordEvidence()
        for t in 0...4 { _ = evidence.observe(sessionId: session, targetId: "A", location: fix(Double(t))) }
        evidence.didComplete(at: fix(4))
        for t in 5...8 { XCTAssertFalse(evidence.observe(sessionId: session, targetId: "A", location: fix(Double(t)))) }
        XCTAssertTrue(evidence.observe(sessionId: session, targetId: "A", location: fix(9)))
    }
    func testNewSessionClearsPreviousCompletionAnchor() {
        var evidence = AutoRecordEvidence()
        _ = evidence.observe(sessionId: session, targetId: "A", location: fix(0))
        evidence.didComplete(at: fix(0))
        let next = UUID()
        for t in 1...4 { XCTAssertFalse(evidence.observe(sessionId: next, targetId: "A", location: fix(Double(t)))) }
        XCTAssertTrue(evidence.observe(sessionId: next, targetId: "A", location: fix(5)))
    }
}
