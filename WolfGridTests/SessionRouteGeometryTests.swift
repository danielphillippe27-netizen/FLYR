import CoreLocation
import XCTest
import GRDB
@testable import WolfGrid

final class SessionRouteGeometryTests: XCTestCase {
    func testDatabaseWorkerPersistsLongRouteWithGapsAndMatchingProgress() async throws {
        let queue = try DatabaseQueue()
        try OfflineMigrations.migrator().migrate(queue)
        let repository = SessionRepository(dbQueue: queue)
        let id = UUID(), campaign = UUID(), started = Date()
        let payload = OfflineSessionPayload(id: id.uuidString, userId: UUID().uuidString, campaignId: campaign.uuidString,
            targetBuildings: ["roof"], autoCompleteEnabled: true, thresholdMeters: 15, dwellSeconds: 5,
            notes: nil, workspaceId: nil, goalType: "knocks", goalAmount: 10, sessionMode: "door_knocking",
            routeAssignmentId: nil, farmExecutionContext: nil, startedAt: OfflineDateCodec.string(from: started))
        await repository.createLocalSession(id: id, remoteId: nil, campaignId: campaign, mode: .doorKnocking,
            startedAt: started, createdOffline: true, payload: payload)
        let path = (0..<10_000).map { CLLocationCoordinate2D(latitude: 43.9 + Double($0) * 0.000001, longitude: -78.8) }
        for index in 0..<6 {
            await repository.appendAcceptedPoint(sessionId: id, location: CLLocation(coordinate: path[index], altitude: 0,
                horizontalAccuracy: 3, verticalAccuracy: -1, timestamp: started.addingTimeInterval(Double(index))))
        }
        await repository.updateSessionProgress(id: id, distanceMeters: 1200, pathGeoJSON: nil,
            pathGeoJSONNormalized: nil, completedCount: 4, doorsHit: 4, activeSeconds: 3600,
            pathCoordinates: path, segmentBreaks: [10, 5000])
        let snapshot = await repository.getActiveSession()
        let restored = try XCTUnwrap(snapshot)
        let route = try XCTUnwrap(SessionRouteGeometry.decode(restored.pathGeoJSON))
        XCTAssertEqual(route.coordinates.count, path.count)
        XCTAssertEqual(route.breaks, [10, 5000])
        XCTAssertEqual(route.coordinates.last?.latitude, path.last?.latitude)
        XCTAssertEqual(restored.distanceMeters, 1200)
        XCTAssertEqual(restored.doorsHit, 4)
        XCTAssertEqual(restored.activeSeconds, 3600)
        XCTAssertEqual(restored.points.count, 6, "Progress snapshots must retain the durable accepted-point journal")
        // Existing callers that supply an encoded route must keep working too.
        let legacy = SessionRouteGeometry.encode(Array(path.prefix(6)), breaks: [2])
        await repository.updateSessionProgress(id: id, distanceMeters: 10, pathGeoJSON: legacy, pathGeoJSONNormalized: nil)
        let legacySnapshot = await repository.getActiveSession()
        XCTAssertEqual(legacySnapshot?.pathGeoJSON, legacy)
    }

    private let coordinates = (0..<6).map {
        CLLocationCoordinate2D(latitude: 43.9 + Double($0) * 0.001, longitude: -78.8)
    }

    func testRouteGapsSurviveSaveAndRestore() throws {
        let json = SessionRouteGeometry.encode(coordinates, breaks: [2, 4])
        let restored = try XCTUnwrap(SessionRouteGeometry.decode(json))
        XCTAssertEqual(restored.coordinates.count, 6)
        XCTAssertEqual(restored.breaks, [2, 4])
        let segments = SessionRouteGeometry.segments(restored.coordinates, breaks: restored.breaks)
        XCTAssertEqual(segments.map(\.count), [2, 2, 2])
        XCTAssertEqual(segments[1][0].latitude, coordinates[2].latitude)
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any])
        XCTAssertEqual(object["type"] as? String, "LineString")
    }

    func testOlderSessionsRemainReadable() throws {
        let restored = try XCTUnwrap(SessionRouteGeometry.decode("""
        {"type":"LineString","coordinates":[[-78.8,43.9],[-78.8,43.91]]}
        """))
        XCTAssertTrue(restored.breaks.isEmpty)
        XCTAssertEqual(SessionRouteGeometry.segments(restored.coordinates, breaks: restored.breaks).count, 1)
    }

    func testInvalidBreakIndicesCannotCrashOrInventSegments() throws {
        let json = SessionRouteGeometry.encode(coordinates, breaks: [-1, 0, 2, 6, 999])
        let restored = try XCTUnwrap(SessionRouteGeometry.decode(json))
        XCTAssertEqual(restored.breaks, [2])
        XCTAssertEqual(SessionRouteGeometry.segments(coordinates, breaks: [-1, 0, 2, 6, 999]).map(\.count), [2, 4])
    }

    func testMalformedCoordinatesDoNotShiftGapIndices() {
        XCTAssertNil(SessionRouteGeometry.decode("""
        {"type":"LineString","coordinates":[[-78.8,43.9],[1],[-78.8,43.91]],"segmentBreakIndices":[2]}
        """))
    }

    func testEmptyRouteRoundTrips() throws {
        let decoded = try XCTUnwrap(SessionRouteGeometry.decode(SessionRouteGeometry.encode([], breaks: [])))
        XCTAssertTrue(decoded.coordinates.isEmpty)
        XCTAssertTrue(SessionRouteGeometry.segments([], breaks: []).isEmpty)
    }
}
