import XCTest
@testable import WolfGrid

final class FieldConnectionTests: XCTestCase {
    func testFarmOpeningDeadlineDoesNotWaitForCoalescedRequest() async {
        let request = Task {
            try await Task.sleep(for: .seconds(10))
            return "remote map"
        }
        defer { request.cancel() }
        let clock = ContinuousClock()
        let start = clock.now
        do {
            _ = try await FieldConnection.within(.milliseconds(75)) { try await request.value }
            XCTFail("A stalled map request should time out")
        } catch {
            XCTAssertEqual((error as? URLError)?.code, .timedOut)
            let elapsed = start.duration(to: clock.now)
            print("FIELD_SPEED opening_test_deadline=\(elapsed)")
            XCTAssertLessThan(elapsed, .seconds(1))
            XCTAssertFalse(request.isCancelled, "Another caller can still use the shared request")
        }
    }

    @MainActor
    func testSlowSessionRoundLookupCanUseSavedRound() async throws {
        let cached = try farm(round: 3)
        let remote = try farm(round: 4)
        let clock = ContinuousClock()
        let start = clock.now
        let resolved = try await FarmDetailViewModel.resolveFarmForSession(cached: cached) {
            try await Task.sleep(for: .seconds(10))
            return remote
        }
        let elapsed = start.duration(to: clock.now)
        print("FIELD_SPEED session_round_fallback=\(elapsed)")
        XCTAssertEqual(resolved?.activeCycleNumber, 3)
        XCTAssertLessThan(elapsed, .seconds(2))
    }

    @MainActor
    func testResponsiveServerReturnsCurrentRound() async throws {
        let cached = try farm(round: 3)
        let remote = try farm(round: 4)
        let resolved = try await FarmDetailViewModel.resolveFarmForSession(cached: cached) { remote }
        XCTAssertEqual(resolved?.activeCycleNumber, 4)
    }

    @MainActor
    func testAuthorizationFailureDoesNotUseSavedRound() async throws {
        let cached = try farm(round: 3)
        do {
            _ = try await FarmDetailViewModel.resolveFarmForSession(cached: cached) {
                throw URLError(.userAuthenticationRequired)
            }
            XCTFail("An authorization failure should not use cached data")
        } catch {
            XCTAssertEqual((error as? URLError)?.code, .userAuthenticationRequired)
        }
    }

    private func farm(round: Int) throws -> Farm {
        let data = try JSONSerialization.data(withJSONObject: [
            "id": UUID().uuidString, "owner_id": UUID().uuidString, "name": "Cached Farm",
            "start_date": 0, "end_date": 100, "frequency": 1, "created_at": 0,
            "active_cycle_number": round
        ])
        return try JSONDecoder().decode(Farm.self, from: data)
    }
}
