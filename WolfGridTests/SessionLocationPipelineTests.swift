import CoreLocation
import XCTest
@testable import WolfGrid

final class SessionLocationPipelineTests: XCTestCase {
    private let epoch = Date(timeIntervalSince1970: 1_800_000_000)

    private func fix(_ meters: Double = 0, t: Double = 0, accuracy: Double = 5,
                     speed: Double = 1.4) -> CLLocation {
        CLLocation(coordinate: .init(latitude: 43.9 + meters / 111_320, longitude: -78.8),
                   altitude: 100, horizontalAccuracy: accuracy, verticalAccuracy: 5,
                   course: 0, courseAccuracy: 5, speed: speed, speedAccuracy: 0.2,
                   timestamp: epoch.addingTimeInterval(t))
    }

    @discardableResult
    private func accept(_ pipeline: inout SessionLocationPipeline, _ location: CLLocation,
                        file: StaticString = #filePath, line: UInt = #line) throws -> SessionLocationPipeline.Update {
        let result = pipeline.process(location, now: location.timestamp, precise: true)
        guard case .accepted(let update) = result else {
            XCTFail("Expected accepted fix, got \(result)", file: file, line: line)
            throw NSError(domain: "UnexpectedRejection", code: 1)
        }
        return update
    }

    private func assertRejected(_ result: SessionLocationPipeline.Result,
                                _ expected: SessionLocationPipeline.Rejection,
                                file: StaticString = #filePath, line: UInt = #line) {
        guard case .rejected(let reason) = result else {
            return XCTFail("Expected rejection", file: file, line: line)
        }
        XCTAssertEqual(reason, expected, file: file, line: line)
    }

    func testPoorFixCannotMoveMarkerOrBecomeRecordedEvidence() throws {
        var pipeline = SessionLocationPipeline()
        let first = try accept(&pipeline, fix())
        assertRejected(pipeline.process(fix(70, t: 1, accuracy: 80), now: epoch.addingTimeInterval(1), precise: true), .poorAccuracy)
        XCTAssertEqual(pipeline.displayLocation?.coordinate.latitude, first.display.coordinate.latitude)
        XCTAssertEqual(pipeline.latestRaw?.timestamp, epoch)
        XCTAssertEqual(pipeline.quality, .weakSignal)
    }

    func testImpossibleJumpCannotMoveMarkerOrRecordDistance() throws {
        var pipeline = SessionLocationPipeline()
        _ = try accept(&pipeline, fix())
        assertRejected(pipeline.process(fix(150, t: 1), now: epoch.addingTimeInterval(1), precise: true), .jump)
        XCTAssertLessThan(try XCTUnwrap(pipeline.displayLocation).distance(from: fix()), 0.1)
        let recovered = try accept(&pipeline, fix(3, t: 2))
        XCTAssertEqual(recovered.addedDistance, 0)
        XCTAssertTrue(recovered.startsNewSegment)
    }

    func testStationaryJitterDoesNotMoveMarkerOrAccumulateDistance() throws {
        var pipeline = SessionLocationPipeline()
        _ = try accept(&pipeline, fix(speed: 0))
        for second in 1...120 {
            let offset = [1.0, -1.5, 2.5, -2.0, 0.5][second % 5]
            let update = try accept(&pipeline, fix(offset, t: Double(second), speed: 0))
            XCTAssertLessThan(update.display.distance(from: fix()), 0.1)
            XCTAssertNil(update.trackPoint)
            XCTAssertEqual(update.addedDistance, 0)
            XCTAssertEqual(update.raw.timestamp, epoch.addingTimeInterval(Double(second)))
        }
    }

    func testUnknownSpeedJitterDoesNotAccumulateDistance() throws {
        var pipeline = SessionLocationPipeline()
        _ = try accept(&pipeline, fix(speed: -1))
        for second in 1...30 {
            let update = try accept(&pipeline, fix(Double(second % 3) - 1, t: Double(second), speed: -1))
            XCTAssertNil(update.trackPoint)
        }
    }

    func testWalkingRemainsResponsiveAndRecordsRealDistance() throws {
        var pipeline = SessionLocationPipeline()
        var distance = 0.0
        for second in 0...60 {
            let raw = fix(Double(second) * 1.4, t: Double(second))
            let update = try accept(&pipeline, raw)
            XCTAssertLessThan(update.display.distance(from: raw), 0.5)
            distance += update.addedDistance
        }
        XCTAssertEqual(distance, 84, accuracy: 3)
    }

