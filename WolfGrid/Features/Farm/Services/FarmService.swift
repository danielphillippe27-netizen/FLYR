import Foundation
import Supabase
import CoreLocation

actor FarmService {
    static let shared = FarmService()
    
    private var client: SupabaseClient {
        SupabaseManager.shared.client
    }
    private let offlineRepository = FarmOfflineRepository.shared
    
    private init() {}

    private static var farmBaseURL: String {
        (Bundle.main.object(forInfoDictionaryKey: "WOLFGRID_API_URL") as? String)?
            .trimmingCharacters(in: CharacterSet(charactersIn: "/")) ?? "https://wolfgrid.app"
    }

    private func formatError(_ error: Error) -> String {
        error.localizedDescription.lowercased()
    }

    private func isMissingColumnError(_ error: Error, column: String) -> Bool {
        let message = formatError(error)
        return message.contains("could not find the '\(column)' column")
            || message.contains("column farms_with_geojson.\(column)")
            || message.contains("column \(column)")
            || message.contains("\(column) does not exist")
    }
    
    // MARK: - Fetch Farms
    
    func fetchFarms(userID: UUID, refreshCounts: Bool = true) async throws -> [Farm] {
        let workspaceId = await MainActor.run { WorkspaceContext.shared.workspaceId }
        if !NetworkMonitor.shared.isOnline {
            return await offlineRepository.getCachedFarms(userId: userID, workspaceId: workspaceId)
        }

        var query = client
            .from("farms_with_geojson")
            .select()

        if let workspaceId {
            query = query.or("workspace_id.eq.\(workspaceId.uuidString),and(owner_id.eq.\(userID.uuidString),workspace_id.is.null)")
        } else {
            query = query.eq("owner_id", value: userID.uuidString)
        }

        let responseData: Data
        do {
            responseData = try await query.order("created_at", ascending: false).execute().data
        } catch {
            guard workspaceId != nil, isMissingColumnError(error, column: "workspace_id") else {
                throw error
            }

            responseData = try await client
                .from("farms_with_geojson")
                .select()
                .eq("owner_id", value: userID.uuidString)
                .order("created_at", ascending: false)
                .execute()
                .data
        }
        
        let decoder = await MainActor.run { JSONDecoder.supabaseDates }
        let dbRows: [FarmDBRow] = try decoder.decode([FarmDBRow].self, from: responseData)
        var farms = try await resolveSavedRounds(dbRows.map { $0.toFarm() })
        if refreshCounts {
            for index in farms.indices {
                farms[index] = await farmWithCurrentHomeCount(farms[index])
            }
        }
        await offlineRepository.upsertFarms(farms, userId: userID, workspaceId: workspaceId)
        await SessionStartCacheRepository.shared.upsertFarms(farms, userId: userID, workspaceId: workspaceId)
        return farms
    }
    
    func fetchFarm(id: UUID, refreshCount: Bool = true) async throws -> Farm? {
        if !NetworkMonitor.shared.isOnline {
            return await offlineRepository.getCachedFarm(id: id)
        }

        let response = try await client
            .from("farms_with_geojson")
            .select()
            .eq("id", value: id)
            .single()
            .execute()
        
        let decoder = await MainActor.run { JSONDecoder.supabaseDates }
        let dbRow: FarmDBRow = try decoder.decode(FarmDBRow.self, from: response.data)
        let decoded = try await resolveSavedRounds([dbRow.toFarm()])[0]
        let farm = refreshCount ? await farmWithCurrentHomeCount(decoded) : decoded
        try Task.checkCancellation()
        await offlineRepository.upsertFarm(farm)
        return farm
    }

    struct SavedRound: Decodable {
        let id: UUID
        let active_cycle_number: Int
    }

    // PostgreSQL views retain their original column list when the base table
    // gains columns. Older farms_with_geojson views omit active_cycle_number.
    private func resolveSavedRounds(_ farms: [Farm]) async throws -> [Farm] {
        try await Self.resolveSavedRounds(farms) { ids in
            try await self.client.from("farms")
                .select("id,active_cycle_number")
                .in("id", values: ids.map(\.uuidString))
                .execute().value
        }
    }

    static func resolveSavedRounds(
        _ farms: [Farm],
        load: ([UUID]) async throws -> [SavedRound]
    ) async throws -> [Farm] {
        let missing = farms.filter { $0.activeCycleNumber == nil }.map(\.id)
        guard !missing.isEmpty else { return farms }
        let rounds = try await load(missing)
        return farms.map { farm in
            var resolved = farm
            if resolved.activeCycleNumber == nil {
                resolved.activeCycleNumber = rounds.first { $0.id == farm.id && $0.active_cycle_number > 0 }?.active_cycle_number
            }
            return resolved
        }
    }

    // Map edits change the linked campaign's address records; the stored farm
    // address_count is a provisioning snapshot and is not updated by those edits.
    func farmWithCurrentHomeCount(_ farm: Farm) async -> Farm {
        guard let campaignId = await fetchLinkedCampaignId(farmId: farm.id) else { return farm }
        do {
            let count = try await campaignHomeCount(campaignId: campaignId)
            var updated = farm
            updated.addressCount = count
            return updated
        } catch {
            print("⚠️ [FarmService] Could not refresh home count: \(error)")
            return farm
        }
    }

    func campaignHomeCount(campaignId: UUID) async throws -> Int {
        let response = try await client.from("campaign_addresses")
            .select("id", head: true, count: .exact)
            .eq("campaign_id", value: campaignId.uuidString)
            .is("deleted_at", value: nil)
            .execute()
        guard let count = response.count else {
            throw NSError(domain: "CampaignHomeCount", code: 1,
                userInfo: [NSLocalizedDescriptionKey: "Home count unavailable"])
        }
        return count
    }

    struct VisitProgressRow: Decodable {
        struct Session: Decodable { let mode: String? }
        let session: Session?
        let farmAddressId: UUID
        let status: String
        let occurredAt: Date

        enum CodingKeys: String, CodingKey {
            case farmAddressId = "farm_address_id"
            case session = "farm_touches"
            case status
            case occurredAt = "occurred_at"
        }
    }

    private struct CampaignVisitID: Decodable { let id: UUID }
    private struct FarmCampaignMatch: Decodable { let id: UUID }

    /// Count each farm address once, regardless of how many sessions visited it.
    func fetchVisitedHomeCount(farmId: UUID) async throws -> (homes: Int, visits: Int, minimum: Bool) {
        guard NetworkMonitor.shared.isOnline else {
            throw URLError(.notConnectedToInternet)
        }
        var visited = Set<UUID>()
        var visitCount = 0
        var offset = 0
        let pageSize = 1000
        let decoder = await MainActor.run { JSONDecoder.supabaseDates }
        while true {
            let data = try await client.from("farm_touch_addresses")
                .select("farm_address_id,status,occurred_at,farm_touches!inner(mode)")
                .eq("farm_id", value: farmId.uuidString)
                .order("farm_address_id", ascending: true)
                .order("farm_touch_id", ascending: true)
                .range(from: offset, to: offset + pageSize - 1)
                .execute().data
            let rows = try decoder.decode([VisitProgressRow].self, from: data)
            for row in rows where row.status != "none" && row.status != "do_not_knock" && row.occurredAt <= Date() && ["doorknock", "door_knock", "door_knocking", "flyer", "pop_by"].contains(row.session?.mode ?? "doorknock") {
                visited.insert(row.farmAddressId)
                visitCount += 1
            }
            if rows.count < pageSize { break }
            offset += pageSize
        }
        var legacyHomes = Set<UUID>()
        if let campaignId = await fetchLinkedCampaignId(farmId: farmId) {
            var campaignOffset = 0
            while true {
                let campaignRows: [CampaignVisitID] = try await client.from("campaign_addresses")
                    .select("id").eq("campaign_id", value: campaignId.uuidString)
                    .eq("visited", value: true).order("id", ascending: true)
                    .range(from: campaignOffset, to: campaignOffset + pageSize - 1).execute().value
                for start in stride(from: 0, to: campaignRows.count, by: 100) {
                    let ids = campaignRows[start..<min(start + 100, campaignRows.count)].map { $0.id.uuidString }
                    let matches: [FarmCampaignMatch] = try await client.from("farm_addresses")
                        .select("id").eq("farm_id", value: farmId.uuidString)
                        .in("campaign_address_id", values: ids).execute().value
                    legacyHomes.formUnion(matches.map(\.id))
                }
                if campaignRows.count < pageSize { break }
                campaignOffset += pageSize
            }
        }
        let unmatched = legacyHomes.subtracting(visited)
        return (visited.union(legacyHomes).count, visitCount + unmatched.count, !unmatched.isEmpty)
    }

    /// Small, stable pages for the details list; the map has its own tiled data.
    func fetchAddressSummaryPage(farmId: UUID, offset: Int, limit: Int = 50) async throws -> FarmAddressSummaryPage {
        let size = max(1, min(limit, 100))
        if !NetworkMonitor.shared.isOnline {
            let cached = await offlineRepository.getCachedAddresses(farmId: farmId)
                .sorted { $0.farmAddressId.uuidString < $1.farmAddressId.uuidString }
            let page = Array(cached.dropFirst(offset).prefix(size + 1))
            return FarmAddressSummaryPage(addresses: page.prefix(size).map {
                FarmAddressSummary(id: $0.farmAddressId, formatted: $0.formatted)
            }, hasMore: page.count > size)
        }
        let rows: [FarmAddressSummary] = try await client.from("farm_addresses")
            .select("id,formatted")
            .eq("farm_id", value: farmId.uuidString)
            .order("id", ascending: true)
            .range(from: offset, to: offset + size)
            .execute().value
        return FarmAddressSummaryPage(addresses: Array(rows.prefix(size)), hasMore: rows.count > size)
    }

    func linkedCampaignId(farmId: UUID) async -> UUID? {
        if !NetworkMonitor.shared.isOnline {
            return await cachedLinkedCampaignId(farmId: farmId)
        }
        return await fetchLinkedCampaignId(farmId: farmId)
    }

    func cachedLinkedCampaignId(farmId: UUID) async -> UUID? {
        if let id = await offlineRepository.getCachedLinkedCampaign(farmId: farmId) { return id }
        // Older installs may only have a touch/address cache. Use it only when
        // unambiguous; choosing an arbitrary historical campaign hides map edits.
        return await offlineRepository.getUnambiguousLegacyCampaign(farmId: farmId)
    }

    func fetchAddresses(farmId: UUID) async throws -> [FarmAddressViewRow] {
        if !NetworkMonitor.shared.isOnline {
            return await offlineRepository.getCachedAddresses(farmId: farmId)
        }

        let fullSelect = """
            id,
            campaign_address_id,
            farm_id,
            gers_id,
            formatted,
            postal_code,
            source,
            house_number,
            street_name,
            locality,
            region,
            latitude,
            longitude,
            visited_count,
            last_visited_at,
            last_outcome_status,
            created_at
        """
        let fallbackSelect = """
            id,
            farm_id,
            gers_id,
            formatted,
            postal_code,
            source,
            house_number,
            street_name,
            locality,
            region,
            latitude,
            longitude,
            visited_count,
            last_visited_at,
            created_at
        """

        let responseData: Data
        do {
            responseData = try await client
                .from("farm_addresses")
                .select(fullSelect)
                .eq("farm_id", value: farmId.uuidString)
                .order("street_name", ascending: true)
                .order("house_number", ascending: true)
                .order("created_at", ascending: true)
                .execute()
                .data
        } catch {
            guard isMissingColumnError(error, column: "campaign_address_id")
                || isMissingColumnError(error, column: "last_outcome_status") else {
                throw error
            }

            responseData = try await client
                .from("farm_addresses")
                .select(fallbackSelect)
                .eq("farm_id", value: farmId.uuidString)
                .order("street_name", ascending: true)
                .order("house_number", ascending: true)
                .order("created_at", ascending: true)
                .execute()
                .data
        }

        let decoder = await MainActor.run { JSONDecoder.supabaseDates }
        let rows = try decoder.decode([FarmAddressDBRow].self, from: responseData)
        let linkedCampaignId = await fetchLinkedCampaignId(farmId: farmId)
        let addresses = rows.compactMap { $0.toViewRow(campaignId: linkedCampaignId) }
        await offlineRepository.upsertAddresses(addresses)
        return addresses
    }

    func fetchCycleAddressStatuses(
        farmId: UUID,
        cycleNumber: Int
    ) async throws -> [UUID: AddressStatus] {
        if !NetworkMonitor.shared.isOnline {
            return await offlineRepository.getCachedCycleStatuses(farmId: farmId, cycleNumber: cycleNumber)
        }

        let select = """
            farm_address_id,
            campaign_address_id,
            status,
            occurred_at,
            updated_at,
            farm_touches!inner(cycle_number)
        """

        let response = try await client
            .from("farm_touch_addresses")
            .select(select)
            .eq("farm_id", value: farmId.uuidString)
            .eq("farm_touches.cycle_number", value: cycleNumber)
            .neq("status", value: AddressStatus.none.rawValue)
            .order("occurred_at", ascending: false)
            .order("updated_at", ascending: false)
            .execute()

        let decoder = await MainActor.run { JSONDecoder.supabaseDates }
        let rows = try decoder.decode([FarmTouchAddressStatusDBRow].self, from: response.data)

        var statuses: [UUID: AddressStatus] = [:]
        for row in rows {
            guard statuses[row.mapAddressId] == nil else { continue }
            statuses[row.mapAddressId] = row.resolvedStatus
        }

        await offlineRepository.upsertCycleStatuses(
            farmId: farmId,
            cycleNumber: cycleNumber,
            statuses: statuses,
            dirty: false
        )
        return statuses
    }
    
    // MARK: - Create Farm
    
    func createFarm(
        name: String,
        userId: UUID,
        startDate: Date,
        endDate: Date,
        frequency: Int,
        polygon: [CLLocationCoordinate2D]?,
        areaLabel: String? = nil
    ) async throws -> Farm {
        var polygonGeoJSON: String? = nil
        if let polygon = polygon, !polygon.isEmpty {
            let coordinates = polygon.map { [$0.longitude, $0.latitude] }
            let closedCoords: [[Double]]
            if let firstCoord = coordinates.first, firstCoord != coordinates.last {
                closedCoords = coordinates + [firstCoord]
            } else {
                closedCoords = coordinates
            }
            let geoJSON: [String: Any] = [
                "type": "Polygon",
                "coordinates": [closedCoords]
            ]
            
            if let jsonData = try? JSONSerialization.data(withJSONObject: geoJSON),
               let jsonString = String(data: jsonData, encoding: .utf8) {
                polygonGeoJSON = jsonString
            }
        }

        if let polygonGeoJSON {
            do {
                return try await createFarmViaBackend(
                    name: name,
                    startDate: startDate,
                    endDate: endDate,
                    frequency: frequency,
                    polygonGeoJSON: polygonGeoJSON,
                    areaLabel: areaLabel
                )
            } catch {
                print("⚠️ [FarmService] Backend farm create failed, falling back to direct Supabase insert: \(error.localizedDescription)")
            }
        }
        
        let dateFormatter = DateFormatter()
        dateFormatter.dateFormat = "yyyy-MM-dd"
        dateFormatter.locale = Locale(identifier: "en_US_POSIX")
        
        var insertData: [String: AnyCodable] = [
            "owner_id": AnyCodable(userId.uuidString),
            "name": AnyCodable(name),
            "start_date": AnyCodable(dateFormatter.string(from: startDate)),
            "end_date": AnyCodable(dateFormatter.string(from: endDate)),
            "frequency": AnyCodable(1)
        ]
        
        if let areaLabel = areaLabel {
            insertData["area_label"] = AnyCodable(areaLabel)
        }
        if let workspaceId = await MainActor.run(body: { WorkspaceContext.shared.workspaceId }) {
            insertData["workspace_id"] = AnyCodable(workspaceId.uuidString)
        }
        insertData["touches_per_interval"] = AnyCodable(1)
        insertData["touches_interval"] = AnyCodable("month")
        insertData["goal_type"] = AnyCodable("homes_per_cycle")
        insertData["goal_target"] = AnyCodable(frequency)
        insertData["home_limit"] = AnyCodable(5000)
        insertData["address_count"] = AnyCodable(0)
        
        let response: [FarmDBRow] = try await client
            .from("farms")
            .insert(insertData)
            .select("id, owner_id, name, start_date, end_date, frequency, created_at, area_label")
            .execute()
            .value
        
        guard let inserted = response.first else {
            throw NSError(domain: "FarmService", code: -1, userInfo: [NSLocalizedDescriptionKey: "Failed to create farm"])
        }
        
        if let polygonGeoJSON = polygonGeoJSON {
            try await updateFarmPolygonGeometry(farmId: inserted.id, polygonGeoJSON: polygonGeoJSON)
        }
        
        return try await fetchFarm(id: inserted.id) ?? inserted.toFarm()
    }

    private func createFarmViaBackend(
        name: String,
        startDate: Date,
        endDate: Date,
        frequency: Int,
        polygonGeoJSON: String,
        areaLabel: String?
    ) async throws -> Farm {
        let url = URL(string: "\(Self.farmBaseURL)/api/farms")!
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if let session = try? await client.auth.session {
            request.setValue("Bearer \(session.accessToken)", forHTTPHeaderField: "Authorization")
        }

        let dateFormatter = DateFormatter()
        dateFormatter.dateFormat = "yyyy-MM-dd"
        dateFormatter.locale = Locale(identifier: "en_US_POSIX")

        var body: [String: Any] = [
            "name": name,
            "polygon": polygonGeoJSON,
            "start_date": dateFormatter.string(from: startDate),
            "end_date": dateFormatter.string(from: endDate),
            "frequency": 1,
            "touches_per_interval": 1,
            "touches_interval": "month",
            "goal_type": "homes_per_cycle",
            "goal_target": frequency,
            "home_limit": 5000
        ]
        if let areaLabel, !areaLabel.isEmpty {
            body["area_label"] = areaLabel
        }
        if let workspaceId = await MainActor.run(body: { WorkspaceContext.shared.workspaceId }) {
            body["workspace_id"] = workspaceId.uuidString
        }

        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw NSError(domain: "FarmService", code: -1, userInfo: [NSLocalizedDescriptionKey: "Invalid response"])
        }
        guard (200...299).contains(http.statusCode) else {
            let bodyString = String(data: data, encoding: .utf8) ?? ""
            throw NSError(domain: "FarmService", code: http.statusCode, userInfo: [NSLocalizedDescriptionKey: bodyString])
        }

        let decoder = await MainActor.run { JSONDecoder.supabaseDates }
        let dbRow = try decoder.decode(FarmDBRow.self, from: data)
        // Importing zero homes is valid: the backend still prepares parcel/building
        // geometry for the live field workflow. A preparation failure must never
        // throw through createFarm's fallback and accidentally create a second farm.
        var preparation = URLRequest(url: URL(string: "\(Self.farmBaseURL)/api/farms/\(dbRow.id.uuidString)/import-homes")!)
        preparation.httpMethod = "POST"
        preparation.timeoutInterval = 120
        preparation.setValue("application/json", forHTTPHeaderField: "Content-Type")
        preparation.setValue(request.value(forHTTPHeaderField: "Authorization"), forHTTPHeaderField: "Authorization")
        preparation.httpBody = Data("{}".utf8)
        do {
            let (_, response) = try await URLSession.shared.data(for: preparation)
            if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                print("[FarmService] Farm created; map preparation returned HTTP \(http.statusCode)")
            }
        } catch { print("[FarmService] Farm created; map preparation needs retry") }
        return dbRow.toFarm()
    }
    
    // MARK: - Update Farm
    
    func updateFarm(_ farm: Farm) async throws -> Farm {
        let dateFormatter = DateFormatter()
        dateFormatter.dateFormat = "yyyy-MM-dd"
        dateFormatter.locale = Locale(identifier: "en_US_POSIX")
        
        var updateData: [String: AnyCodable] = [
            "name": AnyCodable(farm.name),
            "start_date": AnyCodable(dateFormatter.string(from: farm.startDate)),
            "end_date": AnyCodable(dateFormatter.string(from: farm.endDate)),
            "frequency": AnyCodable(farm.frequency)
        ]
        
        if let areaLabel = farm.areaLabel {
            updateData["area_label"] = AnyCodable(areaLabel)
        }
        
        let response: [FarmDBRow] = try await client
            .from("farms")
            .update(updateData)
            .eq("id", value: farm.id)
            .select("id, owner_id, name, start_date, end_date, frequency, created_at, area_label")
            .execute()
            .value
        
        guard let updated = response.first else {
            throw NSError(domain: "FarmService", code: -1, userInfo: [NSLocalizedDescriptionKey: "Failed to update farm"])
        }
        
        // Fetch complete farm with polygon from view
        return try await fetchFarm(id: farm.id) ?? updated.toFarm()
    }
    
    private func updateFarmPolygonGeometry(farmId: UUID, polygonGeoJSON: String) async throws {
        // Use RPC function to update polygon geometry
        // This requires a database function - we'll create it in a migration
        // For now, use direct SQL update via RPC
        struct UpdatePolygonParams: Encodable {
            let p_farm_id: String
            let p_polygon_geojson: String
        }
        
        let params = UpdatePolygonParams(
            p_farm_id: farmId.uuidString,
            p_polygon_geojson: polygonGeoJSON
        )
        
        // Call RPC function to update polygon
        // Note: This function needs to be created in the database
        _ = try await client.rpc("update_farm_polygon", params: params).execute()
    }

    private func fetchLinkedCampaignId(farmId: UUID) async -> UUID? {
        struct LinkedCampaignRow: Decodable {
            let linkedCampaignId: UUID?

            enum CodingKeys: String, CodingKey {
                case linkedCampaignId = "linked_campaign_id"
            }
        }

        do {
            let response = try await client
                .from("farms")
                .select("linked_campaign_id")
                .eq("id", value: farmId.uuidString)
                .single()
                .execute()

            let row = try JSONDecoder().decode(LinkedCampaignRow.self, from: response.data)
            await offlineRepository.cacheLinkedCampaign(farmId: farmId, campaignId: row.linkedCampaignId)
            return row.linkedCampaignId
        } catch {
            guard !isMissingColumnError(error, column: "linked_campaign_id") else {
                return nil
            }
            print("⚠️ [FarmService] Failed to load linked campaign for farm \(farmId.uuidString): \(error)")
            return await cachedLinkedCampaignId(farmId: farmId)
        }
    }
    
    // MARK: - Delete Farm

    private struct DeletedFarmRow: Decodable { let id: UUID }
    
    func deleteFarm(id: UUID) async throws {
        let deleted: [DeletedFarmRow] = try await client
            .from("farms")
            .delete()
            .eq("id", value: id)
            .select("id")
            .execute()
            .value
        guard !deleted.isEmpty else {
            throw NSError(domain: "FarmService", code: 1, userInfo: [NSLocalizedDescriptionKey: "The farm could not be deleted. It may have already been removed or you may not have permission."])
        }
        await offlineRepository.removeCachedFarm(id: id)
        await SessionStartCacheRepository.shared.removeCachedFarm(id: id)
    }
}
