import Foundation
import Supabase

actor FarmCycleService {
    static let shared = FarmCycleService()

    private let farmService = FarmService.shared
    private let touchService = FarmTouchService.shared

    private init() {}

    func fetchRounds(farmId: UUID) async throws -> [FarmRoundRecord] {
        try await SupabaseManager.shared.client.from("farm_cycles").select()
            .eq("farm_id", value: farmId.uuidString).order("cycle_number", ascending: false).execute().value
    }

    func changeRound(farmId: UUID, expected: Int, undo: Bool) async throws {
        guard await NetworkMonitor.shared.isOnline else {
            throw NSError(domain: "FarmRound", code: 1, userInfo: [NSLocalizedDescriptionKey: "Connect to the internet before changing rounds."])
        }
        if try await FarmOfflineRepository.shared.hasPendingRoundChanges(farmId: farmId) {
            throw NSError(domain: "FarmRound", code: 2, userInfo: [NSLocalizedDescriptionKey: "Sync this Farm’s pending changes before changing rounds."])
        }
        var params: [String: AnyCodable] = ["p_farm_id": AnyCodable(farmId.uuidString), "p_expected_cycle": AnyCodable(expected)]
        if !undo {
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.dateFormat = "yyyy-MM-dd"
            params["p_started_on"] = AnyCodable(formatter.string(from: Date()))
        }
        try await SupabaseManager.shared.client.rpc(undo ? "undo_farm_round" : "advance_farm_cycle", params: params).execute()
    }

    func fetchCycles(farmId: UUID) async throws -> [FarmCycle] {
        guard let farm = try await farmService.fetchFarm(id: farmId) else {
            return []
        }

        let touches = try await touchService.fetchTouches(farmId: farmId)
        return buildCycles(farm: farm, touches: touches)
    }

    func calculateCycles(farm: Farm) async throws -> [FarmCycle] {
        let touches = try await touchService.fetchTouches(farmId: farm.id)
        return buildCycles(farm: farm, touches: touches)
    }

    func updateCycleResults(cycleId: String, results: [String: AnyCodable]) async throws -> FarmCycle {
        let components = cycleId.components(separatedBy: "-cycle-")
        guard components.count == 2,
              let farmId = UUID(uuidString: components[0]) else {
            throw NSError(domain: "FarmCycleService", code: -1, userInfo: [NSLocalizedDescriptionKey: "Invalid cycle id"])
        }

        let cycles = try await fetchCycles(farmId: farmId)
        guard let cycle = cycles.first(where: { $0.id == cycleId }) else {
            throw NSError(domain: "FarmCycleService", code: -1, userInfo: [NSLocalizedDescriptionKey: "Cycle not found"])
        }

        return FarmCycle(
            farmId: cycle.farmId,
            cycleNumber: cycle.cycleNumber,
            startDate: cycle.startDate,
            endDate: cycle.endDate,
            touchCount: cycle.touchCount,
            completedTouchCount: cycle.completedTouchCount,
            results: results
        )
    }

    func deleteCycle(id: String) async throws {
        _ = id
    }

    private func buildCycles(farm: Farm, touches: [FarmTouch]) -> [FarmCycle] {
        FarmCycleResolver.buildCycles(farm: farm, touches: touches)
    }
}

struct FarmRoundRecord: Decodable, Identifiable {
    let cycle_number: Int
    let started_on: String?
    let ends_on: String?
    let closed_at: String?
    var id: Int { cycle_number }
}
