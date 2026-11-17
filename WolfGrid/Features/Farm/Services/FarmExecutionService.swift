import Foundation

actor FarmExecutionService {
    static let shared = FarmExecutionService()

    private let farmService = FarmService.shared
    private let touchService = FarmTouchService.shared

    private init() {}

    func executionContext(for touch: FarmTouch) async throws -> FarmExecutionContext? {
        guard let campaignId = touch.campaignId else {
            return nil
        }

        let farm: Farm?
        if let cached = await FarmOfflineRepository.shared.getCachedFarm(id: touch.farmId) {
            farm = cached
        } else {
            farm = try await FieldConnection.within(FieldConnection.roundLookupBudget) { [farmService] in
                try await farmService.fetchFarm(id: touch.farmId, refreshCount: false)
            }
        }
        guard let farm else { return nil }

        // A selected plan already carries its round. Only legacy plans may
        // need to look up that one touch again.
        var savedCycle = touch.cycleNumber
        if savedCycle == nil {
            savedCycle = await FarmOfflineRepository.shared.getCachedTouch(id: touch.id)?.cycleNumber
            if savedCycle == nil, NetworkMonitor.shared.isOnline {
                do {
                    savedCycle = try await FieldConnection.within(FieldConnection.roundLookupBudget) { [touchService] in
                        try await touchService.fetchTouch(id: touch.id)?.cycleNumber
                    }
                } catch where FieldConnection.allowsCachedRound(after: error) {
                    // Legacy touches without a saved round keep the existing round-one default.
                }
            }
        }
        let cycleNumber = max(1, savedCycle ?? 1)

        return FarmExecutionContext(
            farmId: farm.id,
            farmName: farm.name,
            touchId: touch.id,
            touchTitle: touch.title,
            touchDate: touch.date,
            touchType: touch.type,
            campaignId: campaignId,
            cycleNumber: cycleNumber,
            cycleName: "Round \(cycleNumber)"
        )
    }

    func completeExecution(
        context: FarmExecutionContext,
        sessionId: UUID,
        userId: UUID,
        completedAt: Date,
        metrics: [String: AnyCodable]
    ) async throws {
        _ = try await touchService.markExecuted(
            touchId: context.touchId,
            cycleNumber: context.cycleNumber,
            sessionId: sessionId,
            completedByUserId: userId,
            completedAt: completedAt,
            metrics: metrics
        )
    }

    func refreshCycleResults(for farmId: UUID) async throws {
        _ = farmId
    }
}
