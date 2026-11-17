import SwiftUI
import Combine

@MainActor
final class FarmDetailViewModel: ObservableObject {
    @Published var farm: Farm?
    @Published var touches: [FarmTouch] = []
    @Published var cycles: [FarmCycle] = []
    @Published var leads: [FarmLead] = []
    @Published var sessions: [SessionRecord] = []
    @Published var fieldLeads: [FieldLead] = []
    @Published var activityLoadFailed = false
    @Published var leadsLoadFailed = false
    var totalLeadCount: Int { Set(leads.map(\.id)).union(fieldLeads.map(\.id)).count }
    var conversationCount: Int { TerritoryActivityMetrics.conversations(in: sessions) }

    @Published var touchesLoadFailed = false
    @Published var visitedHomeCount: Int?
    @Published var homeVisitCount: Int?
    @Published var homeVisitCountIsMinimum = false
    @Published var addressesLoadFailed = false
    @Published var addresses: [FarmAddressSummary] = []
    @Published var linkedCampaignId: UUID?
    @Published var isLoadingAddresses = false
    @Published var addressesHaveMore = false
    private var addressesLoaded = false
    @Published var upcomingTouches: [FarmTouch] = []
    @Published var recommendations: [FarmRecommendation] = []
    
    @Published var isLoading = false
    @Published private(set) var isLoadingFarmArea = true
    @Published private(set) var isLoadingRoundProgress = true
    @Published var errorMessage: String?
    
    private let farmService = FarmService.shared
    private let touchService = FarmTouchService.shared
    private let leadService = FarmLeadService.shared
    
    let farmId: UUID
    
    init(farmId: UUID) {
        self.farmId = farmId
    }
    
    // MARK: - Load Farm Data
    
    func loadFarmData() async {
        guard !isLoading else { return }
        let trace = PerfTrace.begin("farm_open", "load_details", fields: ["farm": farmId.uuidString])
        isLoading = true
        isLoadingFarmArea = farm == nil || primaryCampaignIdForMap == nil
        isLoadingRoundProgress = true
        errorMessage = nil
        defer {
            isLoading = false
            isLoadingFarmArea = false
            isLoadingRoundProgress = false
        }

        async let cachedFarm = FarmOfflineRepository.shared.getCachedFarm(id: farmId)
        async let cachedLink = farmService.cachedLinkedCampaignId(farmId: farmId)
        if let savedFarm = await cachedFarm { farm = savedFarm }
        if let campaign = await cachedLink { linkedCampaignId = campaign }
        let firstReady = farm != nil && primaryCampaignIdForMap != nil
        let cachedCycle = farm?.activeCycleNumber
        let cachedCampaign = primaryCampaignIdForMap
        if firstReady {
            isLoadingFarmArea = false
            trace.end(status: "cache_ready")
        }

        async let farmTask: Void = loadFarm()
        async let linkedCampaignTask: Void = loadLinkedCampaign()
        async let touchesTask: Void = loadTouches()
        async let leadsTask: Void = loadLeads()
        async let activityTask: Void = loadActivity()

        if let cachedCycle, let cachedCampaign {
            await loadCachedRoundProgress(cycle: cachedCycle, campaign: cachedCampaign)
        }
        _ = await (farmTask, linkedCampaignTask)
        isLoadingFarmArea = false
        if !firstReady { trace.end(status: farm == nil ? "unavailable" : "ready") }
        guard farm != nil, !Task.isCancelled else { return }
        let shouldReloadProgress = farm?.activeCycleNumber != cachedCycle || primaryCampaignIdForMap != cachedCampaign
        async let visitsTask: Void = loadVisitedHomes(reloadCache: shouldReloadProgress)
        async let countTask: Void = refreshHomeCount()
        _ = await (touchesTask, leadsTask, visitsTask, countTask, activityTask)

        recalculateCycles()
        calculateUpcomingTouches()
        generateRecommendations()
    }

    private func loadFarm() async {
        do {
            if let loaded = try await FieldConnection.within(operation: { [farmId, farmService] in
                try await farmService.fetchFarm(id: farmId, refreshCount: false)
            }) {
                farm = loaded
            } else if farm == nil {
                errorMessage = "This farm isn’t saved on this device. Reconnect and try again."
            }
        } catch {
            if farm == nil && !Task.isCancelled {
                errorMessage = "Failed to load farm: \(error.localizedDescription)"
            }
        }
    }