    func testStoppingAndWalkingAgainRespondsOnFirstMovingFix() throws {
        var pipeline = SessionLocationPipeline()
        _ = try accept(&pipeline, fix(speed: 0))
        _ = try accept(&pipeline, fix(1, t: 1, speed: 0))
        let moved = try accept(&pipeline, fix(2, t: 2))
        XCTAssertGreaterThan(moved.display.distance(from: fix()), 1.5)
    }

    func testRealUTurnIsNotSnappedOrRejected() throws {
        var pipeline = SessionLocationPipeline()
        for second in 0...20 {
            let meters = second <= 10 ? Double(second) * 1.4 : Double(20 - second) * 1.4
            let update = try accept(&pipeline, fix(meters, t: Double(second)))
            XCTAssertLessThan(update.display.distance(from: update.raw), 0.5)
        }
    }

    func testStaleFutureAndDuplicateSamplesCannotReplaceFreshPosition() throws {
        var pipeline = SessionLocationPipeline()
        _ = try accept(&pipeline, fix())
        assertRejected(pipeline.process(fix(20, t: -20), now: epoch, precise: true), .stale)
        assertRejected(pipeline.process(fix(20, t: 5), now: epoch, precise: true), .stale)
        assertRejected(pipeline.process(fix(20), now: epoch, precise: true), .outOfOrder)
        assertRejected(pipeline.process(fix(20, t: -1), now: epoch, precise: true), .outOfOrder)
        XCTAssertEqual(pipeline.latestRaw?.timestamp, epoch)
        XCTAssertEqual(pipeline.quality, .tracking)
    }

    func testInvalidCoordinatesAccuracyAndTimestampAreRejected() {
        var pipeline = SessionLocationPipeline()
        for accuracy in [-1.0, 0, .nan, .infinity] {
            assertRejected(pipeline.process(fix(accuracy: accuracy), now: epoch, precise: true), .invalid)
        }
        let invalid = CLLocation(coordinate: .init(latitude: 100, longitude: 0), altitude: 0,
                                 horizontalAccuracy: 5, verticalAccuracy: 5, timestamp: epoch)
        assertRejected(pipeline.process(invalid, now: epoch, precise: true), .invalid)
        XCTAssertNil(pipeline.displayLocation)
    }

    func testLostSignalExpiresWithoutWaitingForAnotherCallback() throws {
        var pipeline = SessionLocationPipeline()
        _ = try accept(&pipeline, fix())
        pipeline.refresh(now: epoch.addingTimeInterval(11), precise: true)
        XCTAssertEqual(pipeline.quality, .stale)
        XCTAssertNil(pipeline.displayLocation)
        let update = try accept(&pipeline, fix(5, t: 12))
        XCTAssertTrue(update.startsNewSegment)
        XCTAssertEqual(update.addedDistance, 0)
    }

    func testRecoveryFromWrongInitialPositionNeedsRepeatedEvidence() throws {
        var pipeline = SessionLocationPipeline()
        _ = try accept(&pipeline, fix(200))
        assertRejected(pipeline.process(fix(0, t: 1), now: epoch.addingTimeInterval(1), precise: true), .jump)
        assertRejected(pipeline.process(fix(1, t: 2), now: epoch.addingTimeInterval(2), precise: true), .jump)
        let update = try accept(&pipeline, fix(2, t: 3))
        XCTAssertTrue(update.startsNewSegment)
        XCTAssertEqual(update.addedDistance, 0)
        XCTAssertLessThan(update.display.distance(from: fix(2)), 0.1)
    }

    func testLongGapDoesNotAddTeleportDistance() throws {
        var pipeline = SessionLocationPipeline()
        _ = try accept(&pipeline, fix())
        assertRejected(pipeline.process(fix(300, t: 60), now: epoch.addingTimeInterval(60), precise: true), .jump)
        assertRejected(pipeline.process(fix(301, t: 61), now: epoch.addingTimeInterval(61), precise: true), .jump)
        let update = try accept(&pipeline, fix(302, t: 62))
        XCTAssertEqual(update.addedDistance, 0)
        XCTAssertTrue(update.startsNewSegment)
    }

