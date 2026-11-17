import XCTest
@testable import WolfGrid

final class SessionMilestoneTests: XCTestCase {
    func testFractionalAndSkippedThresholds() {
        var ledger = SessionMilestoneLedger(target: 7, metric: "knocks", progress: 0)
        XCTAssertNil(ledger.advance(target: 7, metric: "knocks", progress: 1.0 / 7))
        XCTAssertEqual(ledger.advance(target: 7, metric: "knocks", progress: 2.0 / 7), .momentum)
        XCTAssertEqual(ledger.advance(target: 7, metric: "knocks", progress: 6.0 / 7), .finishInSight)
        XCTAssertEqual(ledger.advance(target: 7, metric: "knocks", progress: 1), .complete)
    }
    func testUndoAndReapplyDoNotReplay() {
        var ledger = SessionMilestoneLedger(target: 100, metric: "knocks", progress: 0)
        XCTAssertEqual(ledger.advance(target: 100, metric: "knocks", progress: 0.5), .halfway)
        XCTAssertNil(ledger.advance(target: 100, metric: "knocks", progress: 0.4))
        XCTAssertNil(ledger.advance(target: 100, metric: "knocks", progress: 0.5))
    }
    func testPersistenceAndRestoredBaseline() throws {
        let original = SessionMilestoneLedger(target: 100, metric: "knocks", progress: 0.75)
        var restored = try JSONDecoder().decode(SessionMilestoneLedger.self, from: JSONEncoder().encode(original))
        XCTAssertNil(restored.advance(target: 100, metric: "knocks", progress: 0.75))
        XCTAssertEqual(restored.advance(target: 100, metric: "knocks", progress: 0.90), .bringItHome)
    }
    func testTargetAndMetricEditsDoNotAwardMilestones() {
        var ledger = SessionMilestoneLedger(target: 100, metric: "knocks", progress: 0.25)
        XCTAssertNil(ledger.advance(target: 30, metric: "knocks", progress: 0.95))
        XCTAssertNil(ledger.advance(target: 30, metric: "conversations", progress: 0.95))
        XCTAssertEqual(ledger.advance(target: 30, metric: "conversations", progress: 1), .complete)
    }
    func testInvalidTargetsAndProgress() {
        var ledger = SessionMilestoneLedger(target: 100, metric: "time", progress: 0)
        XCTAssertNil(ledger.advance(target: 0, metric: "time", progress: 1))
        XCTAssertNil(ledger.advance(target: 100, metric: "time", progress: .nan))
        XCTAssertNil(ledger.advance(target: 100, metric: "time", progress: .infinity))
        XCTAssertNil(ledger.advance(target: 100, metric: "time", progress: -1))
        XCTAssertEqual(ledger.advance(target: 100, metric: "time", progress: 1.5), .complete)
        XCTAssertNil(ledger.advance(target: 100, metric: "time", progress: 2))
    }
    func testSingleUnitGoalOnlyCelebratesCompletion() {
        var ledger = SessionMilestoneLedger(target: 1, metric: "leads", progress: 0)
        XCTAssertEqual(ledger.advance(target: 1, metric: "leads", progress: 1), .complete)
    }
}