    private func refreshHomeCount() async {
        guard let farm, NetworkMonitor.shared.isOnline,
              let refreshed = try? await FieldConnection.within(operation: { [farmService] in
                  await farmService.farmWithCurrentHomeCount(farm)
              }), self.farm?.activeCycleNumber == refreshed.activeCycleNumber else { return }
        self.farm?.addressCount = refreshed.addressCount
    }

    private func loadTouches() async {
        do {
            let saved = await FarmOfflineRepository.shared.getCachedTouches(farmId: farmId)
            if touches.isEmpty { touches = saved }
            let fresh = try await FieldConnection.within { [farmId, touchService] in
                try await touchService.fetchTouches(farmId: farmId)
            }
            let pending = await FarmOfflineRepository.shared.getCachedTouches(farmId: farmId, dirtyOnly: true)
            let pendingIds = Set(pending.map(\.id))
            touches = fresh.filter { !pendingIds.contains($0.id) } + pending
            touchesLoadFailed = false
        } catch {
            touchesLoadFailed = true
            print("❌ [FarmDetailViewModel] Error loading touches: \(error)")
        }
    }
    
    private func loadLeads() async {
        do {
            if leads.isEmpty { leads = await FarmOfflineRepository.shared.getCachedLeads(farmId: farmId) }
            leads = try await FieldConnection.within { [farmId, leadService] in
                try await leadService.fetchLeads(farmId: farmId)
            }
            leadsLoadFailed = false
        } catch {
            leadsLoadFailed = true
            print("❌ [FarmDetailViewModel] Error loading leads: \(error)")
        }
    }

