import XCTest
@testable import WolfGrid

@MainActor
final class FarmListLoadingTests: XCTestCase {
    private func farm(user: UUID) throws -> Farm {
        let data = try JSONSerialization.data(withJSONObject: [
            "id": UUID().uuidString, "owner_id": user.uuidString, "name": "Cached Farm",
            "start_date": 0, "end_date": 100, "frequency": 1, "created_at": 0])
        return try JSONDecoder().decode(Farm.self, from: data)
    }

    func testSavedActiveCycleSurvivesDatabaseAndOfflineRoundTrip() throws {
        let data = try JSONSerialization.data(withJSONObject: [
            "id": UUID().uuidString, "owner_id": UUID().uuidString, "name": "Farm",
            "start_date": "2026-09-01", "end_date": "2027-09-01", "frequency": 1,
            "created_at": "2026-09-01T00:00:00Z", "active_cycle_number": 2])
        let decoded = try JSONDecoder().decode(FarmDBRow.self, from: data).toFarm()
        let reopened = try JSONDecoder().decode(Farm.self, from: JSONEncoder().encode(decoded))
        XCTAssertEqual(reopened.activeCycleNumber, 2)
        XCTAssertEqual(FarmCycleResolver.activeCycleNumber(for: reopened), 2)
    }

    func testLegacyCachedFarmDoesNotInventAnotherCycle() throws {
        let legacy = try farm(user: UUID())
        XCTAssertNil(legacy.activeCycleNumber)
        XCTAssertEqual(FarmCycleResolver.activeCycleNumber(for: legacy), 1)
    }

    func testMissingViewRoundLoadsSavedRoundAndCachesIt() async throws {
        let legacy = try farm(user: UUID())
        let resolved = try await FarmService.resolveSavedRounds([legacy]) { ids in
            XCTAssertEqual(ids, [legacy.id])
            return [FarmService.SavedRound(id: legacy.id, active_cycle_number: 3)]
        }
        XCTAssertEqual(resolved.first?.activeCycleNumber, 3)
        let reopened = try JSONDecoder().decode(Farm.self, from: JSONEncoder().encode(resolved[0]))
        XCTAssertEqual(reopened.activeCycleNumber, 3)
    }

    func testViewWithSavedRoundDoesNotNeedFallbackRequest() async throws {
        var current = try farm(user: UUID())
        current.activeCycleNumber = 2
        let resolved = try await FarmService.resolveSavedRounds([current]) { _ in
            XCTFail("A view that includes the saved round needs no fallback request")
            return []
        }
        XCTAssertEqual(resolved.first?.activeCycleNumber, 2)
    }

    func testMissingRoundDoesNotUseAnotherFarmsRoundOrInventOne() async throws {
        let legacy = try farm(user: UUID())
        let resolved = try await FarmService.resolveSavedRounds([legacy]) { _ in
            [FarmService.SavedRound(id: UUID(), active_cycle_number: 4),
             FarmService.SavedRound(id: legacy.id, active_cycle_number: 0)]
        }
        XCTAssertNil(resolved.first?.activeCycleNumber)
    }

    func testRoundLookupFailureIsPropagated() async throws {
        let legacy = try farm(user: UUID())
        do {
            _ = try await FarmService.resolveSavedRounds([legacy]) { _ in
                throw URLError(.notConnectedToInternet)
            }
            XCTFail("An unavailable round must not silently become round 1")
        } catch {
            XCTAssertEqual((error as? URLError)?.code, .notConnectedToInternet)
        }
    }

    func testCachedListSurvivesRemoteFailure() async throws {
        let user = UUID(), cached = try farm(user: UUID())
        let model = FarmViewModel(cachedLoader: { _, _ in [cached] },
            remoteLoader: { _ in throw URLError(.notConnectedToInternet) },
            countLoader: { $0 }, workspaceProvider: { nil })
        await model.loadFarms(userId: user)
        XCTAssertEqual(model.farms.map(\.id), [cached.id])
        XCTAssertFalse(model.isLoading)
        XCTAssertNil(model.errorMessage)
    }

    func testScopeSwitchDoesNotKeepAnotherUsersCachedFarms() async throws {
        let firstUser = UUID(), otherUser = UUID()
        let cached = try farm(user: firstUser)
        let model = FarmViewModel(cachedLoader: { user, _ in user == firstUser ? [cached] : [] },
            remoteLoader: { _ in throw URLError(.notConnectedToInternet) },
            countLoader: { $0 }, workspaceProvider: { nil })
        await model.loadFarms(userId: firstUser)
        XCTAssertEqual(model.farms.count, 1)
        await model.loadFarms(userId: otherUser)
        XCTAssertTrue(model.farms.isEmpty)
        XCTAssertNotNil(model.errorMessage)
    }

    func testFreshListReturnsBeforeCountRefreshCompletes() async throws {
        let user = UUID(), fresh = try farm(user: UUID())
        var finishCount: CheckedContinuation<Farm, Never>?
        let countStarted = expectation(description: "Count refresh starts separately")
        let model = FarmViewModel(cachedLoader: { _, _ in [] }, remoteLoader: { _ in [fresh] },
            countLoader: { farm in
                await withCheckedContinuation { continuation in
                    finishCount = continuation
                    countStarted.fulfill()
                }
            }, workspaceProvider: { nil })
        await model.loadFarms(userId: user)
        XCTAssertEqual(model.farms.map(\.id), [fresh.id])
        XCTAssertFalse(model.isLoading)
        await fulfillment(of: [countStarted], timeout: 2)
        finishCount?.resume(returning: fresh)
    }
}