    func testReducedAccuracyRemovesPreciseMarkerAndStopsRecording() throws {
        var pipeline = SessionLocationPipeline()
        _ = try accept(&pipeline, fix())
        assertRejected(pipeline.process(fix(1, t: 1), now: epoch.addingTimeInterval(1), precise: false), .reducedAccuracy)
        XCTAssertNil(pipeline.displayLocation)
        XCTAssertNil(pipeline.latestRaw)
        XCTAssertEqual(pipeline.quality, .reducedAccuracy)
        let update = try accept(&pipeline, fix(2, t: 2))
        XCTAssertTrue(update.startsNewSegment)
        XCTAssertEqual(pipeline.quality, .tracking)
    }

    func testWeakButUsableFixShowsUncertaintyWithoutRecording() throws {
        var pipeline = SessionLocationPipeline()
        let update = try accept(&pipeline, fix(accuracy: 22))
        XCTAssertNil(update.trackPoint)
        XCTAssertEqual(update.display.horizontalAccuracy, 22)
        XCTAssertEqual(pipeline.quality, .weakSignal)
    }

    func testDisplayAccuracyIncludesStabilizationOffsetAndRawIsUnchanged() throws {
        var pipeline = SessionLocationPipeline()
        _ = try accept(&pipeline, fix(speed: 0))
        let update = try accept(&pipeline, fix(2, t: 1, speed: 0))
        XCTAssertEqual(update.raw.horizontalAccuracy, 5)
        XCTAssertGreaterThan(update.display.horizontalAccuracy, 6.5)
        XCTAssertGreaterThan(update.raw.distance(from: update.display), 1.5)
    }

    func testResetStartsNewRouteWithoutConnectingPreviousSession() throws {
        var pipeline = SessionLocationPipeline()
        _ = try accept(&pipeline, fix())
        pipeline.reset()
        let update = try accept(&pipeline, fix(500, t: 1))
        XCTAssertEqual(update.addedDistance, 0)
        XCTAssertTrue(update.startsNewSegment)
    }

    func testSlowStationaryDriftDoesNotResetAnchorBecauseDisplayAccuracyGrows() throws {
        var pipeline = SessionLocationPipeline()
        _ = try accept(&pipeline, fix(speed: 0))
        for second in 1...14 {
            let update = try accept(&pipeline, fix(Double(second) * 0.5, t: Double(second), speed: 0))
            XCTAssertLessThan(update.display.distance(from: fix()), 0.1)
            XCTAssertNil(update.trackPoint)
        }
    }

    func testActualAccuracyImprovementCanCorrectInitialPosition() throws {
        var pipeline = SessionLocationPipeline()
        _ = try accept(&pipeline, fix(4, accuracy: 15, speed: 0))
        let update = try accept(&pipeline, fix(0, t: 1, accuracy: 3, speed: 0))
        XCTAssertLessThan(update.display.distance(from: fix()), 0.1)
    }

    func testAlternatingOutliersCannotConfirmRecovery() throws {
        var pipeline = SessionLocationPipeline()
        _ = try accept(&pipeline, fix())
        for second in 1...8 {
            let point = fix(second.isMultiple(of: 2) ? 150 : -150, t: Double(second))
            assertRejected(pipeline.process(point, now: point.timestamp, precise: true), .jump)
        }
        XCTAssertLessThan(try XCTUnwrap(pipeline.displayLocation).distance(from: fix()), 0.1)
    }

    func testWeakAccuracyIntervalBreaksRecordedDistance() throws {
        var pipeline = SessionLocationPipeline()
        _ = try accept(&pipeline, fix())
        let weak = try accept(&pipeline, fix(5, t: 5, accuracy: 22))
        XCTAssertNil(weak.trackPoint)
        let recovered = try accept(&pipeline, fix(10, t: 10))
        XCTAssertEqual(recovered.addedDistance, 0)
        XCTAssertTrue(recovered.startsNewSegment)
    }

    func testSlowWalkingStillRecordsProgress() throws {
        var pipeline = SessionLocationPipeline()
        var distance = 0.0
        for second in 0...60 {
            distance += try accept(&pipeline, fix(Double(second) * 0.3, t: Double(second), speed: 0.3)).addedDistance
        }
        XCTAssertEqual(distance, 18, accuracy: 3)
    }

    func testProviderErrorWithdrawsTrustAndBreaksTheRecording() throws {
        var pipeline = SessionLocationPipeline()
        _ = try accept(&pipeline, fix())
        pipeline.markUnavailable()
        XCTAssertEqual(pipeline.quality, .weakSignal)
        let recovered = try accept(&pipeline, fix(5, t: 3))
        XCTAssertTrue(recovered.startsNewSegment)
        XCTAssertEqual(recovered.addedDistance, 0)
    }
}