    private func loadActivity() async {
        guard NetworkMonitor.shared.isOnline else {
            activityLoadFailed = sessions.isEmpty
            return
        }
        do {
            let records = try await FieldConnection.within { [farmId] in
                try await SessionsAPI.shared.fetchSessionsForFarm(farmId: farmId)
            }
            guard let userId = AuthManager.shared.user?.id else {
                throw NSError(domain: "FarmDetailViewModel", code: 1, userInfo: [NSLocalizedDescriptionKey: "Not signed in"])
            }
            async let direct = FieldConnection.within { [farmId] in
                try await FieldLeadsService.shared.fetchLeadsForFarm(userId: userId, farmId: farmId)
            }
            async let sessionLeads = FieldConnection.within {
                try await withThrowingTaskGroup(of: [FieldLead].self) { group in
                    var pending = records.filter { $0.id != nil }.makeIterator()
                    for _ in 0..<4 {
                        if let session = pending.next(), let id = session.id {
                            group.addTask {
                                try await FieldLeadsService.shared.fetchLeads(userId: session.user_id, sessionId: id)
                            }
                        }
                    }
                    var result: [FieldLead] = []
                    while let batch = try await group.next() {
                        result.append(contentsOf: batch)
                        if let session = pending.next(), let id = session.id {
                            group.addTask {
                                try await FieldLeadsService.shared.fetchLeads(userId: session.user_id, sessionId: id)
                            }
                        }
                    }
                    return result
                }
            }
            let captured = try await direct + sessionLeads
            sessions = records
            fieldLeads = Array(Dictionary(captured.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first }).values)
            activityLoadFailed = false
        } catch {
            activityLoadFailed = true
            print("❌ [FarmDetailViewModel] Error loading farm activity: \(error)")
        }
    }

    private func loadCachedRoundProgress(cycle: Int, campaign: UUID) async {
        let cached = try? await CampaignRepository.shared.roundStatuses(
            campaignId: campaign, cycle: cycle, requireSnapshot: true
        )
        guard farm?.activeCycleNumber == cycle, primaryCampaignIdForMap == campaign else { return }
        visitedHomeCount = cached?.values.filter { $0.status.countsAsSessionDoor }.count
    }

    private func loadVisitedHomes(reloadCache: Bool) async {
        defer { isLoadingRoundProgress = false }
        guard let cycle = farm?.activeCycleNumber, let campaign = primaryCampaignIdForMap else {
            visitedHomeCount = nil
            return
        }
        if reloadCache {
            visitedHomeCount = nil
            await loadCachedRoundProgress(cycle: cycle, campaign: campaign)
        }
        guard NetworkMonitor.shared.isOnline else { return }
        async let rows = FieldConnection.within {
            try await VisitsAPI.shared.fetchStatuses(campaignId: campaign, farmCycleNumber: cycle)
        }
        async let progress = FieldConnection.within { [farmId, farmService] in
            try await farmService.fetchVisitedHomeCount(farmId: farmId)
        }
        if let roundRows = try? await rows, farm?.activeCycleNumber == cycle {
            visitedHomeCount = roundRows.values.filter { $0.status.countsAsSessionDoor }.count
        }
        if let totals = try? await progress {
            homeVisitCount = totals.visits
            homeVisitCountIsMinimum = totals.minimum
        }
    }

    private func loadLinkedCampaign() async {
        let trace = PerfTrace.begin("farm_open", "linked_campaign", fields: ["farm": farmId.uuidString])
        do {
            linkedCampaignId = try await FieldConnection.within { [farmId, farmService] in
                await farmService.linkedCampaignId(farmId: farmId)
            }
            trace.end(status: linkedCampaignId == nil ? "unavailable" : "ready")
        } catch {
            trace.end(status: linkedCampaignId == nil ? "unavailable" : "cache")
        }
    }

    func loadAddresses(reset: Bool = false) async {
        guard !isLoadingAddresses, reset || !addressesLoaded || addressesHaveMore else { return }
        isLoadingAddresses = true
        let trace = PerfTrace.begin("farm_open", "address_page", fields: ["farm": farmId.uuidString, "offset": reset ? 0 : addresses.count])
        defer { isLoadingAddresses = false }
        do {
            let page = try await farmService.fetchAddressSummaryPage(
                farmId: farmId, offset: reset ? 0 : addresses.count
            )
            if reset { addresses = page.addresses } else { addresses.append(contentsOf: page.addresses) }
            addressesHaveMore = page.hasMore
            addressesLoaded = true
            addressesLoadFailed = false
            trace.end(status: "ready", fields: ["count": page.addresses.count, "hasMore": page.hasMore])
        } catch {
            trace.end(status: "error")
            addressesLoadFailed = true
            print("⚠️ [FarmDetailViewModel] Error loading address page: \(error)")
        }
    }

    // MARK: - Calculate Upcoming Touches
    
    private func calculateUpcomingTouches() {
        let now = Date()
        upcomingTouches = touches
            .filter { !$0.completed && $0.date >= now }
            .sorted { $0.date < $1.date }
            .prefix(5)
            .map { $0 }
    }
    
    // MARK: - Generate Recommendations
    
    private func generateRecommendations() {
        var recs: [FarmRecommendation] = []
        
        // Analyze touch completion rate
        let totalTouches = touches.count
        let completedTouches = touches.filter { $0.completed }.count
        let completionRate = totalTouches > 0 ? Double(completedTouches) / Double(totalTouches) : 0.0
        
        if completionRate < 0.5 {
            recs.append(FarmRecommendation(
                title: "Low Completion Rate",
                detail: "Only \(Int(completionRate * 100))% of touches are completed. Consider adjusting your schedule or frequency."
            ))
        }
        
        // Analyze touch types
        let touchTypeCounts = Dictionary(grouping: touches, by: { $0.type })
        let flyerCount = touchTypeCounts[.flyer]?.count ?? 0
        let doorKnockCount = touchTypeCounts[.doorKnock]?.count ?? 0
        
        if flyerCount > doorKnockCount * 3 {
            recs.append(FarmRecommendation(
                title: "Balance Touch Types",
                detail: "You have many more flyers than door knocks. Consider adding more personal touches for better engagement."
            ))
        }
        
        // Analyze leads
        if leads.isEmpty && touches.count > 5 {
            recs.append(FarmRecommendation(
                title: "No Leads Yet",
                detail: "You have \(touches.count) touches but no leads. Consider adding QR codes or door knock conversations."
            ))
        }
        
        recommendations = recs
    }
    
    // MARK: - Refresh Analytics
    
    func refreshAnalytics() async {
        await loadTouches()
        await loadLeads()
        recalculateCycles()
        calculateUpcomingTouches()
        generateRecommendations()
    }

    private func recalculateCycles() {
        guard let farm else {
            cycles = []
            return
        }
        cycles = FarmCycleResolver.buildCycles(farm: farm, touches: touches)
    }

    private func resolvedTouches() -> [FarmCycleResolver.ResolvedTouch] {
        guard let farm else { return [] }
        return FarmCycleResolver.resolveTouches(
            touches,
            touchesPerInterval: max(1, farm.touchesPerInterval ?? farm.frequency)
        )
    }

    private func touches(for cycle: FarmCycle) -> [FarmTouch] {
        resolvedTouches()
            .filter { $0.cycleNumber == cycle.cycleNumber }
            .map(\.touch)
    }

    func preferredCampaignId(for cycle: FarmCycle, fallback: UUID?) -> UUID? {
        let cycleTouchCampaignIds = touches(for: cycle).compactMap(\.campaignId)
        let touchCounts = Dictionary(grouping: cycleTouchCampaignIds, by: { $0 })
            .mapValues(\.count)

        if let cycleCampaignId = touchCounts.max(by: { lhs, rhs in
            if lhs.value == rhs.value {
                return lhs.key.uuidString.localizedStandardCompare(rhs.key.uuidString) == .orderedAscending
            }
            return lhs.value < rhs.value
        })?.key {
            return cycleCampaignId
        }

        return fallback
    }

    private func preferredTouchType(for cycleTouches: [FarmTouch], campaignId: UUID) -> FarmTouchType {
        if let match = cycleTouches.first(where: { $0.campaignId == campaignId }) {
            return match.type
        }
        if let match = cycleTouches.first(where: { $0.campaignId == nil }) {
            return match.type
        }
        if let match = touches.first(where: { $0.campaignId == campaignId }) {
            return match.type
        }
        return cycleTouches.first?.type ?? .flyer
    }

    private func preferredTouchDate(for cycle: FarmCycle) -> Date {
        let now = Date()
        if now < cycle.startDate { return cycle.startDate }
        if now > cycle.endDate { return cycle.endDate }
        return now
    }

    private func nextOrderIndex(for cycleTouches: [FarmTouch]) -> Int {
        if let maxOrderIndex = cycleTouches.compactMap(\.orderIndex).max() {
            return maxOrderIndex + 1
        }
        return cycleTouches.count
    }

    private func replaceOrAppendTouch(_ touch: FarmTouch) {
        if let index = touches.firstIndex(where: { $0.id == touch.id }) {
            touches[index] = touch
        } else {
            touches.append(touch)
        }
        calculateUpcomingTouches()
        recalculateCycles()
        generateRecommendations()
    }

    private func actionTitle(for type: FarmTouchType) -> String {
        switch type {
        case .flyer:
            return "Flyer Run"
        case .doorKnock:
            return "Door Knock"
        case .event:
            return "Community Event"
        case .newsletter:
            return "Homeowner Check-In"
        case .ad:
            return "Social Ad Campaign"
        case .custom:
            return "Pop-By"
        }
    }

    private func displayTitle(for touch: FarmTouch) -> String {
        let trimmed = touch.title.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty
            || trimmed.localizedCaseInsensitiveContains("cycle")
            || touch.type == .custom {
            return actionTitle(for: touch.type)
        }
        return trimmed
    }

    private func executionContext(for touch: FarmTouch, farm: Farm, cycle: FarmCycle, campaignId: UUID) -> FarmExecutionContext {
        FarmExecutionContext(
            farmId: farm.id,
            farmName: farm.name,
            touchId: touch.id,
            touchTitle: displayTitle(for: touch),
            touchDate: touch.date,
            touchType: touch.type,
            campaignId: touch.campaignId ?? campaignId,
            cycleNumber: cycle.cycleNumber,
            cycleName: nil
        )
    }

    func executionContext(for touch: FarmTouch, fallbackCampaignId: UUID?) -> FarmExecutionContext? {
        guard let farm else {
            errorMessage = "Farm details are still loading."
            return nil
        }

        guard let campaignId = touch.campaignId ?? fallbackCampaignId else {
            errorMessage = "This touch needs a linked campaign before you can start it."
            return nil
        }

        let cycleNumber = FarmCycleResolver.resolveCycleNumber(
            for: touch,
            among: touches,
            touchesPerInterval: max(1, farm.touchesPerInterval ?? farm.frequency)
        )

        return FarmExecutionContext(
            farmId: farm.id,
            farmName: farm.name,
            touchId: touch.id,
            touchTitle: displayTitle(for: touch),
            touchDate: touch.date,
            touchType: touch.type,
            campaignId: campaignId,
            cycleNumber: cycleNumber,
            cycleName: nil
        )
    }

    func ensureDefaultFieldExecutionContext(campaignId: UUID?) async -> FarmExecutionContext? {
        await ensureSessionExecutionContext(type: .flyer, campaignId: campaignId)
    }

    static func resolveFarmForSession(
        cached: Farm, refresh: @escaping @Sendable () async throws -> Farm?
    ) async throws -> Farm? {
        do {
            return try await FieldConnection.within(FieldConnection.roundLookupBudget, operation: refresh)
        } catch where FieldConnection.allowsCachedRound(after: error) {
            PerfTrace.event("session_start", "farm_round_cache_fallback")
            return cached
        }
    }

    func ensureSessionExecutionContext(type: FarmTouchType, campaignId: UUID?) async -> FarmExecutionContext? {
        guard let farm else {
            errorMessage = "Farm details are still loading."
            return nil
        }

        guard let campaignId else {
            errorMessage = "This farm needs a linked campaign before you can start a session."
            return nil
        }

        if NetworkMonitor.shared.isOnline {
            do {
                guard let resolved = try await Self.resolveFarmForSession(cached: farm, refresh: { [farmService] in
                    try await farmService.fetchFarm(id: farm.id, refreshCount: false)
                }) else {
                    errorMessage = "Saved round unavailable. Refresh and retry."
                    return nil
                }
                self.farm = resolved
            } catch {
                errorMessage = "Couldn’t load the saved round. Connect and retry."
                return nil
            }
        }
        guard let savedFarm = self.farm, let cycleNumber = savedFarm.activeCycleNumber else {
            errorMessage = "Connect once to load this Farm’s saved round."; return nil
        }

        do {
            let persisted = try await touchService.createSessionTouchLocally(
                FarmTouch(
                    farmId: farm.id,
                    cycleNumber: cycleNumber,
                    date: Date(),
                    type: type,
                    mode: type.defaultModeRawValue,
                    title: actionTitle(for: type),
                    orderIndex: touches.count,
                    completed: false,
                    campaignId: campaignId
                )
            )
            replaceOrAppendTouch(persisted)
            return FarmExecutionContext(
                farmId: farm.id,
                farmName: farm.name,
                touchId: persisted.id,
                touchTitle: displayTitle(for: persisted),
                touchDate: persisted.date,
                touchType: persisted.type,
                campaignId: campaignId,
                cycleNumber: persisted.cycleNumber ?? cycleNumber,
                cycleName: nil
            )
        } catch {
            errorMessage = "Failed to prepare session: \(error.localizedDescription)"
            print("❌ [FarmDetailViewModel] Error creating farm session touch: \(error)")
            return nil
        }
    }

    func ensureExecutionContext(for cycle: FarmCycle, campaignId: UUID) async -> FarmExecutionContext? {
        guard let farm else {
            errorMessage = "Farm details are still loading."
            return nil
        }

        let cycleTouches = touches(for: cycle)

        if let exactMatch = cycleTouches
            .sorted(by: { lhs, rhs in
                if lhs.date == rhs.date {
                    return lhs.createdAt < rhs.createdAt
                }
                return lhs.date < rhs.date
            })
            .first(where: { $0.campaignId == campaignId }) {
            return executionContext(for: exactMatch, farm: farm, cycle: cycle, campaignId: campaignId)
        }

        if let reusableTouch = cycleTouches
            .sorted(by: { lhs, rhs in
                if lhs.date == rhs.date {
                    return lhs.createdAt < rhs.createdAt
                }
                return lhs.date < rhs.date
            })
            .first(where: { $0.campaignId == nil }) {
            return executionContext(for: reusableTouch, farm: farm, cycle: cycle, campaignId: campaignId)
        }

        do {
            let persisted = try await touchService.createTouch(
                FarmTouch(
                    farmId: farm.id,
                    cycleNumber: cycle.cycleNumber,
                    date: preferredTouchDate(for: cycle),
                    type: preferredTouchType(for: cycleTouches, campaignId: campaignId),
                    mode: preferredTouchType(for: cycleTouches, campaignId: campaignId).defaultModeRawValue,
                    title: actionTitle(for: preferredTouchType(for: cycleTouches, campaignId: campaignId)),
                    orderIndex: nextOrderIndex(for: cycleTouches),
                    completed: false,
                    campaignId: campaignId
                )
            )
            replaceOrAppendTouch(persisted)
            return executionContext(for: persisted, farm: farm, cycle: cycle, campaignId: campaignId)
        } catch {
            let message = error.localizedDescription
            if message.localizedCaseInsensitiveContains("row-level security"),
               message.localizedCaseInsensitiveContains("farm_touches") {
                errorMessage = "Failed to prepare touch: Supabase is blocking farm touch inserts for this farm. The live database likely still needs the workspace-aware farm_touches policy."
            } else {
                errorMessage = "Failed to prepare touch: \(message)"
            }
            print("❌ [FarmDetailViewModel] Error ensuring touch for map: \(error)")
            return nil
        }
    }

}

// MARK: - Farm Recommendation

struct FarmRecommendation: Identifiable {
    let id = UUID()
    let title: String
    let detail: String
}
