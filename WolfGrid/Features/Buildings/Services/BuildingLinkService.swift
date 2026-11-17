import Foundation
import CoreLocation
import Supabase

private actor BuildingFetchDeduper {
    private struct RecentResult {
        let features: [BuildingFeature]
        let storedAt: Date
    }

    private var tasks: [String: Task<[BuildingFeature], Error>] = [:]
    private var recentResults: [String: RecentResult] = [:]
    private let recentResultTTL: TimeInterval = 45

    func task(
        for campaignId: String,
        creating createTask: () -> Task<[BuildingFeature], Error>
    ) -> (task: Task<[BuildingFeature], Error>, isExisting: Bool) {
        let key = campaignId.lowercased()
        if let existing = tasks[key] {
            return (existing, true)
        }
        let task = createTask()
        tasks[key] = task
        return (task, false)
    }

    func recentResult(for campaignId: String) -> [BuildingFeature]? {
        let key = campaignId.lowercased()
        guard let result = recentResults[key] else { return nil }
        guard Date().timeIntervalSince(result.storedAt) <= recentResultTTL else {
            recentResults.removeValue(forKey: key)
            return nil
        }
        return result.features
    }

    func remember(_ features: [BuildingFeature], for campaignId: String) {
        guard !features.isEmpty else { return }
        recentResults[campaignId.lowercased()] = RecentResult(features: features, storedAt: Date())
    }

    func clear(for campaignId: String) {
        tasks.removeValue(forKey: campaignId.lowercased())
    }
}

private actor MapBundleFetchDeduper {
    private var tasks: [String: Task<CampaignMapBundleFetchResult, Error>] = [:]
    private var callbacks: [String: [@Sendable (CanonicalCampaignTiles) async -> Void]] = [:]
    private var publishedTiles: [String: CanonicalCampaignTiles] = [:]

    nonisolated static func key(_ campaignId: String, _ localSignature: String?, allowPreparingTilesFallback: Bool) -> String {
        let signature = localSignature?.trimmingCharacters(in: .whitespacesAndNewlines)
        return "\(campaignId.lowercased())|\(signature?.isEmpty == false ? signature! : "none")|\(allowPreparingTilesFallback)"
    }

    func task(
        for key: String,
        onTilesReady: (@Sendable (CanonicalCampaignTiles) async -> Void)?,
        creating createTask: () -> Task<CampaignMapBundleFetchResult, Error>
    ) -> (task: Task<CampaignMapBundleFetchResult, Error>, isExisting: Bool) {
        if let callback = onTilesReady {
            if let tiles = publishedTiles[key] { Task { await callback(tiles) } }
            else { callbacks[key, default: []].append(callback) }
        }
        if let existing = tasks[key] { return (existing, true) }
        let task = createTask()
        tasks[key] = task
        return (task, false)
    }

    func publish(_ tiles: CanonicalCampaignTiles, for key: String) async {
        publishedTiles[key] = tiles
        let listeners = callbacks.removeValue(forKey: key) ?? []
        for listener in listeners { await listener(tiles) }
    }

    func clear(for key: String) {
        tasks.removeValue(forKey: key)
        callbacks.removeValue(forKey: key)
        publishedTiles.removeValue(forKey: key)
    }
}

private actor ReconciliationETagStore {
    private var values: [String: String] = [:]

    func value(for campaignId: String) -> String? {
        values[campaignId.lowercased()]
    }

    func remember(_ value: String, for campaignId: String) {
        values[campaignId.lowercased()] = value
    }
}

struct CanonicalCampaignMapBundleCounts: Codable, Sendable {
    static let currentRenderVersion = "2026-07-24-reconciliation-v1"

    let addresses: Int
    let buildings: Int
    let parcels: Int
    let roads: Int
    let links: Int?
    let buildingUnits: Int?
    let renderVersion: String?

    init(
        addresses: Int,
        buildings: Int,
        parcels: Int,
        roads: Int,
        links: Int?,
        renderVersion: String? = nil,
        buildingUnits: Int? = nil
    ) {
        self.addresses = addresses
        self.buildings = buildings
        self.parcels = parcels
        self.roads = roads
        self.links = links
        self.renderVersion = renderVersion
        self.buildingUnits = buildingUnits
    }

    enum CodingKeys: String, CodingKey {
        case addresses
        case buildings
        case parcels
        case roads
        case links
        case buildingUnits = "building_units"
        case renderVersion = "render_version"
    }
}

struct CanonicalMapReconciliation: Codable, Sendable {
    let status: String
    let runId: String?
    let algorithmVersion: String?
    let queuedAt: String?
    let startedAt: String?
    let completedAt: String?
    let appliedBundleSignature: String?
    let report: CanonicalMapReconciliationReport?

    enum CodingKeys: String, CodingKey {
        case status
        case runId = "run_id"
        case algorithmVersion = "algorithm_version"
        case queuedAt = "queued_at"
        case startedAt = "started_at"
        case completedAt = "completed_at"
        case appliedBundleSignature = "applied_bundle_signature"
        case report
    }

    var isOptimizing: Bool {
        ["queued", "matching", "geocoding", "applying"]
            .contains(status.trimmingCharacters(in: .whitespacesAndNewlines).lowercased())
    }

    var needsPolling: Bool {
        ["not_started", "queued", "matching", "geocoding", "applying"]
            .contains(status.trimmingCharacters(in: .whitespacesAndNewlines).lowercased())
    }

    /// Changes whenever the map bundle that a client must adopt changes. Including the status
    /// handles a run moving from queued to completed; including the run and bundle signature
    /// handles consecutive completed reconciliation passes without an observed intermediate poll.
    var bundleAdoptionRevision: String? {
        let normalizedStatus = status.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard ["completed", "review_needed"].contains(normalizedStatus),
              let runId,
              !runId.isEmpty else {
            return nil
        }
        return [normalizedStatus, runId, appliedBundleSignature ?? ""].joined(separator: "|")
    }
}

struct CanonicalMapReconciliationReport: Codable, Sendable {
    let unlinkedBuildingsExamined: Int?
    let reverseGeocodesMatched: Int?
    let orphanAddressesReused: Int?
    let provisionalAddressesCreated: Int?
    let unresolvedBuildings: Int?
    let sourceCoordinatesCorrected: Int?
    let addressesExamined: Int?
    let addressesLinked: Int?
    let linksReassigned: Int?
    let labelAnchorsAdjusted: Int?
    let syntheticAddressesCreated: Int?
    let duplicateBuildingsHidden: Int?
    let auxiliaryBuildingsHidden: Int?
    let addressOrphansBefore: Int?
    let addressOrphansAfter: Int?
    let buildingOrphansBefore: Int?
    let buildingOrphansAfter: Int?
    let coverageBefore: Double?
    let coverageAfter: Double?
    let reviewNeeded: Int?

    enum CodingKeys: String, CodingKey {
        case unlinkedBuildingsExamined = "unlinked_buildings_examined"
        case reverseGeocodesMatched = "reverse_geocodes_matched"
        case orphanAddressesReused = "orphan_addresses_reused"
        case provisionalAddressesCreated = "provisional_addresses_created"
        case unresolvedBuildings = "unresolved_buildings"
        case sourceCoordinatesCorrected = "source_coordinates_corrected"
        case addressesExamined = "addresses_examined"
        case addressesLinked = "addresses_linked"
        case linksReassigned = "links_reassigned"
        case labelAnchorsAdjusted = "label_anchors_adjusted"
        case syntheticAddressesCreated = "synthetic_addresses_created"
        case duplicateBuildingsHidden = "duplicate_buildings_hidden"
        case auxiliaryBuildingsHidden = "auxiliary_buildings_hidden"
        case addressOrphansBefore = "address_orphans_before"
        case addressOrphansAfter = "address_orphans_after"
        case buildingOrphansBefore = "building_orphans_before"
        case buildingOrphansAfter = "building_orphans_after"
        case coverageBefore = "coverage_before"
        case coverageAfter = "coverage_after"
        case reviewNeeded = "review_needed"
    }

    var appliedChangeCount: Int {
        let linkChanges = (addressesLinked ?? 0) + (linksReassigned ?? 0)
        let mapChanges = (labelAnchorsAdjusted ?? 0) + (syntheticAddressesCreated ?? 0)
            + (sourceCoordinatesCorrected ?? 0)
        let hiddenBuildings = (duplicateBuildingsHidden ?? 0) + (auxiliaryBuildingsHidden ?? 0)
        return linkChanges + mapChanges + hiddenBuildings
    }

    var checkedBuildingCount: Int { unlinkedBuildingsExamined ?? addressesExamined ?? 0 }
    var matchedExistingAddressCount: Int { orphanAddressesReused ?? addressesLinked ?? 0 }
    var createdAddressCount: Int { provisionalAddressesCreated ?? syntheticAddressesCreated ?? 0 }
    var matchedBuildingCount: Int {
        reverseGeocodesMatched ?? (matchedExistingAddressCount + createdAddressCount)
    }
    var remainingBuildingCount: Int { unresolvedBuildings ?? buildingOrphansAfter ?? reviewNeeded ?? 0 }
}

struct CachedMapQualityReport: Codable, Identifiable {
    let runId: String
    let downloadedAt: Date
    let report: CanonicalMapReconciliationReport

    var id: String { runId }
}

enum MapQualityPipelineStage: Equatable {
    case provisionedOnly
    case reconciling
    case reconciled
    case reconciliationFailed

    static func resolve(_ reconciliation: CanonicalMapReconciliation?) -> Self {
        switch reconciliation?.status.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "queued", "matching", "geocoding", "applying":
            return .reconciling
        case "completed", "review_needed":
            return .reconciled
        case "failed":
            return .reconciliationFailed
        default:
            return .provisionedOnly
        }
    }

    var title: String {
        switch self {
        case .provisionedOnly:
            return "Initial provisioning complete"
        case .reconciling:
            return "Phase 2 reconciliation running"
        case .reconciled:
            return "Phase 2 reconciliation completed"
        case .reconciliationFailed:
            return "Initial provisioning complete"
        }
    }

    var detail: String {
        switch self {
        case .provisionedOnly:
            return "Phase 2 reconciliation has not run yet."
        case .reconciling:
            return "The initial map is ready while Phase 2 checks and improves the data."
        case .reconciled:
            return "The map includes initial provisioning and the Phase 2 data cleanup."
        case .reconciliationFailed:
            return "Phase 2 reconciliation did not finish. The provisioned map remains available."
        }
    }

    var badge: String {
        switch self {
        case .provisionedOnly:
            return "Provisioned"
        case .reconciling:
            return "Optimizing"
        case .reconciled:
            return "Phase 2"
        case .reconciliationFailed:
            return "Retry"
        }
    }
}

enum MapQualityReportHistoryStore {
    private static func key(campaignId: String) -> String {
        "wolfgrid.map-quality-history.\(campaignId.lowercased())"
    }

    static func reports(campaignId: String) -> [CachedMapQualityReport] {
        guard let data = UserDefaults.standard.data(forKey: key(campaignId: campaignId)),
              let reports = try? JSONDecoder().decode([CachedMapQualityReport].self, from: data) else {
            return []
        }
        return reports.sorted { $0.downloadedAt > $1.downloadedAt }
    }

    static func save(
        campaignId: String,
        runId: String,
        report: CanonicalMapReconciliationReport
    ) {
        var reports = reports(campaignId: campaignId)
            .filter { $0.runId.caseInsensitiveCompare(runId) != .orderedSame }
        reports.insert(
            CachedMapQualityReport(runId: runId, downloadedAt: Date(), report: report),
            at: 0
        )
        reports = Array(reports.prefix(12))
        if let data = try? JSONEncoder().encode(reports) {
            UserDefaults.standard.set(data, forKey: key(campaignId: campaignId))
        }
    }
}

struct CanonicalTownhouseUnit: Codable, Sendable {
    let id: String
    let parentBuildingId: String?
    let addressId: String?
    let unitNumber: String?
    let unitIndex: Int?
    let stableKey: String?
    let splitVersion: String?
    let splitSignature: String?
    let lifecycleState: String?

    enum CodingKeys: String, CodingKey {
        case id
        case parentBuildingId = "parent_building_id"
        case addressId = "address_id"
        case unitNumber = "unit_number"
        case unitIndex = "unit_index"
        case stableKey = "stable_key"
        case splitVersion = "split_version"
        case splitSignature = "split_signature"
        case lifecycleState = "lifecycle_state"
    }
}

struct CanonicalCampaignMapLayerFetchedAt: Codable, Sendable {
    let addresses: String?
    let buildings: String?
    let parcels: String?
    let roads: String?
}

struct CanonicalCampaignMapBundle: Codable, Sendable {
    let campaignId: String
    let assetSignature: String
    let sourceVersion: String
    let displayModeHint: String?
    let linksStatus: String?
    let addresses: AddressFeatureCollection
    let buildings: BuildingFeatureCollection
    let parcels: ParcelFeatureCollection
    let roads: RoadFeatureCollection
    let links: [ClientBuildingAddressLink]
    let addressOrphans: [AnyCodable]?
    let buildingOrphans: [AnyCodable]?
    let buildingUnits: [CanonicalTownhouseUnit]?
    let reconciliation: CanonicalMapReconciliation?
    let reconciliationReport: CanonicalMapReconciliationReport?
    let counts: CanonicalCampaignMapBundleCounts?
    let layerFetchedAt: CanonicalCampaignMapLayerFetchedAt?
    let builtAt: String?
    let expiresAt: String?
    let updatedAt: String?
    var tiles: CanonicalCampaignTiles? = nil
    var canonicalSignature: String? = nil
    var storageFormat: String? = nil

    enum CodingKeys: String, CodingKey {
        case campaignId = "campaign_id"
        case assetSignature = "asset_signature"
        case sourceVersion = "source_version"
        case displayModeHint = "display_mode_hint"
        case linksStatus = "links_status"
        case addresses
        case buildings
        case parcels
        case roads
        case links
        case addressOrphans = "address_orphans"
        case buildingOrphans = "building_orphans"
        case buildingUnits = "building_units"
        case reconciliation
        case reconciliationReport = "reconciliation_report"
        case counts
        case layerFetchedAt = "layer_fetched_at"
        case builtAt = "built_at"
        case expiresAt = "expires_at"
        case updatedAt = "updated_at"
        case tiles
        case canonicalSignature = "canonical_signature"
        case storageFormat = "schema"
    }
}

enum CampaignMapBundleFetchResult: Sendable {
    case notModified
    case bundle(CanonicalCampaignMapBundle)
}

/// Service for fetching and managing building-address links
final class BuildingLinkService {
    static let shared = BuildingLinkService()
    
    private let supabaseClient: SupabaseClient
    private let baseURL: String
    private let campaignRepository = CampaignRepository.shared
    private let outboxRepository = OutboxRepository.shared
    private let buildingFetchDeduper = BuildingFetchDeduper()
    private let mapBundleFetchDeduper = MapBundleFetchDeduper()
    private let reconciliationETagStore = ReconciliationETagStore()
    
    private init() {
        self.supabaseClient = SupabaseManager.shared.client
        self.baseURL = Config.backendAPIURL.absoluteString.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
    }
    
    // MARK: - Fetch Buildings (from S3 via API)
    
    /// Fetches building GeoJSON for a campaign from S3 snapshot
    func fetchBuildings(campaignId: String) async throws -> [BuildingFeature] {
        if let cachedFeatures = await freshCachedBuildingsFromBundle(campaignId: campaignId) {
            return cachedFeatures
        }

        if let recentFeatures = await buildingFetchDeduper.recentResult(for: campaignId) {
            print(
                "🔗 [BuildingLinkService] Reusing recent buildings fetch for campaign: \(campaignId) " +
                "features=\(recentFeatures.count)"
            )
            return recentFeatures
        }

        let taskResult = await buildingFetchDeduper.task(for: campaignId) { [self] in
            Task { [self] in
                try await fetchBuildingsUncoalesced(campaignId: campaignId)
            }
        }

        if taskResult.isExisting {
            print("🔗 [BuildingLinkService] Coalescing in-flight buildings fetch for campaign: \(campaignId)")
        }

        do {
            let features = try await taskResult.task.value
            await buildingFetchDeduper.remember(features, for: campaignId)
            if !taskResult.isExisting {
                await buildingFetchDeduper.clear(for: campaignId)
            }
            return features
        } catch {
            if !taskResult.isExisting {
                await buildingFetchDeduper.clear(for: campaignId)
            }
            throw error
        }
    }

    private func freshCachedBuildingsFromBundle(campaignId: String) async -> [BuildingFeature]? {
        guard let cachedBundle = await campaignRepository.getCampaignMapBundle(campaignId: campaignId),
              let metadata = cachedBundle.metadata,
              metadata.hasUsableFreshCanonicalBundle,
              !cachedBundle.addresses.features.isEmpty,
              !cachedBundle.buildings.features.isEmpty else {
            return nil
        }

        let polygonCount = Self.polygonBuildingCount(in: cachedBundle.buildings.features)
        guard polygonCount > 0 else { return nil }
        print(
            "🧪 [MAP_DEBUG] buildings_geojson_network_skipped campaign=\(campaignId) " +
            "reason=fresh_canonical_bundle cached=\(cachedBundle.buildings.features.count) renderable=\(polygonCount)"
        )
        return cachedBundle.buildings.features
    }

    private func freshCachedAddressesFromBundle(
        campaignId: String,
        caller: String
    ) async -> AddressFeatureCollection? {
        guard let cachedBundle = await campaignRepository.getCampaignMapBundle(campaignId: campaignId),
              let metadata = cachedBundle.metadata,
              metadata.hasUsableFreshCanonicalBundle,
              !cachedBundle.addresses.features.isEmpty else {
            return nil
        }

        print(
            "🧪 [MAP_DEBUG] addresses_geojson_network_skipped campaign=\(campaignId) " +
            "reason=fresh_canonical_bundle caller=\(caller) cached=\(cachedBundle.addresses.features.count) " +
            "hasLocalBundle=true bundleFresh=\(metadata.isFresh) canonicalRefresh=local_cache " +
            "linksStatus=\(metadata.linksStatus ?? "unknown")"
        )
        return cachedBundle.addresses
    }

    private func freshCachedLinksFromBundle(
        campaignId: String,
        caller: String
    ) async -> [BuildingAddressLink]? {
        guard let metadata = await campaignRepository.getCampaignMapBundleMetadata(campaignId: campaignId),
              metadata.hasUsableFreshCanonicalBundle else {
            return nil
        }

        let cachedLinks = await campaignRepository.getBuildingAddressLinks(campaignId: campaignId)
        if !cachedLinks.isEmpty {
            print(
                "🧪 [MAP_DEBUG] building_links_fetch_skipped campaign=\(campaignId) " +
                "reason=canonical_bundle_links_ready caller=\(caller) cached=\(cachedLinks.count) " +
                "hasLocalBundle=true bundleFresh=\(metadata.isFresh) canonicalRefresh=local_cache " +
                "linksStatus=\(metadata.linksStatus ?? "unknown")"
            )
            return cachedLinks
        }

        if metadata.cachedLinkCount == 0 {
            print(
                "🧪 [MAP_DEBUG] building_links_fetch_skipped campaign=\(campaignId) " +
                "reason=canonical_bundle_links_ready_empty caller=\(caller) cached=0 expected=0 " +
                "hasLocalBundle=true bundleFresh=\(metadata.isFresh) canonicalRefresh=local_cache " +
                "linksStatus=\(metadata.linksStatus ?? "unknown")"
            )
            return []
        }

        return nil
    }

    private func fetchBuildingsUncoalesced(campaignId: String) async throws -> [BuildingFeature] {
        let bundle = try await loadCanonicalBundleForMapLayerCaller(campaignId: campaignId, caller: "fetchBuildings")
        let features = bundle.buildings.features
        guard !features.isEmpty else {
            print("📦 [BuildingLinkService] Canonical bundle has no building features for campaign \(campaignId)")
            throw BuildingLinkError.fetchFailed
        }
        print(
            "🧪 [MAP_DEBUG] buildings_geojson_network_skipped campaign=\(campaignId) " +
            "reason=canonical_bundle_only cached=\(features.count) renderable=\(Self.polygonBuildingCount(in: features))"
        )
        return features
    }

    private func encodedPathComponent(_ value: String) -> String {
        // Encode ':' so Overture ids (overture:building:{uuid}) survive proxies and Next.js routing.
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.addingPercentEncoding(withAllowedCharacters: allowed) ?? trimmed
    }

    private func embeddedBuildingUUID(from buildingId: String) -> String? {
        let pattern = #"[0-9a-f]{8}-[0-9a-f]{4}-[1-5][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}"#
        guard let range = buildingId.range(of: pattern, options: [.regularExpression, .caseInsensitive]) else {
            return nil
        }
        return String(buildingId[range])
    }

    private static func polygonBuildingCount(in features: [BuildingFeature]) -> Int {
        features.filter { feature in
            let geometryType = feature.geometry.type.lowercased()
            return geometryType == "polygon" || geometryType == "multipolygon"
        }.count
    }

    /// Fetches campaign address GeoJSON from the backend. The backend returns DB/RPC addresses first,
    /// and falls back to the Silver snapshot only for non-Gold campaigns with no DB rows.
    func fetchCampaignAddresses(campaignId: String) async throws -> AddressFeatureCollection {
        if let cachedAddresses = await freshCachedAddressesFromBundle(
            campaignId: campaignId,
            caller: "BuildingLinkService.fetchCampaignAddresses"
        ) {
            return cachedAddresses
        }
        let bundle = try await loadCanonicalBundleForMapLayerCaller(campaignId: campaignId, caller: "fetchCampaignAddresses")
        guard !bundle.addresses.features.isEmpty else {
            print("📦 [BuildingLinkService] Canonical bundle has no address features for campaign \(campaignId)")
            throw BuildingLinkError.fetchFailed
        }
        print(
            "🧪 [MAP_DEBUG] addresses_geojson_network_skipped campaign=\(campaignId) " +
            "reason=canonical_bundle_only caller=BuildingLinkService.fetchCampaignAddresses cached=\(bundle.addresses.features.count)"
        )
        return bundle.addresses
    }

    /// Fetches campaign parcel polygons from the backend S3/PMTiles scoped endpoint.
    func fetchCampaignParcels(campaignId: String) async throws -> ParcelFeatureCollection {
        let bundle = try await loadCanonicalBundleForMapLayerCaller(campaignId: campaignId, caller: "fetchCampaignParcels")
        print(
            "🧪 [MAP_DEBUG] parcels_geojson_network_skipped campaign=\(campaignId) " +
            "reason=canonical_bundle_only cached=\(bundle.parcels.features.count)"
        )
        return bundle.parcels
    }

    private func loadCanonicalBundleForMapLayerCaller(
        campaignId: String,
        caller: String
    ) async throws -> OfflineCampaignMapBundle {
        if let cachedBundle = await campaignRepository.getCampaignMapBundle(campaignId: campaignId),
           let metadata = cachedBundle.metadata,
           metadata.hasUsableFreshCanonicalBundle {
            print(
                "🧪 [MAP_DEBUG] legacy_geojson_replaced_with_bundle campaign=\(campaignId) " +
                "caller=\(caller) source=local_cache signature=\(metadata.assetSignature ?? "none")"
            )
            return cachedBundle
        }

        guard NetworkMonitor.shared.isOnline else {
            if let cachedBundle = await campaignRepository.getCampaignMapBundle(campaignId: campaignId) {
                print(
                    "📴 [BuildingLinkService] Loaded canonical bundle for \(caller) while offline " +
                    "campaign=\(campaignId)"
                )
                return cachedBundle
            }
            throw BuildingLinkError.fetchFailed
        }

        let localSignature = await campaignRepository
            .getCampaignMapBundleMetadata(campaignId: campaignId)?
            .assetSignature
        let result = try await fetchCanonicalCampaignMapBundle(
            campaignId: campaignId,
            localSignature: localSignature
        )

        switch result {
        case .notModified:
            if let cachedBundle = await campaignRepository.getCampaignMapBundle(campaignId: campaignId) {
                print(
                    "🧪 [MAP_DEBUG] legacy_geojson_replaced_with_bundle campaign=\(campaignId) " +
                    "caller=\(caller) source=304_cache signature=\(localSignature ?? "none")"
                )
                return cachedBundle
            }
            throw BuildingLinkError.fetchFailed
        case .bundle(let bundle):
            guard await campaignRepository.replaceCampaignMapBundle(campaignId: campaignId, bundle: bundle),
                  let cachedBundle = await campaignRepository.getCampaignMapBundle(campaignId: campaignId) else {
                throw BuildingLinkError.fetchFailed
            }
            print(
                "🧪 [MAP_DEBUG] legacy_geojson_replaced_with_bundle campaign=\(campaignId) " +
                "caller=\(caller) source=canonical_200 signature=\(bundle.assetSignature)"
            )
            return cachedBundle
        }
    }

    func fetchCanonicalCampaignMapBundle(
        campaignId: String,
        localSignature: String?,
        allowPreparingTilesFallback: Bool = false,
        onTilesReady: (@Sendable (CanonicalCampaignTiles) async -> Void)? = nil
    ) async throws -> CampaignMapBundleFetchResult {
        let key = MapBundleFetchDeduper.key(
            campaignId, localSignature, allowPreparingTilesFallback: allowPreparingTilesFallback
        )
        let taskResult = await mapBundleFetchDeduper.task(
            for: key,
            onTilesReady: onTilesReady
        ) { [self] in
            Task { [self] in
                try await fetchCanonicalCampaignMapBundleUncoalesced(
                    campaignId: campaignId,
                    localSignature: localSignature,
                    allowPreparingTilesFallback: allowPreparingTilesFallback,
                    onTilesReady: { [mapBundleFetchDeduper] tiles in
                        await mapBundleFetchDeduper.publish(tiles, for: key)
                    }
                )
            }
        }

        if taskResult.isExisting {
            print(
                "🧪 [MAP_DEBUG] canonical_map_bundle_coalesced campaign=\(campaignId) " +
                "signature=\(localSignature ?? "none")"
            )
        }

        do {
            let result = try await taskResult.task.value
            if !taskResult.isExisting {
                await mapBundleFetchDeduper.clear(for: key)
            }
            return result
        } catch {
            if !taskResult.isExisting {
                await mapBundleFetchDeduper.clear(for: key)
            }
            throw error
        }
    }

    private func fetchCanonicalCampaignMapBundleUncoalesced(
        campaignId: String,
        localSignature: String?,
        preferTiles: Bool = true,
        tileAttempt: Int = 0,
        allowPreparingTilesFallback: Bool = false,
        onTilesReady: (@Sendable (CanonicalCampaignTiles) async -> Void)? = nil
    ) async throws -> CampaignMapBundleFetchResult {
        let encodedCampaignId = encodedPathComponent(campaignId)
        var mapBundleBaseURL = baseURL
        #if DEBUG
        let diagnosticEnvironment = ProcessInfo.processInfo.environment
        if campaignId.lowercased() == "0934c3ac-b179-413a-9fe2-7c2f1f1dcf23",
           let stageURL = diagnosticEnvironment["WOLFGRID_MAP_TEST_URL"], !stageURL.isEmpty {
            mapBundleBaseURL = stageURL
        }
        #endif
        guard var components = URLComponents(string: "\(mapBundleBaseURL)/api/campaigns/\(encodedCampaignId)/map-bundle") else {
            throw BuildingLinkError.invalidURL
        }
        if let signature = localSignature?.trimmingCharacters(in: .whitespacesAndNewlines),
           !signature.isEmpty {
            components.queryItems = [URLQueryItem(name: "signature", value: signature)]
        }
        if preferTiles {
            components.queryItems = (components.queryItems ?? []) + [
                URLQueryItem(name: "format", value: "tiles-v3"), URLQueryItem(name: "platform", value: "ios")
            ]
        }
        #if DEBUG
        if mapBundleBaseURL != baseURL, let share = diagnosticEnvironment["WOLFGRID_MAP_TEST_SHARE"], !share.isEmpty,
           var access = URLComponents(string: mapBundleBaseURL) {
            access.queryItems = [URLQueryItem(name: "_vercel_share", value: share)]
            if let accessURL = access.url { _ = try await URLSession.shared.data(from: accessURL) }
        }
        #endif
        guard let url = components.url else {
            throw BuildingLinkError.invalidURL
        }

        print("🧪 [MAP_DEBUG] canonical_map_bundle_fetch_start campaign=\(campaignId) signature=\(localSignature ?? "none")")
        let requestTrace = PerfTrace.begin("campaign_open", "map_bundle_http", fields: ["campaign": campaignId])
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await authorizedDataRequest(
                url: url,
                timeoutInterval: 90,
                suppressHTTPWarning: true
            )
        } catch {
            requestTrace.end(status: "error", fields: ["error": error.localizedDescription])
            throw error
        }
        guard let httpResponse = response as? HTTPURLResponse else {
            requestTrace.end(status: "invalid_response")
            throw BuildingLinkError.fetchFailed
        }
        requestTrace.end(status: "received", fields: [
            "httpStatus": httpResponse.statusCode,
            "bytes": data.count,
            "serverTiming": httpResponse.value(forHTTPHeaderField: "Server-Timing") ?? "unavailable"
        ])

        if preferTiles && httpResponse.statusCode == 409 {
            let status = (try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["status"] as? String
            if status == "disabled" || status == "unavailable" && !(String(data: data, encoding: .utf8)?.contains("tiles-v3") ?? false) {
                // Existing campaigns are deliberately outside the no-backfill rollout.
                return try await fetchCanonicalCampaignMapBundleUncoalesced(campaignId: campaignId,
                    localSignature: localSignature, preferTiles: false, onTilesReady: onTilesReady)
            }
            if status == "preparing", allowPreparingTilesFallback, localSignature == nil, tileAttempt == 0 {
                // Fresh campaigns already have a canonical field bundle when the tile worker starts.
                // Use it for first draw, then let the regular refresh path adopt the completed package.
                do {
                    let initialMap = try await fetchCanonicalCampaignMapBundleUncoalesced(
                        campaignId: campaignId, localSignature: nil, preferTiles: false
                    )
                    if case .bundle(let bundle) = initialMap,
                       bundle.campaignId.caseInsensitiveCompare(campaignId) == .orderedSame,
                       !bundle.addresses.features.isEmpty || !bundle.buildings.features.isEmpty || !bundle.parcels.features.isEmpty {
                        PerfTrace.event("campaign_open", "first_draw_canonical_fallback", fields: ["campaign": campaignId])
                        return initialMap
                    }
                } catch {
                    try Task.checkCancellation()
                    print("⚠️ [MAP_DEBUG] First-draw canonical fallback failed campaign=\(campaignId) error=\(error.localizedDescription)")
                }
            }
            // A usable cached map can remain on screen while a replacement is
            // prepared; avoid keeping a rapid retry loop running for minutes.
            // Keep roughly the same readiness window for a first download,
            // but back off instead of making 90 requests two seconds apart.
            let maxTileAttempts = localSignature == nil ? 20 : 3
            if status == "preparing", tileAttempt < maxTileAttempts {
                let retrySeconds = localSignature == nil ? min(10, 2 + tileAttempt * 2) : 2
                try await Task.sleep(for: .seconds(retrySeconds))
                try Task.checkCancellation()
                return try await fetchCanonicalCampaignMapBundleUncoalesced(campaignId: campaignId,
                    localSignature: localSignature, tileAttempt: tileAttempt + 1, onTilesReady: onTilesReady)
            }
            throw CampaignTileReadinessError(status: status ?? "unavailable")
        }
        if httpResponse.statusCode == 304 {
            print("🧪 [MAP_DEBUG] canonical_map_bundle_not_modified campaign=\(campaignId)")
            return .notModified
        }

        guard httpResponse.statusCode == 200 else {
            let body = String(data: data, encoding: .utf8) ?? ""
            let preview = body.count > 300 ? String(body.prefix(300)) + "…" : body
            print("⚠️ [BuildingLinkService] GET map-bundle HTTP \(httpResponse.statusCode). Body: \(preview)")
            throw BuildingLinkError.fetchFailed
        }

        let decodeTrace = PerfTrace.begin("campaign_open", "map_bundle_decode", fields: [
            "campaign": campaignId, "bytes": data.count
        ])
        let bundle: CanonicalCampaignMapBundle
        do {
            let schema = (try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["schema"] as? String
            if schema == "tiles-v3" {
                let compact = try Self.decodeCompactCampaignMapBundle(data, campaignId: campaignId)
                await onTilesReady?(compact.tiles)
                let session = try await supabaseClient.auth.session
                let userId = session.user.id
                let workspaceId = await MainActor.run { WorkspaceContext.shared.workspaceId }
                let geometryTrace = PerfTrace.begin("campaign_open", "exact_geometry", fields: ["campaign": campaignId])
                let geometryURL: URL
                do {
                    geometryURL = try await CanonicalTilePackageStore.shared.downloadExactGeometry(compact.tiles)
                    geometryTrace.end(status: "ready")
                } catch {
                    geometryTrace.end(status: "error")
                    throw error
                }
                try Task.checkCancellation()
                guard try await supabaseClient.auth.session.user.id == userId,
                      await MainActor.run(body: { WorkspaceContext.shared.workspaceId }) == workspaceId else {
                    throw CancellationError()
                }
                let indexTrace = PerfTrace.begin("campaign_open", "compact_index", fields: ["campaign": campaignId])
                let index: CanonicalCompactFieldIndex
                do {
                    index = try await CanonicalCompactCampaignStore.shared.save(data: data, campaignId: campaignId,
                        userId: userId.uuidString, workspaceId: workspaceId?.uuidString, geometryURL: geometryURL)
                    indexTrace.end(status: "ready")
                } catch {
                    indexTrace.end(status: "error")
                    throw error
                }
                let snapshotTrace = PerfTrace.begin("campaign_open", "field_snapshot", fields: ["campaign": campaignId])
                do {
                    bundle = try index.fieldBundle()
                    snapshotTrace.end(status: "ready")
                } catch {
                    snapshotTrace.end(status: "error")
                    throw error
                }
                CanonicalTileHTTP.shared.registerIfPresent(compact.tiles)
            } else {
                bundle = try JSONDecoder().decode(CanonicalCampaignMapBundle.self, from: data)
            }
            decodeTrace.end(status: "success")
        } catch {
            decodeTrace.end(status: "error")
            print(
                "❌ [BuildingLinkService] map-bundle decode failed campaign=\(campaignId) " +
                "error=\(String(reflecting: error))"
            )
            throw error
        }
        print(
            "🧪 [MAP_DEBUG] canonical_map_bundle_loaded campaign=\(campaignId) " +
            "buildings=\(bundle.buildings.features.count) addresses=\(bundle.addresses.features.count) " +
            "parcels=\(bundle.parcels.features.count) links=\(bundle.links.count) status=\(bundle.linksStatus ?? "unknown")"
        )
        return .bundle(bundle)
    }

    /// Fetch compact field metadata independently of the legacy bundle. A 409
    /// means this campaign has not been opted into compact tiles yet.
    func fetchCompactCampaignMapBundle(campaignId: String) async throws -> (Data, CanonicalCompactCampaign)? {
        let encodedCampaignId = encodedPathComponent(campaignId)
        guard var components = URLComponents(string: "\(baseURL)/api/campaigns/\(encodedCampaignId)/map-bundle") else {
            throw BuildingLinkError.invalidURL
        }
        components.queryItems = [URLQueryItem(name: "format", value: "tiles-v3"),
                                 URLQueryItem(name: "platform", value: "ios")]
        guard let url = components.url else { throw BuildingLinkError.invalidURL }
        let (data, response) = try await authorizedDataRequest(url: url, timeoutInterval: 30, suppressHTTPWarning: true)
        guard let response = response as? HTTPURLResponse else { throw BuildingLinkError.fetchFailed }
        if response.statusCode == 409 { return nil }
        guard response.statusCode == 200 else { throw BuildingLinkError.fetchFailed }
        return (data, try Self.decodeCompactCampaignMapBundle(data, campaignId: campaignId))
    }

    static func decodeCompactCampaignMapBundle(_ data: Data, campaignId: String) throws -> CanonicalCompactCampaign {
        let compact = try JSONDecoder().decode(CanonicalCompactCampaign.self, from: data)
        guard compact.schema == "tiles-v3", compact.campaignId.caseInsensitiveCompare(campaignId) == .orderedSame,
              compact.tiles.geometryPack != nil else { throw BuildingLinkError.fetchFailed }
        return compact
    }

    func fetchCampaignReconciliationStatus(campaignId: String) async throws -> CanonicalMapReconciliation? {
        let encodedCampaignId = encodedPathComponent(campaignId)
        guard let url = URL(string: "\(baseURL)/api/campaigns/\(encodedCampaignId)/reconciliation") else {
            throw BuildingLinkError.invalidURL
        }
        var headers: [String: String] = [:]
        if let etag = await reconciliationETagStore.value(for: campaignId) {
            headers["If-None-Match"] = etag
        }
        let (data, response) = try await authorizedDataRequest(
            url: url,
            timeoutInterval: 15,
            suppressHTTPWarning: true,
            additionalHeaders: headers
        )
        guard let httpResponse = response as? HTTPURLResponse else {
            throw BuildingLinkError.fetchFailed
        }
        if httpResponse.statusCode == 304 {
            return nil
        }
        try ensureSuccessfulResponse(response, data: data, logFailures: false)
        if let etag = httpResponse.value(forHTTPHeaderField: "ETag"), !etag.isEmpty {
            await reconciliationETagStore.remember(etag, for: campaignId)
        }
        return try JSONDecoder().decode(CanonicalMapReconciliation.self, from: data)
    }

    /// Publishes locally generated auto-links for debug/manual repair clients only.
    func publishClientGeneratedLinks(
        campaignId: String,
        links: [ClientBuildingAddressLink],
        assetSignature: String
    ) async throws {
        // DISABLED in production. See: flyr-linking-restructure task 3
        #if DEBUG
        guard !links.isEmpty else { return }
        guard Self.isClientGeneratedLinkPublishingEnabled else {
            print("🧪 [MAP_DEBUG] client_link_publish_skipped campaign=\(campaignId) reason=debug_opt_in_disabled links=\(links.count)")
            return
        }
        guard let url = URL(string: "\(baseURL)/api/campaigns/\(campaignId)/client-links") else {
            throw BuildingLinkError.invalidURL
        }

        let body = ClientGeneratedLinksPublishRequest(
            assetSignature: assetSignature,
            links: links.map {
                ClientGeneratedLinkPayload(
                    buildingId: $0.buildingId,
                    addressId: $0.addressId,
                    matchType: $0.matchType,
                    confidence: $0.confidence,
                    distanceMeters: $0.distanceMeters
                )
            }
        )
        let data = try JSONEncoder().encode(body)
        let (responseData, response) = try await authorizedDataRequest(url: url, method: "POST", body: data)
        try ensureSuccessfulResponse(response, data: responseData)
        print("☁️ [BuildingLinkService] Published \(links.count) client-generated campaign links")
        #else
        return
        #endif
    }

    private static var isClientGeneratedLinkPublishingEnabled: Bool {
        let rawValue = (Bundle.main.object(forInfoDictionaryKey: "FLYR_ENABLE_CLIENT_LINK_PUBLISH") as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        return rawValue == "true" || rawValue == "1" || rawValue == "yes"
    }

    private struct ClientGeneratedLinksPublishRequest: Encodable {
        let assetSignature: String
        let links: [ClientGeneratedLinkPayload]

        enum CodingKeys: String, CodingKey {
            case assetSignature = "asset_signature"
            case links
        }
    }

    private struct ClientGeneratedLinkPayload: Encodable {
        let buildingId: String
        let addressId: String
        let matchType: String
        let confidence: Double
        let distanceMeters: Double

        enum CodingKeys: String, CodingKey {
            case buildingId = "building_id"
            case addressId = "address_id"
            case matchType = "match_type"
            case confidence
            case distanceMeters = "distance_meters"
        }
    }

    // MARK: - Fetch Links (from Supabase)

    /// Only untouched geometry placeholders may be superseded by a real campaign
    /// address. Restrict this read to the owner, whose contact visibility is complete.
    /// Any unavailable protection data fails closed at the caller.
    func fetchUnusedGeometryStopIDs(campaignId: String) async throws -> Set<UUID> {
        struct Owner: Decodable { let owner_id: UUID }
        struct Stop: Decodable { let id: UUID; let house_number: String?; let street_name: String?; let match_source: String? }
        struct Reference: Decodable { let campaign_address_id: UUID }
        struct Contact: Decodable { let address_id: UUID? }
        let user = try await supabaseClient.auth.session.user.id
        let owner: Owner = try await supabaseClient.from("campaigns").select("owner_id")
            .eq("id", value: campaignId).single().execute().value
        guard owner.owner_id == user else { return [] }
        var stops: [Stop] = []
        while true {
            let page: [Stop] = try await supabaseClient.from("campaign_addresses")
                .select("id,house_number,street_name,match_source").eq("campaign_id", value: campaignId)
                .like("gers_id", pattern: "synthetic:geometry-target:%").eq("revision", value: 0)
                .is("assignment_id", value: nil).is("deleted_at", value: nil)
                .order("id").range(from: stops.count, to: stops.count + 999).execute().value
            stops.append(contentsOf: page)
            if page.count < 1000 { break }
        }
        var ids = Set(stops.filter {
            ($0.house_number ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
            ($0.street_name ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
            !($0.match_source ?? "").lowercased().contains("manual")
        }.map(\.id))
        guard !ids.isEmpty else { return [] }
        let links = try await fetchFarmLiveLinkEvidence(campaignId: campaignId)
        ids.subtract(links.filter { !$0.canRepair }.compactMap { UUID(uuidString: $0.addressID) })
        // Bound every query below the PostgREST row limit. One reference is
        // enough to protect a stop, so paging checks all rows before accepting it.
        for table in ["campaign_home_events", "address_statuses"] {
            var offset = 0
            while true {
                let page: [Reference] = try await supabaseClient.from(table).select("campaign_address_id")
                    .eq("campaign_id", value: campaignId).order("campaign_address_id")
                    .range(from: offset, to: offset + 999).execute().value
                ids.subtract(page.map(\.campaign_address_id))
                if page.count < 1000 { break }
                offset += page.count
            }
        }
        // Include legacy contacts too; they can predate campaign_contacts.
        for table in ["campaign_contacts", "contacts"] {
            let candidates = Array(ids)
            for offset in stride(from: 0, to: candidates.count, by: 100) {
                let chunk = candidates[offset..<min(offset + 100, candidates.count)].map { $0.uuidString }
                var start = 0
                while true {
                    let page: [Contact] = try await supabaseClient.from(table).select("address_id")
                        .in("address_id", values: chunk).order("id")
                        .range(from: start, to: start + 999).execute().value
                    ids.subtract(page.compactMap(\.address_id))
                    if page.count < 1000 { break }
                    start += page.count
                }
            }
        }
        guard try await supabaseClient.auth.session.user.id == user else { throw CancellationError() }
        return ids
    }

    /// A pin may adopt an unused imported row's geometry while retaining the
    /// pin's own history. Check the owner-visible sources before hiding that row.
    func fetchUnusedAddressIDs(campaignId: String, candidates: Set<UUID>) async throws -> Set<UUID> {
        guard !candidates.isEmpty else { return [] }
        struct Owner: Decodable { let owner_id: UUID }
        struct Address: Decodable {
            let id: UUID
            let visited: Bool?
            let contact_name: String?
            let product_interest: String?
            let follow_up_date: String?
            let raw_transcript: String?
            let ai_summary: String?
            let lead_status: String?
            var hasActivity: Bool {
                visited == true || [contact_name, product_interest, follow_up_date, raw_transcript, ai_summary]
                    .contains { $0?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false } ||
                !["", "new"].contains(lead_status?.lowercased() ?? "")
            }
        }
        struct Reference: Decodable { let campaign_address_id: UUID }
        struct Contact: Decodable { let address_id: UUID? }
        let user = try await supabaseClient.auth.session.user.id
        let owner: Owner = try await supabaseClient.from("campaigns").select("owner_id")
            .eq("id", value: campaignId).single().execute().value
        guard owner.owner_id == user else { return [] }
        var unused = Set<UUID>()
        let sorted = candidates.sorted { $0.uuidString < $1.uuidString }
        for offset in stride(from: 0, to: sorted.count, by: 100) {
            try Task.checkCancellation()
            let chunk = sorted[offset..<min(offset + 100, sorted.count)].map { $0.uuidString }
            let rows: [Address] = try await supabaseClient.from("campaign_addresses")
                .select("id,visited,contact_name,product_interest,follow_up_date,raw_transcript,ai_summary,lead_status")
                .eq("campaign_id", value: campaignId).in("id", values: chunk)
                .eq("revision", value: 0).is("assignment_id", value: nil).is("deleted_at", value: nil)
                .execute().value
            unused.formUnion(rows.filter { !$0.hasActivity }.map(\.id))
            for table in ["campaign_home_events", "address_statuses"] {
                var start = 0
                while true {
                    let page: [Reference] = try await supabaseClient.from(table).select("campaign_address_id")
                        .eq("campaign_id", value: campaignId).in("campaign_address_id", values: chunk)
                        .order("campaign_address_id").range(from: start, to: start + 999).execute().value
                    unused.subtract(page.map(\.campaign_address_id))
                    if page.count < 1000 { break }
                    start += page.count
                }
            }
            for table in ["campaign_contacts", "contacts", "qr_codes"] {
                var start = 0
                while true {
                    let page: [Contact] = try await supabaseClient.from(table).select("address_id")
                        .in("address_id", values: chunk).order("id")
                        .range(from: start, to: start + 999).execute().value
                    unused.subtract(page.compactMap(\.address_id))
                    if page.count < 1000 { break }
                    start += page.count
                }
            }
        }
        let links = try await fetchFarmLiveLinkEvidence(campaignId: campaignId)
        unused.subtract(links.filter { !$0.canRepair }.compactMap { UUID(uuidString: $0.addressID) })
        guard try await supabaseClient.auth.session.user.id == user else { throw CancellationError() }
        return unused
    }

    /// Fetch protection metadata without relying on stripped or stale bundle caches.
    func fetchFarmLiveLinkEvidence(campaignId: String) async throws -> [FarmLiveLinkEvidence] {
        var rows: [FarmLiveLinkEvidence] = []
        while true {
            try Task.checkCancellation()
            let page: [FarmLiveLinkEvidence] = try await supabaseClient.from("building_address_links")
                .select("address_id,link_source,user_confirmed,locked")
                .eq("campaign_id", value: campaignId).order("address_id")
                .range(from: rows.count, to: rows.count + 999).execute().value
            rows.append(contentsOf: page)
            if page.count < 1000 { return rows }
        }
    }

    /// Get all building-address links for a campaign
    func fetchLinks(campaignId: String) async throws -> [BuildingAddressLink] {
        if let cachedLinks = await freshCachedLinksFromBundle(
            campaignId: campaignId,
            caller: "BuildingLinkService.fetchLinks"
        ) {
            return cachedLinks
        }

        print("🔗 [BuildingLinkService] Fetching links for campaign: \(campaignId)")

        let rawLinks: [RawBuildingAddressLink] = try await supabaseClient
            .from("building_address_links")
            .select("*")
            .eq("campaign_id", value: campaignId)
            .execute()
            .value

        guard !rawLinks.isEmpty else {
            print("✅ [BuildingLinkService] Fetched 0 links")
            return []
        }

        let buildingIds = Array(Set(rawLinks.map(\.buildingId)))
        let buildingRows: [BuildingIdentityRow] = try await supabaseClient
            .from("buildings")
            .select("id, gers_id")
            .in("id", values: buildingIds)
            .execute()
            .value

        let publicIdsByRowId = Dictionary(
            uniqueKeysWithValues: buildingRows.map { row in
                (row.id.lowercased(), (row.gersId?.isEmpty == false ? row.gersId! : row.id))
            }
        )

        let links = Self.deduplicateLinksByAddress(rawLinks).map { link in
            let normalizedBuildingId =
                publicIdsByRowId[link.buildingId.lowercased()] ?? link.buildingId
            return BuildingAddressLink(
                id: link.id,
                buildingId: normalizedBuildingId,
                addressId: link.addressId,
                matchType: link.matchType,
                confidence: link.confidence,
                isMultiUnit: link.isMultiUnit,
                unitCount: link.unitCount
            )
        }

        if links.count < rawLinks.count {
            print("✅ [BuildingLinkService] Fetched \(links.count) unique address links (collapsed \(rawLinks.count - links.count) duplicate building assignments)")
        } else {
            print("✅ [BuildingLinkService] Fetched \(links.count) links")
        }
        return links
    }

    private static func deduplicateLinksByAddress(_ links: [RawBuildingAddressLink]) -> [RawBuildingAddressLink] {
        guard links.count > 1 else { return links }

        var orderedAddressIds: [String] = []
        var bestByAddressId: [String: RawBuildingAddressLink] = [:]

        for link in links {
            let addressKey = link.addressId.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            guard !addressKey.isEmpty else { continue }

            if bestByAddressId[addressKey] == nil {
                orderedAddressIds.append(addressKey)
                bestByAddressId[addressKey] = link
                continue
            }

            if linkRank(link) > linkRank(bestByAddressId[addressKey]!) {
                bestByAddressId[addressKey] = link
            }
        }

        return orderedAddressIds.compactMap { bestByAddressId[$0] }
    }

    private static func linkRank(_ link: RawBuildingAddressLink) -> Double {
        let methodScore: Double
        switch link.matchType.lowercased() {
        case "manual":
            methodScore = 5
        case "containment_verified":
            methodScore = 4
        case "point_on_surface":
            methodScore = 3
        case "parcel_verified":
            methodScore = 2
        case "proximity_fallback":
            methodScore = 0
        default:
            methodScore = 1
        }

        return methodScore * 10 + link.confidence
    }
    
    /// Get link for specific building
    func fetchLinkForBuilding(campaignId: String, gersId: String) async throws -> BuildingAddressLink? {
        let links: [BuildingAddressLink] = try await supabaseClient
            .from("building_address_links")
            .select("*")
            .eq("campaign_id", value: campaignId)
            .eq("building_id", value: gersId)
            .execute()
            .value
        
        return links.first
    }
    
    @discardableResult
    func linkAddressToBuilding(
        campaignId: String,
        buildingId: String,
        addressId: UUID,
        coordinate: CLLocationCoordinate2D? = nil
    ) async throws -> BuildingAddressMutationResponse {
        await campaignRepository.upsertBuildingAddressLinkLocally(
            campaignId: campaignId,
            buildingId: buildingId,
            addressId: addressId.uuidString,
            coordinate: coordinate
        )
        let localResponse = BuildingAddressMutationResponse(
            linkedAddressIds: [addressId],
            includesLinkedAddressIds: false
        )

        try await enqueueLinkAddressToBuilding(
            campaignId: campaignId,
            buildingId: buildingId,
            addressId: addressId,
            coordinate: coordinate
        )
        return localResponse
    }

    @discardableResult
    func performRemoteLinkAddressToBuilding(
        campaignId: String,
        buildingId: String,
        addressId: UUID,
        coordinate: CLLocationCoordinate2D? = nil,
        idempotencyKey: String? = nil,
        baseBundleSignature: String? = nil,
        offlineMutation: Bool = false
    ) async throws -> BuildingAddressMutationResponse {
        let normalizedBuildingId = buildingId.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            return try await postLinkAddressToBuilding(
                campaignId: campaignId,
                buildingId: normalizedBuildingId,
                addressId: addressId,
                coordinate: coordinate,
                idempotencyKey: idempotencyKey,
                baseBundleSignature: baseBundleSignature,
                offlineMutation: offlineMutation
            )
        } catch {
            guard shouldRetryLinkWithEmbeddedBuildingUUID(buildingId: normalizedBuildingId, error: error),
                  let embeddedUUID = embeddedBuildingUUID(from: normalizedBuildingId),
                  embeddedUUID.caseInsensitiveCompare(normalizedBuildingId) != .orderedSame else {
                throw error
            }
            print("⚠️ [BuildingLinkService] Link failed for \(normalizedBuildingId); retrying with embedded UUID \(embeddedUUID)")
            return try await postLinkAddressToBuilding(
                campaignId: campaignId,
                buildingId: embeddedUUID,
                addressId: addressId,
                coordinate: coordinate,
                idempotencyKey: idempotencyKey,
                baseBundleSignature: baseBundleSignature,
                offlineMutation: offlineMutation
            )
        }
    }

    private func postLinkAddressToBuilding(
        campaignId: String,
        buildingId: String,
        addressId: UUID,
        coordinate: CLLocationCoordinate2D?,
        idempotencyKey: String?,
        baseBundleSignature: String?,
        offlineMutation: Bool
    ) async throws -> BuildingAddressMutationResponse {
        let encodedCampaignId = encodedPathComponent(campaignId)
        let encodedBuildingId = encodedPathComponent(buildingId)
        let usesResolutionContract = baseBundleSignature?.isEmpty == false
        let endpoint = usesResolutionContract ? "address-resolution" : "addresses"
        guard let url = URL(string: "\(baseURL)/api/campaigns/\(encodedCampaignId)/buildings/\(encodedBuildingId)/\(endpoint)") else {
            throw BuildingLinkError.invalidURL
        }

        var payload: [String: Any] = ["address_id": addressId.uuidString]
        let mutationKey = idempotencyKey ?? UUID().uuidString
        if usesResolutionContract {
            payload["action"] = "confirm_existing"
            payload["base_bundle_signature"] = baseBundleSignature
            payload["idempotency_key"] = mutationKey
            payload["offline_mutation"] = offlineMutation
        }
        if let coordinate {
            payload["longitude"] = coordinate.longitude
            payload["latitude"] = coordinate.latitude
        }
        let data = try JSONSerialization.data(withJSONObject: payload)
        let (responseData, response) = try await authorizedDataRequest(
            url: url,
            method: "POST",
            body: data,
            additionalHeaders: usesResolutionContract
                ? ["Idempotency-Key": mutationKey]
                : [:]
        )
        try ensureSuccessfulResponse(response, data: responseData)
        return try JSONDecoder.supabaseDates.decode(BuildingAddressMutationResponse.self, from: responseData)
    }

    private func shouldRetryLinkWithEmbeddedBuildingUUID(buildingId: String, error: Error) -> Bool {
        guard buildingId.contains(":") else { return false }
        if case ManualShapeServiceError.api(let message) = error {
            let normalized = message.lowercased()
            return normalized.contains("building not found") || normalized.contains("http 404")
        }
        if let linkError = error as? BuildingLinkError {
            if case .fetchFailed = linkError {
                return true
            }
        }
        return false
    }

    func localAddressCandidates(campaignId: String, buildingId: String, seedCoordinate: CLLocationCoordinate2D,
                                radiusMeters: Double, limit: Int) async throws -> BuildingAddressCandidateResponse {
        try await fallbackAddressCandidates(campaignId: campaignId, buildingId: buildingId,
            buildingIdentifiers: [], seedCoordinate: seedCoordinate, radiusMeters: radiusMeters, limit: limit,
            allowRemoteFetch: false, includeLinkedCandidates: true)
    }

    func fetchAddressCandidates(
        campaignId: String,
        buildingId: String,
        buildingIdentifiers: [String] = [],
        radiusMeters: Double = 60,
        limit: Int = 15,
        seedCoordinate: CLLocationCoordinate2D? = nil,
        forceReverseGeocode: Bool = false,
        includeLinkedCandidates: Bool = false
    ) async throws -> BuildingAddressCandidateResponse {
        let trace = PerfTrace.begin("address_picker", "candidate_search", fields: ["building": buildingId])
        defer { trace.end(status: "finished") }
        if forceReverseGeocode, NetworkMonitor.shared.isOnline, let seedCoordinate {
            let geocodeTrace = PerfTrace.begin("address_picker", "direct_reverse_geocode")
            if let candidate = try? await mapboxReverseGeocodeCandidate(at: seedCoordinate) {
                geocodeTrace.end(status: "resolved")
                return BuildingAddressCandidateResponse(
                    buildingId: buildingId, radiusMeters: radiusMeters,
                    trustDecision: AddressCandidateTrustDecision(
                        usedReverseGeocode: true, reason: "client_reverse_geocode",
                        nearestCandidateDistanceMeters: nil, nearestCandidateRejectedReason: nil
                    ), candidates: [candidate]
                )
            }
            geocodeTrace.end(status: "fallback_to_candidate_service")
        }
        // An explicit reverse-geocode request still uses the network. Ordinary
        // nearby choices should be usable immediately from the campaign cache.
        if !forceReverseGeocode, let seedCoordinate {
            let local = try await fallbackAddressCandidates(
                campaignId: campaignId, buildingId: buildingId,
                buildingIdentifiers: buildingIdentifiers, seedCoordinate: seedCoordinate,
                radiusMeters: radiusMeters, limit: limit, allowRemoteFetch: false,
                includeLinkedCandidates: includeLinkedCandidates
            )
            if !local.candidates.isEmpty {
                PerfTrace.event("address_picker", "local_candidates_ready", fields: ["count": local.candidates.count])
                return local
            }
        }
        if !NetworkMonitor.shared.isOnline, let seedCoordinate {
            return try await fallbackAddressCandidates(
                campaignId: campaignId,
                buildingId: buildingId,
                buildingIdentifiers: buildingIdentifiers,
                seedCoordinate: seedCoordinate,
                radiusMeters: radiusMeters,
                limit: limit,
                includeLinkedCandidates: includeLinkedCandidates
            )
        }

        let encodedCampaignId = encodedPathComponent(campaignId)
        let encodedBuildingId = encodedPathComponent(buildingId)
        var components = URLComponents(string: "\(baseURL)/api/campaigns/\(encodedCampaignId)/buildings/\(encodedBuildingId)/address-candidates")
        components?.queryItems = [
            URLQueryItem(name: "radius_m", value: String(Int(radiusMeters.rounded()))),
            URLQueryItem(name: "limit", value: String(limit))
        ]
        if let seedCoordinate {
            components?.queryItems?.append(URLQueryItem(name: "seed_lat", value: String(seedCoordinate.latitude)))
            components?.queryItems?.append(URLQueryItem(name: "seed_lng", value: String(seedCoordinate.longitude)))
        }
        if forceReverseGeocode {
            components?.queryItems?.append(URLQueryItem(name: "force_reverse_geocode", value: "true"))
        }
        if includeLinkedCandidates {
            components?.queryItems?.append(URLQueryItem(name: "include_linked_candidates", value: "true"))
        }
        for identifier in Self.candidateBuildingIdentifiers(for: buildingId, additionalIdentifiers: buildingIdentifiers) {
            components?.queryItems?.append(URLQueryItem(name: "building_identifier", value: identifier))
        }
        guard let url = components?.url else {
            throw BuildingLinkError.invalidURL
        }

        do {
            let (data, response) = try await authorizedDataRequest(url: url, suppressHTTPWarning: true)
            try ensureSuccessfulResponse(response, data: data, logFailures: false)
            let remoteResponse = try JSONDecoder.supabaseDates.decode(BuildingAddressCandidateResponse.self, from: data)
            guard let seedCoordinate else {
                return remoteResponse
            }
            if !remoteResponse.candidates.isEmpty {
                if forceReverseGeocode,
                   !remoteResponse.candidates.contains(where: \.isReverseGeocode),
                   let reverseCandidate = try? await mapboxReverseGeocodeCandidate(at: seedCoordinate) {
                    return responseByAppendingReverseCandidate(
                        reverseCandidate,
                        to: remoteResponse,
                        buildingId: buildingId,
                        radiusMeters: radiusMeters
                    )
                }
                return remoteResponse
            }

            if forceReverseGeocode,
               let reverseCandidate = try? await mapboxReverseGeocodeCandidate(at: seedCoordinate) {
                return BuildingAddressCandidateResponse(
                    buildingId: buildingId,
                    radiusMeters: radiusMeters,
                    trustDecision: AddressCandidateTrustDecision(
                        usedReverseGeocode: true,
                        reason: "client_reverse_geocode",
                        nearestCandidateDistanceMeters: nil,
                        nearestCandidateRejectedReason: nil
                    ),
                    candidates: [reverseCandidate]
                )
            }
            return remoteResponse
        } catch {
            guard let seedCoordinate else {
                throw error
            }

            do {
                let localResponse = try await fallbackAddressCandidates(
                    campaignId: campaignId,
                    buildingId: buildingId,
                    buildingIdentifiers: buildingIdentifiers,
                    seedCoordinate: seedCoordinate,
                    radiusMeters: radiusMeters,
                    limit: limit,
                    includeLinkedCandidates: includeLinkedCandidates
                )
                if forceReverseGeocode,
                   !localResponse.candidates.contains(where: \.isReverseGeocode),
                   let reverseCandidate = try? await mapboxReverseGeocodeCandidate(at: seedCoordinate) {
                    return responseByAppendingReverseCandidate(
                        reverseCandidate,
                        to: localResponse,
                        buildingId: buildingId,
                        radiusMeters: radiusMeters
                    )
                }
                return localResponse
            } catch {
                if forceReverseGeocode,
                   let reverseCandidate = try? await mapboxReverseGeocodeCandidate(at: seedCoordinate) {
                    return BuildingAddressCandidateResponse(
                        buildingId: buildingId,
                        radiusMeters: radiusMeters,
                        trustDecision: AddressCandidateTrustDecision(
                            usedReverseGeocode: true,
                            reason: "client_reverse_geocode_after_server_unavailable",
                            nearestCandidateDistanceMeters: nil,
                            nearestCandidateRejectedReason: nil
                        ),
                        candidates: [reverseCandidate]
                    )
                }
                throw error
            }
        }
    }

    private func fallbackAddressCandidates(
        campaignId: String,
        buildingId: String,
        buildingIdentifiers: [String] = [],
        seedCoordinate: CLLocationCoordinate2D,
        radiusMeters: Double,
        limit: Int,
        allowRemoteFetch: Bool = true,
        includeLinkedCandidates: Bool = false
    ) async throws -> BuildingAddressCandidateResponse {
        let loadedAddresses = await MainActor.run { MapFeaturesService.shared.addresses(for: campaignId) }
        let cachedAddresses: AddressFeatureCollection?
        if let loadedAddresses, !loadedAddresses.features.isEmpty {
            cachedAddresses = loadedAddresses
        } else {
            cachedAddresses = await campaignRepository.getCampaignMapBundle(campaignId: campaignId)?.addresses
        }
        let addressCollection: AddressFeatureCollection
        if let cachedAddresses, !cachedAddresses.features.isEmpty {
            addressCollection = cachedAddresses
        } else if allowRemoteFetch, NetworkMonitor.shared.isOnline {
            addressCollection = try await fetchCampaignAddresses(campaignId: campaignId)
        } else {
            return BuildingAddressCandidateResponse(
                buildingId: buildingId,
                radiusMeters: radiusMeters,
                trustDecision: nil,
                candidates: []
            )
        }

        let localLinks = await campaignRepository.getBuildingAddressLinks(campaignId: campaignId)
        let currentBuildingIdentifiers = Self.candidateBuildingIdentifiers(
            for: buildingId,
            additionalIdentifiers: buildingIdentifiers
        )
        let linkedAddressIds = Set(
            (localLinks.isEmpty && allowRemoteFetch && NetworkMonitor.shared.isOnline
                ? ((try? await fetchLinks(campaignId: campaignId)) ?? [])
                : localLinks)
                .filter { link in
                    if !includeLinkedCandidates { return true }
                    return currentBuildingIdentifiers.contains(link.buildingId.trimmingCharacters(in: .whitespacesAndNewlines).lowercased())
                }
                .map { $0.addressId.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
        )
        let directlyLinkedAddressIds = Self.directlyLinkedAddressIds(
            in: addressCollection,
            buildingIdentifiers: includeLinkedCandidates ? currentBuildingIdentifiers : nil
        )
        let activeOrphansByAddressId = Dictionary(
            await campaignRepository.getAddressOrphans(campaignId: campaignId)
                .filter { orphan in
                    let status = orphan.status?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                    return status == nil || status == "pending" || status == "pending_review" || status == "ambiguous_match"
                }
                .sorted { lhs, rhs in
                    (lhs.nearestDistance ?? .greatestFiniteMagnitude) < (rhs.nearestDistance ?? .greatestFiniteMagnitude)
                }
                .map { ($0.addressId.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(), $0) }
        ) { first, _ in first }
        let seedLocation = CLLocation(latitude: seedCoordinate.latitude, longitude: seedCoordinate.longitude)

        let candidates = addressCollection.features.compactMap { feature -> BuildingAddressCandidate? in
            let rawId = (feature.properties.id ?? feature.id ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let orphan = activeOrphansByAddressId[rawId.lowercased()]
            let orphanBuildingId = orphan?.nearestBuildingId?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let orphanBelongsToCurrentBuilding = orphanBuildingId.map { currentBuildingIdentifiers.contains($0) } ?? false
            let resolvedCoordinate = CampaignTargetResolver.coordinate(for: feature.geometry)
                ?? orphan.flatMap { Self.coordinate(fromOrphanCoordinateJSON: $0.coordinateJSON) }
            guard let addressId = UUID(uuidString: rawId),
                  !linkedAddressIds.contains(rawId.lowercased()),
                  !directlyLinkedAddressIds.contains(rawId.lowercased()),
                  let coordinate = resolvedCoordinate else {
                return nil
            }

            let addressLocation = CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude)
            let distanceMeters = addressLocation.distance(from: seedLocation)
            guard distanceMeters <= radiusMeters else { return nil }

            let distanceScore: Double = Swift.max(0.0, 1.0 - distanceMeters / Swift.max(radiusMeters, 1.0))
            let sourceScore = feature.properties.source?.lowercased() == "manual" ? 0.05 : 0
            let score = min(1, distanceScore * 0.95 + sourceScore)

            return BuildingAddressCandidate(
                id: addressId,
                formatted: feature.properties.formatted,
                houseNumber: feature.properties.houseNumber,
                streetName: feature.properties.streetName,
                source: feature.properties.source,
                coordinate: CandidateCoordinate(longitude: coordinate.longitude, latitude: coordinate.latitude),
                distanceMeters: (distanceMeters * 10).rounded() / 10,
                score: (score * 1000).rounded() / 1000,
                reason: orphanBelongsToCurrentBuilding ? "Nearby orphan address" : "Nearby campaign address",
                candidateReason: orphanBelongsToCurrentBuilding ? "pending_orphan_nearest_building" : nil,
                confidenceLabel: distanceMeters <= 25 ? "high" : distanceMeters <= 60 ? "medium" : "low",
                requiresConfirmation: distanceMeters > 60
            )
        }
        .sorted { lhs, rhs in
            if lhs.score != rhs.score { return lhs.score > rhs.score }
            if lhs.distanceMeters != rhs.distanceMeters { return lhs.distanceMeters < rhs.distanceMeters }
            return lhs.displayAddress.localizedStandardCompare(rhs.displayAddress) == .orderedAscending
        }
        .prefix(limit)

        return BuildingAddressCandidateResponse(
            buildingId: buildingId,
            radiusMeters: radiusMeters,
            trustDecision: nil,
            candidates: Array(candidates)
        )
    }

    static func directlyLinkedAddressIds(
        in addressCollection: AddressFeatureCollection,
        buildingIdentifiers: Set<String>? = nil
    ) -> Set<String> {
        Set(
            addressCollection.features.compactMap { feature -> String? in
                let buildingId = feature.properties.buildingGersId?
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                guard let buildingId, !buildingId.isEmpty else { return nil }
                if let buildingIdentifiers,
                   !buildingIdentifiers.contains(buildingId.lowercased()) {
                    return nil
                }
                return (feature.properties.id ?? feature.id)?
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                    .lowercased()
            }
        )
    }

    private static func coordinate(fromOrphanCoordinateJSON value: String?) -> CLLocationCoordinate2D? {
        guard let value = value?.trimmingCharacters(in: .whitespacesAndNewlines),
              !value.isEmpty,
              let data = value.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) else {
            return nil
        }

        let coordinates: [Any]?
        if let dictionary = object as? [String: Any],
           (dictionary["type"] as? String)?.lowercased() == "point" {
            coordinates = dictionary["coordinates"] as? [Any]
        } else if let array = object as? [Any] {
            coordinates = array
        } else {
            coordinates = nil
        }

        guard let coordinates, coordinates.count >= 2 else { return nil }
        let longitude = Self.doubleValue(coordinates[0])
        let latitude = Self.doubleValue(coordinates[1])
        guard let longitude, let latitude else { return nil }
        let coordinate = CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
        return CLLocationCoordinate2DIsValid(coordinate) ? coordinate : nil
    }

    private static func doubleValue(_ value: Any?) -> Double? {
        if let double = value as? Double { return double }
        if let int = value as? Int { return Double(int) }
        if let string = value as? String { return Double(string) }
        return nil
    }

    private static func candidateBuildingIdentifiers(
        for buildingId: String,
        additionalIdentifiers: [String] = []
    ) -> Set<String> {
        var identifiers = Set<String>()
        let rawIdentifiers = [buildingId] + additionalIdentifiers
        let pattern = #"[0-9a-f]{8}-[0-9a-f]{4}-[1-5][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}"#
        for rawIdentifier in rawIdentifiers {
            let normalized = rawIdentifier.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            guard !normalized.isEmpty else { continue }
            identifiers.insert(normalized)
            if let range = normalized.range(of: pattern, options: [.regularExpression, .caseInsensitive]) {
                identifiers.insert(String(normalized[range]))
            }
        }
        return identifiers
    }

    private func responseByAppendingReverseCandidate(
        _ reverseCandidate: BuildingAddressCandidate,
        to response: BuildingAddressCandidateResponse,
        buildingId: String,
        radiusMeters: Double
    ) -> BuildingAddressCandidateResponse {
        let currentDecision = response.trustDecision
        return BuildingAddressCandidateResponse(
            buildingId: response.buildingId.isEmpty ? buildingId : response.buildingId,
            radiusMeters: response.radiusMeters > 0 ? response.radiusMeters : radiusMeters,
            trustDecision: AddressCandidateTrustDecision(
                usedReverseGeocode: true,
                reason: currentDecision?.reason ?? "client_reverse_geocode",
                nearestCandidateDistanceMeters: currentDecision?.nearestCandidateDistanceMeters,
                nearestCandidateRejectedReason: currentDecision?.nearestCandidateRejectedReason
            ),
            candidates: response.candidates + [reverseCandidate]
        )
    }

    func mapboxReverseGeocodeCandidate(
        at coordinate: CLLocationCoordinate2D
    ) async throws -> BuildingAddressCandidate? {
        let token = Config.mapboxAccessToken.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !token.isEmpty else { return nil }

        var components = URLComponents()
        components.scheme = "https"
        components.host = "api.mapbox.com"
        components.path = "/geocoding/v5/mapbox.places/\(coordinate.longitude),\(coordinate.latitude).json"
        components.queryItems = [
            URLQueryItem(name: "types", value: "address"),
            URLQueryItem(name: "limit", value: "1"),
            URLQueryItem(name: "access_token", value: token)
        ]
        guard let url = components.url else {
            throw BuildingLinkError.invalidURL
        }

        let (data, response) = try await URLSession.shared.data(from: url)
        guard let httpResponse = response as? HTTPURLResponse,
              (200..<300).contains(httpResponse.statusCode) else {
            throw BuildingLinkError.fetchFailed
        }

        let decoded = try JSONDecoder().decode(MapboxReverseGeocodeResponse.self, from: data)
        guard let feature = decoded.features.first else { return nil }
        let center = feature.center
        let longitude = center?.first ?? coordinate.longitude
        let latitude = center?.dropFirst().first ?? coordinate.latitude
        let context = feature.context ?? []

        func contextText(prefix: String) -> String? {
            context.first { $0.id.hasPrefix(prefix) }?.text
        }

        let formatted = feature.placeName?.trimmingCharacters(in: .whitespacesAndNewlines)
        let street = feature.text?.trimmingCharacters(in: .whitespacesAndNewlines)
        return BuildingAddressCandidate(
            id: UUID(),
            candidateType: "reverse_geocode",
            isSynthetic: true,
            formatted: formatted?.isEmpty == false ? formatted : "Dropped Pin",
            formattedAddress: formatted,
            houseNumber: feature.address,
            streetName: street?.isEmpty == false ? street : nil,
            street: street?.isEmpty == false ? street : nil,
            locality: contextText(prefix: "place"),
            region: contextText(prefix: "region"),
            postalCode: contextText(prefix: "postcode"),
            country: contextText(prefix: "country"),
            source: "mapbox_reverse",
            coordinate: CandidateCoordinate(longitude: longitude, latitude: latitude),
            distanceMeters: 0,
            score: 0.35,
            reason: "Estimated address from map",
            candidateReason: "client_fallback_reverse_geocode",
            confidenceLabel: "estimated",
            requiresConfirmation: true
        )
    }

    private struct MapboxReverseGeocodeResponse: Decodable {
        let features: [Feature]

        struct Feature: Decodable {
            let address: String?
            let text: String?
            let placeName: String?
            let center: [Double]?
            let context: [Context]?

            enum CodingKeys: String, CodingKey {
                case address
                case text
                case placeName = "place_name"
                case center
                case context
            }
        }

        struct Context: Decodable {
            let id: String
            let text: String
        }
    }

    func unlinkAddressFromBuilding(
        campaignId: String,
        buildingId: String,
        addressId: UUID
    ) async throws -> BuildingAddressMutationResponse {
        try await unlinkAddressFromBuilding(
            campaignId: campaignId,
            buildingId: buildingId,
            addressId: addressId,
            deleteManualAddress: false
        )
    }

    func deleteManualUnitFromBuilding(
        campaignId: String,
        buildingId: String,
        addressId: UUID
    ) async throws -> BuildingAddressMutationResponse {
        let normalizedBuildingId = buildingId.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalizedBuildingId.isEmpty else { throw BuildingLinkError.fetchFailed }
        let signature = await campaignRepository.getCampaignMapBundleMetadata(campaignId: campaignId)?.assetSignature
        try await queuePinDeletion(campaignId: campaignId, addressId: addressId, operation: .unlinkAddressFromBuilding,
            payload: UnlinkAddressFromBuildingOutboxPayload(campaignId: campaignId, buildingId: normalizedBuildingId,
                addressId: addressId.uuidString, deleteManualAddress: true, baseBundleSignature: signature))
        // The map already has the remaining IDs for this roof.
        return .init(linkedAddressIds: [], deleted: true, includesLinkedAddressIds: false)
    }

    private func unlinkAddressFromBuilding(
        campaignId: String,
        buildingId: String,
        addressId: UUID,
        deleteManualAddress: Bool
    ) async throws -> BuildingAddressMutationResponse {
        let normalizedBuildingId = buildingId.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalizedBuildingId.isEmpty else {
            throw BuildingLinkError.fetchFailed
        }

        let remainingAddressIds = await campaignRepository.unlinkAddressFromBuildingLocally(
            campaignId: campaignId,
            buildingId: normalizedBuildingId,
            addressId: addressId.uuidString,
            deleteManualAddress: deleteManualAddress
        )
        let localResponse = BuildingAddressMutationResponse(
            linkedAddressIds: remainingAddressIds,
            deleted: deleteManualAddress
        )

        let awaitsCreation = await outboxRepository.hasUnsyncedManualAddressCreate(campaignId: campaignId, addressId: addressId)
        if !NetworkMonitor.shared.isOnline || awaitsCreation {
            try await enqueueUnlinkAddressFromBuilding(
                campaignId: campaignId,
                buildingId: normalizedBuildingId,
                addressId: addressId,
                deleteManualAddress: deleteManualAddress
            )
            return localResponse
        }

        do {
            let baseBundleSignature = await campaignRepository
                .getCampaignMapBundleMetadata(campaignId: campaignId)?
                .assetSignature
            let response = try await performRemoteUnlinkAddressFromBuilding(
                campaignId: campaignId,
                buildingId: normalizedBuildingId,
                addressId: addressId,
                deleteManualAddress: deleteManualAddress,
                idempotencyKey: UUID().uuidString,
                baseBundleSignature: baseBundleSignature
            )
            await CampaignDownloadService.shared.recordSuccessfulSync(campaignId: campaignId)
            return response
        } catch {
            try await enqueueUnlinkAddressFromBuilding(
                campaignId: campaignId,
                buildingId: normalizedBuildingId,
                addressId: addressId,
                deleteManualAddress: deleteManualAddress
            )
            return localResponse
        }
    }

    func performRemoteUnlinkAddressFromBuilding(
        campaignId: String,
        buildingId: String,
        addressId: UUID,
        deleteManualAddress: Bool,
        idempotencyKey: String? = nil,
        baseBundleSignature: String? = nil,
        offlineMutation: Bool = false
    ) async throws -> BuildingAddressMutationResponse {
        let encodedCampaignId = encodedPathComponent(campaignId)
        let encodedBuildingId = encodedPathComponent(buildingId)
        if let baseBundleSignature, !baseBundleSignature.isEmpty {
            guard let url = URL(
                string: "\(baseURL)/api/campaigns/\(encodedCampaignId)/buildings/\(encodedBuildingId)/address-resolution"
            ) else {
                throw BuildingLinkError.invalidURL
            }
            let mutationKey = idempotencyKey ?? UUID().uuidString
            let payload: [String: Any] = [
                "action": "undo",
                "address_id": addressId.uuidString,
                "delete_manual_address": deleteManualAddress,
                "base_bundle_signature": baseBundleSignature,
                "idempotency_key": mutationKey,
                "offline_mutation": offlineMutation
            ]
            let body = try JSONSerialization.data(withJSONObject: payload)
            let (data, response) = try await authorizedDataRequest(
                url: url,
                method: "POST",
                body: body,
                additionalHeaders: ["Idempotency-Key": mutationKey]
            )
            try ensureSuccessfulResponse(response, data: data)
            return try JSONDecoder.supabaseDates.decode(BuildingAddressMutationResponse.self, from: data)
        }
        var components = URLComponents(string: "\(baseURL)/api/campaigns/\(encodedCampaignId)/buildings/\(encodedBuildingId)/addresses")
        var queryItems = [URLQueryItem(name: "address_id", value: addressId.uuidString)]
        if deleteManualAddress {
            queryItems.append(URLQueryItem(name: "mode", value: "delete_manual"))
        }
        components?.queryItems = queryItems
        guard let url = components?.url else {
            throw BuildingLinkError.invalidURL
        }

        let (data, response) = try await authorizedDataRequest(url: url, method: "DELETE")
        try ensureSuccessfulResponse(response, data: data)
        return try JSONDecoder.supabaseDates.decode(BuildingAddressMutationResponse.self, from: data)
    }

    // MARK: - Manual Map Shapes

    @discardableResult
    func createManualAddress(
        campaignId: String,
        input: ManualAddressCreateInput,
        addressId: UUID = UUID(),
        syncBehavior: ManualAddressCreateSyncBehavior = .waitForRemoteWhenOnline,
        scheduleImmediateSync: Bool = true
    ) async throws -> ManualAddressCreateResponse {
        let clientMutationId = UUID().uuidString
        let localResponse = makeManualAddressCreateResponse(
            addressId: addressId,
            input: input
        )

        if syncBehavior == .enqueueAndReturnLocal {
            try await enqueueCreateManualAddress(
                campaignId: campaignId,
                addressId: addressId,
                input: input,
                clientMutationId: clientMutationId,
                scheduleImmediateSync: scheduleImmediateSync,
                persistLocation: true
            )
            return localResponse
        }

        await campaignRepository.upsertManualAddressLocally(
            campaignId: campaignId, addressId: addressId, input: input
        )

        if !NetworkMonitor.shared.isOnline {
            try await enqueueCreateManualAddress(
                campaignId: campaignId,
                addressId: addressId,
                input: input,
                clientMutationId: clientMutationId
            )
            return localResponse
        }

        do {
            let response = try await performRemoteCreateManualAddress(
                campaignId: campaignId,
                input: input,
                addressId: addressId,
                clientMutationId: clientMutationId
            )
            await CampaignDownloadService.shared.recordSuccessfulSync(campaignId: campaignId)
            return response
        } catch {
            try await enqueueCreateManualAddress(
                campaignId: campaignId,
                addressId: addressId,
                input: input,
                clientMutationId: clientMutationId
            )
            return localResponse
        }
    }

    @discardableResult
    func performRemoteCreateManualAddress(
        campaignId: String,
        input: ManualAddressCreateInput,
        addressId: UUID? = nil,
        clientMutationId: String? = nil
    ) async throws -> ManualAddressCreateResponse {
        try await MobileCampaignClientPolicy.shared.assertMutationAllowed()
        guard let url = URL(string: "\(baseURL)/api/campaigns/\(campaignId)/addresses/manual") else {
            throw BuildingLinkError.invalidURL
        }

        let payload: [String: Any?] = [
            "id": addressId?.uuidString,
            "address_id": addressId?.uuidString,
            "longitude": input.coordinate.longitude,
            "latitude": input.coordinate.latitude,
            "formatted": input.formatted,
            "house_number": input.houseNumber,
            "street_name": input.streetName,
            "locality": input.locality,
            "region": input.region,
            "postal_code": input.postalCode,
            "country": input.country,
            "building_id": input.buildingId,
            "address_provenance": input.addressProvenance,
            "user_confirmed": input.userConfirmed,
            "parcel_id": input.parcelId,
            "campaign_parcel_id": input.campaignParcelId,
            "has_parcel_link": input.hasParcelLink,
            "client_mutation_id": clientMutationId ?? UUID().uuidString,
            "origin_platform": "ios",
            "client_version": Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "unknown",
            "client_build": Int(Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "") ?? 0
        ]

        let data = try JSONSerialization.data(withJSONObject: payload.compactMapValues { $0 })
        let (responseData, response) = try await authorizedDataRequest(url: url, method: "POST", body: data)
        try ensureSuccessfulResponse(response, data: responseData)
        let decoder = JSONDecoder.supabaseDates
        let result = try decoder.decode(ManualAddressCreateResponse.self, from: responseData)
        if (input.parcelId != nil || input.campaignParcelId != nil), let warning = result.parcelWarning {
            throw BuildingLinkError.parcelLinkFailed(warning)
        }
        return result
    }

    @discardableResult
    func createManualBuilding(
        campaignId: String,
        input: ManualBuildingCreateInput
    ) async throws -> ManualBuildingCreateResponse {
        guard let url = URL(string: "\(baseURL)/api/campaigns/\(campaignId)/buildings/manual") else {
            throw BuildingLinkError.invalidURL
        }

        let ring = input.polygon.map { [$0.longitude, $0.latitude] }
        let geometry: [String: Any] = [
            "type": "Polygon",
            "coordinates": [ring]
        ]
        let payload: [String: Any?] = [
            "geometry": geometry,
            "height_m": input.heightMeters,
            "units_count": input.unitsCount,
            "levels": input.levels,
            "address_ids": input.addressIds
        ]

        let data = try JSONSerialization.data(withJSONObject: payload.compactMapValues { $0 })
        let (responseData, response) = try await authorizedDataRequest(url: url, method: "POST", body: data)
        try ensureSuccessfulResponse(response, data: responseData)
        let decoder = JSONDecoder.supabaseDates
        return try decoder.decode(ManualBuildingCreateResponse.self, from: responseData)
    }

    func deleteManualAddress(campaignId: String, addressId: UUID) async throws {
        try await deleteAddress(campaignId: campaignId, addressId: addressId)
    }

    func deleteAddress(campaignId: String, addressId: UUID) async throws {
        let baseRevision = await MainActor.run {
            SharedLiveCanvassingService.shared.manualPinsByAddressId[addressId]?.revision
        }
        try await queuePinDeletion(campaignId: campaignId, addressId: addressId, operation: .deleteAddress,
            payload: DeleteAddressOutboxPayload(campaignId: campaignId, addressId: addressId.uuidString,
                baseRevision: baseRevision, occurredAt: OfflineDateCodec.string(from: Date())))
    }

    private func queuePinDeletion<P: Encodable>(campaignId: String, addressId: UUID, operation: OutboxOperation, payload: P) async throws {
        let id = "\(campaignId.lowercased()):\(addressId.uuidString.lowercased())"
        guard let entry = OutboxRepository.makeEntry(entityType: "address", entityId: id, operation: operation,
                                                     payload: payload, dependencyKey: "address:\(id)") else {
            throw BuildingLinkError.fetchFailed
        }
        try await campaignRepository.deleteAddressAndEnqueue(campaignId: campaignId, addressId: addressId, entry: entry)
        Task { @MainActor in
            OfflineSyncCoordinator.shared.scheduleProcessOutbox()
            await OfflineSyncCoordinator.shared.refreshPendingCount()
        }
    }

    func performRemoteDeleteManualAddress(campaignId: String, addressId: UUID) async throws {
        try await performRemoteDeleteAddress(campaignId: campaignId, addressId: addressId)
    }

    func performRemoteDeleteAddress(
        campaignId: String,
        addressId: UUID,
        clientMutationId: String? = nil,
        baseRevision: Int? = nil,
        occurredAt: String? = nil
    ) async throws {
        try await MobileCampaignClientPolicy.shared.assertMutationAllowed()
        guard let url = URL(string: "\(baseURL)/api/campaigns/\(campaignId)/addresses/\(addressId.uuidString)/manual") else {
            throw BuildingLinkError.invalidURL
        }
        let payload: [String: Any?] = [
            "client_mutation_id": clientMutationId ?? UUID().uuidString,
            "base_revision": baseRevision,
            "occurred_at": occurredAt ?? OfflineDateCodec.string(from: Date()),
            "origin_platform": "ios",
            "client_version": Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "unknown",
            "client_build": Int(Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "") ?? 0
        ]
        let body = try JSONSerialization.data(withJSONObject: payload.compactMapValues { $0 })
        let (data, response) = try await authorizedDataRequest(url: url, method: "DELETE", body: body)
        let status = (response as? HTTPURLResponse)?.statusCode
        let apiError = (try? JSONDecoder().decode(APIErrorResponse.self, from: data))?.error
        // Manual pins require the revision-aware endpoint. Imported campaign
        // addresses are explicitly rejected there and use the general endpoint.
        if (status == 409 && apiError == "Only manual addresses can be deleted from tools") ||
            (status == 404 && apiError == "Address not found") {
            guard let generalURL = URL(string: "\(baseURL)/api/campaigns/\(campaignId)/addresses/\(addressId.uuidString)") else {
                throw BuildingLinkError.invalidURL
            }
            let (generalData, generalResponse) = try await authorizedDataRequest(url: generalURL, method: "DELETE")
            let generalStatus = (generalResponse as? HTTPURLResponse)?.statusCode
            let generalError = (try? JSONDecoder().decode(APIErrorResponse.self, from: generalData))?.error
            // A replay after a successful deletion is a successful outcome.
            if generalStatus == 404 && generalError == "Address not found" { return }
            try ensureSuccessfulResponse(generalResponse, data: generalData)
            return
        }
        try ensureSuccessfulResponse(response, data: data)
    }

    func deleteParcel(campaignId: String, parcelId: String) async throws {
        let normalizedParcelId = parcelId.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalizedParcelId.isEmpty else {
            throw BuildingLinkError.invalidURL
        }
        guard NetworkMonitor.shared.isOnline else {
            throw ManualShapeServiceError.api("Parcel delete needs a network connection.")
        }

        try await performRemoteDeleteParcel(campaignId: campaignId, parcelId: normalizedParcelId)
        await CampaignDownloadService.shared.recordSuccessfulSync(campaignId: campaignId)
    }

    func performRemoteDeleteParcel(campaignId: String, parcelId: String) async throws {
        let encodedCampaignId = encodedPathComponent(campaignId)
        let encodedParcelId = encodedPathComponent(parcelId)
        guard let url = URL(string: "\(baseURL)/api/campaigns/\(encodedCampaignId)/parcels/\(encodedParcelId)") else {
            throw BuildingLinkError.invalidURL
        }
        let (data, response) = try await authorizedDataRequest(url: url, method: "DELETE")
        try ensureSuccessfulResponse(response, data: data)
    }

    func performRemoteDeleteManualAddressOnly(campaignId: String, addressId: UUID) async throws {
        guard let url = URL(string: "\(baseURL)/api/campaigns/\(campaignId)/addresses/\(addressId.uuidString)/manual") else {
            throw BuildingLinkError.invalidURL
        }
        let (data, response) = try await authorizedDataRequest(url: url, method: "DELETE")
        try ensureSuccessfulResponse(response, data: data)
    }

    func deleteManualBuilding(campaignId: String, buildingId: String) async throws {
        let encodedCampaignId = encodedPathComponent(campaignId)
        let encodedBuildingId = encodedPathComponent(buildingId)
        guard let url = URL(string: "\(baseURL)/api/campaigns/\(encodedCampaignId)/buildings/\(encodedBuildingId)/manual") else {
            throw BuildingLinkError.invalidURL
        }
        let (data, response) = try await authorizedDataRequest(url: url, method: "DELETE")
        try ensureSuccessfulResponse(response, data: data)
    }

    func moveAddress(
        campaignId: String,
        addressId: UUID,
        coordinate: CLLocationCoordinate2D
    ) async throws {
        guard CLLocationCoordinate2DIsValid(coordinate) else {
            throw BuildingLinkError.fetchFailed
        }

        let clientMutationId = UUID().uuidString
        let occurredAt = OfflineDateCodec.string(from: Date())
        let baseRevision = await MainActor.run {
            SharedLiveCanvassingService.shared.manualPinsByAddressId[addressId]?.revision
        }
        await campaignRepository.moveAddressLocally(
            campaignId: campaignId,
            addressId: addressId.uuidString,
            coordinate: coordinate
        )

        let awaitsCreation = await outboxRepository.hasUnsyncedManualAddressCreate(campaignId: campaignId, addressId: addressId)
        if !NetworkMonitor.shared.isOnline || awaitsCreation {
            try await enqueueMoveAddress(
                campaignId: campaignId,
                addressId: addressId,
                coordinate: coordinate,
                clientMutationId: clientMutationId,
                baseRevision: baseRevision,
                occurredAt: occurredAt
            )
            return
        }

        do {
            try await performRemoteMoveAddress(
                campaignId: campaignId,
                addressId: addressId,
                coordinate: coordinate,
                clientMutationId: clientMutationId,
                baseRevision: baseRevision,
                occurredAt: occurredAt
            )
            await CampaignDownloadService.shared.recordSuccessfulSync(campaignId: campaignId)
        } catch {
            try await enqueueMoveAddress(
                campaignId: campaignId,
                addressId: addressId,
                coordinate: coordinate,
                clientMutationId: clientMutationId,
                baseRevision: baseRevision,
                occurredAt: occurredAt
            )
        }
    }

    func moveBuilding(
        campaignId: String,
        buildingId: String,
        geometry: MapFeatureGeoJSONGeometry
    ) async throws {
        let normalizedBuildingId = buildingId.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalizedBuildingId.isEmpty else {
            throw BuildingLinkError.fetchFailed
        }

        await campaignRepository.moveBuildingLocally(
            campaignId: campaignId,
            buildingId: normalizedBuildingId,
            geometry: geometry
        )

        if !NetworkMonitor.shared.isOnline {
            try await enqueueMoveBuilding(campaignId: campaignId, buildingId: normalizedBuildingId, geometry: geometry)
            return
        }

        do {
            try await performRemoteMoveBuilding(
                campaignId: campaignId,
                buildingId: normalizedBuildingId,
                geometry: geometry
            )
            await CampaignDownloadService.shared.recordSuccessfulSync(campaignId: campaignId)
        } catch {
            try await enqueueMoveBuilding(campaignId: campaignId, buildingId: normalizedBuildingId, geometry: geometry)
        }
    }

    @discardableResult
    func createFallbackBuilding(
        campaignId: String,
        addressId: UUID
    ) async throws -> BuildingFeature {
        let alreadyExists = await campaignRepository.hasLocalFallbackBuilding(
            campaignId: campaignId,
            addressId: addressId
        )
        guard let feature = await campaignRepository.upsertFallbackBuildingLocally(
            campaignId: campaignId,
            addressId: addressId
        ) else {
            throw BuildingLinkError.fetchFailed
        }

        if !alreadyExists {
            try await enqueueFallbackBuildingCreated(
                campaignId: campaignId,
                addressId: addressId,
                fallbackBuildingId: feature.properties.canonicalBuildingIdentifier ?? feature.id ?? campaignRepository.fallbackBuildingId(addressId: addressId),
                geometry: feature.geometry
            )
        }
        return feature
    }

    func performRemoteCreateFallbackBuilding(
        campaignId: String,
        addressId: UUID,
        fallbackBuildingId: String,
        geometry: MapFeatureGeoJSONGeometry,
        clientMutationId: String?
    ) async throws {
        let encodedCampaignId = encodedPathComponent(campaignId)
        guard let url = URL(string: "\(baseURL)/api/campaigns/\(encodedCampaignId)/buildings/manual") else {
            throw BuildingLinkError.invalidURL
        }
        guard let geometryObject = Self.geoJSONDictionary(from: geometry) else {
            throw BuildingLinkError.decodingFailed
        }
        var payload: [String: Any] = [
            "geometry": geometryObject,
            "address_ids": [addressId.uuidString],
            "fallback_building_id": fallbackBuildingId,
            "geometry_source": "manual_fallback",
            "source": "manual_fallback",
            "height_m": 8,
            "units_count": 1
        ]
        if let clientMutationId {
            payload["client_mutation_id"] = clientMutationId
        }
        let data = try JSONSerialization.data(withJSONObject: payload)
        let (responseData, response) = try await authorizedDataRequest(url: url, method: "POST", body: data)
        try ensureSuccessfulResponse(response, data: responseData)
    }

    func performRemoteMoveAddress(
        campaignId: String,
        addressId: UUID,
        coordinate: CLLocationCoordinate2D,
        clientMutationId: String? = nil,
        baseRevision: Int? = nil,
        occurredAt: String? = nil
    ) async throws {
        try await MobileCampaignClientPolicy.shared.assertMutationAllowed()
        guard let url = URL(string: "\(baseURL)/api/campaigns/\(campaignId)/addresses/\(addressId.uuidString)/manual") else {
            throw BuildingLinkError.invalidURL
        }
        let payload: [String: Any?] = [
            "longitude": coordinate.longitude,
            "latitude": coordinate.latitude,
            "client_mutation_id": clientMutationId ?? UUID().uuidString,
            "base_revision": baseRevision,
            "occurred_at": occurredAt ?? OfflineDateCodec.string(from: Date()),
            "origin_platform": "ios",
            "client_version": Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "unknown",
            "client_build": Int(Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "") ?? 0
        ]
        let data = try JSONSerialization.data(withJSONObject: payload.compactMapValues { $0 })
        let (responseData, response) = try await authorizedDataRequest(url: url, method: "PATCH", body: data)
        try ensureSuccessfulResponse(response, data: responseData)
    }

    func performRemoteMoveBuilding(
        campaignId: String,
        buildingId: String,
        geometry: MapFeatureGeoJSONGeometry
    ) async throws {
        let encodedCampaignId = encodedPathComponent(campaignId)
        let encodedBuildingId = encodedPathComponent(buildingId)
        guard let url = URL(string: "\(baseURL)/api/campaigns/\(encodedCampaignId)/buildings/\(encodedBuildingId)/manual") else {
            throw BuildingLinkError.invalidURL
        }
        guard let geometryObject = Self.geoJSONDictionary(from: geometry) else {
            throw BuildingLinkError.decodingFailed
        }
        let payload: [String: Any] = ["geometry": geometryObject]
        let data = try JSONSerialization.data(withJSONObject: payload)
        let (responseData, response) = try await authorizedDataRequest(url: url, method: "PATCH", body: data)
        try ensureSuccessfulResponse(response, data: responseData)
    }

    private func enqueueMoveAddress(
        campaignId: String,
        addressId: UUID,
        coordinate: CLLocationCoordinate2D,
        clientMutationId: String,
        baseRevision: Int?,
        occurredAt: String
    ) async throws {
        let outboxId = await outboxRepository.enqueue(
            entityType: "address",
            entityId: "\(campaignId.lowercased()):\(addressId.uuidString.lowercased())",
            operation: .moveAddress,
            payload: MoveAddressOutboxPayload(
                campaignId: campaignId,
                addressId: addressId.uuidString,
                latitude: coordinate.latitude,
                longitude: coordinate.longitude,
                baseRevision: baseRevision,
                occurredAt: occurredAt
            ),
            clientMutationId: clientMutationId,
            dependencyKey: "address:\(campaignId.lowercased()):\(addressId.uuidString.lowercased())"
        )
        guard outboxId != nil else {
            throw BuildingLinkError.fetchFailed
        }
        await OfflineSyncCoordinator.shared.refreshPendingCount()
        if NetworkMonitor.shared.isOnline {
            await MainActor.run {
                OfflineSyncCoordinator.shared.scheduleProcessOutbox()
            }
        }
    }

    private func enqueueMoveBuilding(
        campaignId: String,
        buildingId: String,
        geometry: MapFeatureGeoJSONGeometry
    ) async throws {
        guard let geometryJSON = OfflineJSONCodec.encode(geometry) else {
            throw BuildingLinkError.decodingFailed
        }
        let outboxId = await outboxRepository.enqueue(
            entityType: "building",
            entityId: "\(campaignId.lowercased()):\(buildingId.lowercased())",
            operation: .moveBuilding,
            payload: MoveBuildingOutboxPayload(
                campaignId: campaignId,
                buildingId: buildingId,
                geometryJSON: geometryJSON
            ),
            dependencyKey: "building:\(campaignId.lowercased()):\(buildingId.lowercased())"
        )
        guard outboxId != nil else {
            throw BuildingLinkError.fetchFailed
        }
        await OfflineSyncCoordinator.shared.refreshPendingCount()
        if NetworkMonitor.shared.isOnline {
            await MainActor.run {
                OfflineSyncCoordinator.shared.scheduleProcessOutbox()
            }
        }
    }

    private func enqueueFallbackBuildingCreated(
        campaignId: String,
        addressId: UUID,
        fallbackBuildingId: String,
        geometry: MapFeatureGeoJSONGeometry
    ) async throws {
        guard let geometryJSON = OfflineJSONCodec.encode(geometry) else {
            throw BuildingLinkError.decodingFailed
        }
        let dependencyKey = "fallback_building:\(campaignId.lowercased()):\(addressId.uuidString.lowercased())"
        let outboxId = await outboxRepository.enqueue(
            entityType: "fallback_building",
            entityId: "\(campaignId.lowercased()):\(fallbackBuildingId.lowercased())",
            operation: .fallbackBuildingCreated,
            payload: FallbackBuildingCreatedOutboxPayload(
                campaignId: campaignId,
                addressId: addressId.uuidString,
                fallbackBuildingId: fallbackBuildingId,
                geometryJSON: geometryJSON,
                geometrySource: "manual_fallback",
                createdAt: OfflineDateCodec.string(from: Date())
            ),
            clientMutationId: dependencyKey,
            dependencyKey: dependencyKey
        )
        guard outboxId != nil else {
            throw BuildingLinkError.fetchFailed
        }
        scheduleDeferredOutboxSync()
    }

    private func enqueueLinkAddressToBuilding(
        campaignId: String,
        buildingId: String,
        addressId: UUID,
        coordinate: CLLocationCoordinate2D?
    ) async throws {
        let baseBundleSignature = await campaignRepository
            .getCampaignMapBundleMetadata(campaignId: campaignId)?
            .assetSignature
        let outboxId = await outboxRepository.enqueue(
            entityType: "address",
            entityId: "\(campaignId.lowercased()):\(addressId.uuidString.lowercased())",
            operation: .linkAddressToBuilding,
            payload: LinkAddressToBuildingOutboxPayload(
                campaignId: campaignId,
                buildingId: buildingId,
                addressId: addressId.uuidString,
                latitude: coordinate?.latitude,
                longitude: coordinate?.longitude,
                baseBundleSignature: baseBundleSignature
            ),
            dependencyKey: "address:\(campaignId.lowercased()):\(addressId.uuidString.lowercased())"
        )
        guard outboxId != nil else {
            throw BuildingLinkError.fetchFailed
        }
        scheduleDeferredOutboxSync()
    }

    private func scheduleDeferredOutboxSync() {
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(500))
            await OfflineSyncCoordinator.shared.refreshPendingCount()
            if NetworkMonitor.shared.isOnline {
                OfflineSyncCoordinator.shared.scheduleProcessOutbox()
            }
        }
    }

    private func enqueueCreateManualAddress(
        campaignId: String,
        addressId: UUID,
        input: ManualAddressCreateInput,
        clientMutationId: String,
        scheduleImmediateSync: Bool = true,
        persistLocation: Bool = false
    ) async throws {
        guard let entry = OutboxRepository.makeEntry(
            entityType: "address",
            entityId: "\(campaignId.lowercased()):\(addressId.uuidString.lowercased())",
            operation: .createManualAddress,
            payload: ManualAddressCreateOutboxPayload(
                campaignId: campaignId,
                addressId: addressId.uuidString,
                formatted: input.formatted,
                houseNumber: input.houseNumber,
                streetName: input.streetName,
                locality: input.locality,
                region: input.region,
                postalCode: input.postalCode,
                country: input.country,
                buildingId: input.buildingId,
                addressProvenance: input.addressProvenance,
                userConfirmed: input.userConfirmed,
                parcelId: input.parcelId,
                campaignParcelId: input.campaignParcelId,
                hasParcelLink: input.hasParcelLink,
                latitude: input.coordinate.latitude,
                longitude: input.coordinate.longitude
            ),
            clientMutationId: clientMutationId,
            dependencyKey: "address:\(campaignId.lowercased()):\(addressId.uuidString.lowercased())"
        ) else { throw BuildingLinkError.fetchFailed }
        let saveTrace = PerfTrace.begin("address_picker", "local_create_transaction")
        defer { saveTrace.end(status: "returned") }
        if persistLocation {
            try await campaignRepository.persistManualAddressLocally(
                campaignId: campaignId, addressId: addressId, input: input, outboxEntry: entry
            )
        } else {
            try await outboxRepository.insert(entry)
        }
        // Location and sync intent are durable. Badge counting and starting
        // network work must not delay the caller's placement UI.
        if scheduleImmediateSync { Task { @MainActor in
            await OfflineSyncCoordinator.shared.refreshPendingCount()
            if NetworkMonitor.shared.isOnline {
                OfflineSyncCoordinator.shared.scheduleProcessOutbox()
            }
        } }
    }

    private func makeManualAddressCreateResponse(
        addressId: UUID,
        input: ManualAddressCreateInput
    ) -> ManualAddressCreateResponse {
        ManualAddressCreateResponse(
            address: CampaignAddressResponse(
                id: addressId,
                houseNumber: input.houseNumber,
                streetName: input.streetName,
                formatted: input.formatted,
                locality: input.locality,
                region: input.region,
                postalCode: input.postalCode,
                buildingGersId: input.buildingId
            ),
            linkedBuildingId: input.buildingId
        )
    }

    private func enqueueDeleteBuilding(
        campaignId: String,
        buildingId: String
    ) async throws {
        let outboxId = await outboxRepository.enqueue(
            entityType: "building",
            entityId: "\(campaignId.lowercased()):\(buildingId.lowercased())",
            operation: .deleteBuilding,
            payload: DeleteBuildingOutboxPayload(
                campaignId: campaignId,
                buildingId: buildingId
            ),
            dependencyKey: "building:\(campaignId.lowercased()):\(buildingId.lowercased())"
        )
        guard outboxId != nil else {
            throw BuildingLinkError.fetchFailed
        }
        await OfflineSyncCoordinator.shared.refreshPendingCount()
        if NetworkMonitor.shared.isOnline {
            await MainActor.run {
                OfflineSyncCoordinator.shared.scheduleProcessOutbox()
            }
        }
    }

    private func enqueueUnlinkAddressFromBuilding(
        campaignId: String,
        buildingId: String,
        addressId: UUID,
        deleteManualAddress: Bool
    ) async throws {
        let baseBundleSignature = await campaignRepository
            .getCampaignMapBundleMetadata(campaignId: campaignId)?
            .assetSignature
        let outboxId = await outboxRepository.enqueue(
            entityType: "address",
            entityId: "\(campaignId.lowercased()):\(addressId.uuidString.lowercased())",
            operation: .unlinkAddressFromBuilding,
            payload: UnlinkAddressFromBuildingOutboxPayload(
                campaignId: campaignId,
                buildingId: buildingId,
                addressId: addressId.uuidString,
                deleteManualAddress: deleteManualAddress,
                baseBundleSignature: baseBundleSignature
            ),
            dependencyKey: "address:\(campaignId.lowercased()):\(addressId.uuidString.lowercased())"
        )
        guard outboxId != nil else {
            throw BuildingLinkError.fetchFailed
        }
        await OfflineSyncCoordinator.shared.refreshPendingCount()
        if NetworkMonitor.shared.isOnline {
            await MainActor.run {
                OfflineSyncCoordinator.shared.scheduleProcessOutbox()
            }
        }
    }

    func performRemoteDeleteBuildingAndAddresses(campaignId: String, buildingId: String) async throws {
        let normalizedBuildingId = buildingId.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalizedBuildingId.isEmpty else {
            throw BuildingLinkError.fetchFailed
        }
        let encodedCampaignId = encodedPathComponent(campaignId)
        let encodedBuildingId = encodedPathComponent(normalizedBuildingId)
        guard let url = URL(string: "\(baseURL)/api/campaigns/\(encodedCampaignId)/buildings/\(encodedBuildingId)") else {
            throw BuildingLinkError.invalidURL
        }

        let (data, response) = try await authorizedDataRequest(url: url, method: "DELETE")
        do {
            try ensureSuccessfulResponse(response, data: data)
        } catch {
            guard let httpResponse = response as? HTTPURLResponse,
                  httpResponse.statusCode == 404 || Self.responseBodyLooksLikeHTML(String(data: data, encoding: .utf8) ?? "") else {
                throw error
            }

            print("⚠️ [BuildingLinkService] Building delete API unavailable, falling back to direct Supabase cleanup")
            try await deleteBuildingAndAddressesFallback(campaignId: campaignId, buildingId: normalizedBuildingId)
        }
    }

    @discardableResult
    func deleteBuildingAndAddresses(campaignId: String, buildingId: String) async throws -> OfflineDeletedBuildingSnapshot {
        let normalizedBuildingId = buildingId.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalizedBuildingId.isEmpty else {
            throw BuildingLinkError.fetchFailed
        }

        var localSnapshot = await campaignRepository.deleteBuildingLocally(
            campaignId: campaignId,
            buildingId: normalizedBuildingId
        )

        let awaitsCreation = await outboxRepository.hasUnsyncedManualAddressCreate(campaignId: campaignId, buildingId: normalizedBuildingId)
        if !NetworkMonitor.shared.isOnline || awaitsCreation {
            try await enqueueDeleteBuilding(campaignId: campaignId, buildingId: normalizedBuildingId)
            localSnapshot.pendingSync = true
            return localSnapshot
        }

        do {
            try await performRemoteDeleteBuildingAndAddresses(campaignId: campaignId, buildingId: normalizedBuildingId)
            await CampaignDownloadService.shared.recordSuccessfulSync(campaignId: campaignId)
        } catch {
            try await enqueueDeleteBuilding(campaignId: campaignId, buildingId: normalizedBuildingId)
            localSnapshot.pendingSync = true
        }

        return localSnapshot
    }
    
    // MARK: - Fetch Addresses
    
    func fetchAddresses(campaignId: String) async throws -> [CampaignAddress] {
        print("🔗 [BuildingLinkService] Fetching addresses for campaign: \(campaignId)")
        
        let addresses: [CampaignAddress] = try await supabaseClient
            .from("campaign_addresses")
            .select("*")
            .eq("campaign_id", value: campaignId)
            .execute()
            .value
        
        print("✅ [BuildingLinkService] Fetched \(addresses.count) addresses")
        return addresses
    }
    
    // MARK: - Fetch Building Stats (for colors)
    
    func fetchBuildingStats(campaignId: String) async throws -> [BuildingStats] {
        let stats: [BuildingStats] = try await supabaseClient
            .from("building_stats")
            .select("gers_id, status, scans_total")
            .eq("campaign_id", value: campaignId)
            .execute()
            .value
        
        return stats
    }
    
    // MARK: - Fetch Building Units (for townhouses)
    
    func fetchBuildingUnits(campaignId: String, buildingGersId: String) async throws -> [BuildingUnit] {
        let units: [BuildingUnit] = try await supabaseClient
            .from("building_units")
            .select("*")
            .eq("campaign_id", value: campaignId)
            .eq("parent_building_id", value: buildingGersId)
            .eq("lifecycle_state", value: "active")
            .execute()
            .value
        
        return units
    }
    
    // MARK: - Combined Fetch
    
    /// Load all campaign data needed for building display
    func loadCampaignData(campaignId: String) async throws -> CampaignBuildingData {
        print("🔄 [BuildingLinkService] Loading all campaign data...")
        
        async let buildingsTask = fetchBuildings(campaignId: campaignId)
        async let linksTask = fetchLinks(campaignId: campaignId)
        async let addressesTask = fetchAddresses(campaignId: campaignId)
        async let statsTask = fetchBuildingStats(campaignId: campaignId)
        
        let (buildings, links, addresses, stats) = try await (buildingsTask, linksTask, addressesTask, statsTask)
        
        // Create lookup dictionaries
        let linksByBuildingId = Dictionary(uniqueKeysWithValues: links.map { ($0.buildingId, $0) })
        let addressesById = Dictionary(uniqueKeysWithValues: addresses.map { ($0.id.uuidString, $0) })
        let statsByGersId = Dictionary(uniqueKeysWithValues: stats.map { ($0.gersId, $0) })
        
        // Combine into BuildingWithAddress
        let buildingsWithData: [BuildingWithAddress] = buildings.map { building in
            let gersId = building.id ?? ""
            let link = linksByBuildingId[gersId]
            let address = link.flatMap { addressesById[$0.addressId] }
            let stat = statsByGersId[gersId]
            
            return BuildingWithAddress(
                building: building,
                link: link,
                address: address,
                stats: stat
            )
        }
        
        print("✅ [BuildingLinkService] Loaded \(buildingsWithData.count) buildings with data")
        
        return CampaignBuildingData(
            buildings: buildingsWithData,
            links: links,
            addresses: addresses,
            stats: statsByGersId
        )
    }
    
    // MARK: - Real-time Subscription
    
    /// Subscribe to building stats updates for real-time color changes
    func subscribeToBuildingStats(
        campaignId: String,
        onUpdate: @escaping @Sendable (BuildingStats) -> Void
    ) async throws -> RealtimeChannelV2 {
        let channel = supabaseClient.channel("building-stats-\(campaignId)")

        let updates = channel.postgresChange(
            AnyAction.self,
            schema: "public",
            table: "building_stats",
            filter: .eq("campaign_id", value: campaignId)
        )

        Task {
            for await action in updates {
                let record: [String: AnyJSON]
                switch action {
                case .insert(let insert):
                    record = insert.record
                case .update(let update):
                    record = update.record
                case .delete:
                    continue
                }

                guard let gersId = record["gers_id"]?.stringValue,
                      let status = record["status"]?.stringValue else {
                    continue
                }
                let scansTotal = record["scans_total"]?.intValue
                    ?? Int(record["scans_total"]?.doubleValue ?? 0)
                onUpdate(
                    BuildingStats(
                        gersId: gersId,
                        status: status,
                        scansTotal: scansTotal
                    )
                )
            }
        }

        try await channel.subscribeWithError()
        print("📡 [BuildingLinkService] Subscribed to building stats for campaign: \(campaignId)")

        return channel
    }

    // MARK: - HTTP Helpers

    private func authorizedDataRequest(
        url: URL,
        method: String = "GET",
        body: Data? = nil,
        timeoutInterval: TimeInterval = 90,
        suppressHTTPWarning: Bool = false,
        additionalHeaders: [String: String] = [:]
    ) async throws -> (Data, URLResponse) {
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.timeoutInterval = timeoutInterval
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if body != nil {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        request.httpBody = body

        if let session = try? await supabaseClient.auth.session {
            request.setValue("Bearer \(session.accessToken)", forHTTPHeaderField: "Authorization")
        }
        for (name, value) in additionalHeaders {
            request.setValue(value, forHTTPHeaderField: name)
        }

        let result = try await URLSession.shared.data(for: request)
        if let httpResponse = result.1 as? HTTPURLResponse,
           !(200..<300).contains(httpResponse.statusCode),
           !suppressHTTPWarning {
            print("⚠️ [BuildingLinkService] HTTP \(httpResponse.statusCode) \(method) \(url.absoluteString)")
        }
        return result
    }

    private func ensureSuccessfulResponse(_ response: URLResponse, data: Data, logFailures: Bool = true) throws {
        guard let httpResponse = response as? HTTPURLResponse else {
            throw BuildingLinkError.fetchFailed
        }
        let statusCode = httpResponse.statusCode
        guard (200..<300).contains(statusCode) else {
            if let apiError = try? JSONDecoder().decode(APIErrorResponse.self, from: data),
               !apiError.error.isEmpty {
                if logFailures {
                    print("⚠️ [BuildingLinkService] HTTP \(statusCode) API error: \(apiError.error)")
                }
                if [
                    "CLIENT_UPGRADE_REQUIRED", "WORKSPACE_HOME_ALREADY_VISITED", "REVISION_CONFLICT", "TEAMMATE_STATUS_LOCKED",
                    "OVERRIDE_REASON_REQUIRED", "IDEMPOTENCY_KEY_REUSED"
                ].contains(apiError.error) {
                    let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
                    let canonicalStateJSON: String?
                    if let state = root?["canonical_state"],
                       JSONSerialization.isValidJSONObject(state),
                       let stateData = try? JSONSerialization.data(withJSONObject: state) {
                        canonicalStateJSON = String(data: stateData, encoding: .utf8)
                    } else {
                        canonicalStateJSON = nil
                    }
                    throw CampaignMutationClientError.rejected(
                        code: apiError.error,
                        canonicalStateJSON: canonicalStateJSON
                    )
                }
                throw ManualShapeServiceError.api(apiError.error)
            }
            let responseText = String(data: data, encoding: .utf8)?
                .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""

            if !responseText.isEmpty {
                let previewLen = 200
                let preview = String(responseText.prefix(previewLen))
                let suffix = responseText.count > previewLen ? "…" : ""
                if logFailures {
                    print("⚠️ [BuildingLinkService] HTTP \(statusCode) body preview: \(preview)\(suffix)")
                }

                if Self.responseBodyLooksLikeHTML(responseText) {
                    throw ManualShapeServiceError.api(
                        "The server returned a web page instead of data (HTTP \(statusCode)). The API may not be deployed yet, or the server URL may be wrong. Try again later or contact support."
                    )
                }

                let maxPlaintext = 400
                if responseText.count > maxPlaintext {
                    let truncated = String(responseText.prefix(maxPlaintext)) + "…"
                    throw ManualShapeServiceError.api("Request failed (HTTP \(statusCode)): \(truncated)")
                }
                throw ManualShapeServiceError.api(responseText)
            }
            throw BuildingLinkError.fetchFailed
        }
    }

    private func deleteBuildingAndAddressesFallback(campaignId: String, buildingId: String) async throws {
        guard (try? await supabaseClient.auth.session) != nil else {
            throw BuildingLinkError.notAuthenticated
        }

        let resolvedBuilding = try await resolveBuildingIdentity(buildingId: buildingId)
        let publicBuildingId = (resolvedBuilding?.gersId?.isEmpty == false ? resolvedBuilding?.gersId : resolvedBuilding?.id) ?? buildingId

        var linkedAddressIds: [String] = []

        if let rowId = resolvedBuilding?.id {
            let links: [RawBuildingAddressLink] = try await supabaseClient
                .from("building_address_links")
                .select("*")
                .eq("campaign_id", value: campaignId)
                .eq("building_id", value: rowId)
                .execute()
                .value

            linkedAddressIds.append(contentsOf: links.map(\.addressId))
        }

        let buildingAddresses: [FallbackAddressRow] = try await supabaseClient
            .from("campaign_addresses")
            .select("id")
            .eq("campaign_id", value: campaignId)
            .eq("building_gers_id", value: publicBuildingId)
            .execute()
            .value

        linkedAddressIds.append(contentsOf: buildingAddresses.map(\.id))
        linkedAddressIds = Array(Set(linkedAddressIds))

        do {
            try await supabaseClient
                .from("campaign_hidden_buildings")
                .upsert(
                    [
                        [
                            "campaign_id": campaignId,
                            "public_building_id": publicBuildingId
                        ]
                    ]
                )
                .execute()
        } catch {
            print("⚠️ [BuildingLinkService] Hidden building fallback skipped: \(error.localizedDescription)")
        }

        if !linkedAddressIds.isEmpty {
            try await supabaseClient
                .from("campaign_addresses")
                .delete()
                .eq("campaign_id", value: campaignId)
                .in("id", values: linkedAddressIds)
                .execute()
        }

        if let rowId = resolvedBuilding?.id {
            _ = try? await supabaseClient
                .from("building_address_links")
                .delete()
                .eq("campaign_id", value: campaignId)
                .eq("building_id", value: rowId)
                .execute()
        }

        _ = try? await supabaseClient
            .from("building_stats")
            .delete()
            .eq("campaign_id", value: campaignId)
            .eq("gers_id", value: publicBuildingId)
            .execute()

        _ = try? await supabaseClient
            .from("building_units")
            .delete()
            .eq("campaign_id", value: campaignId)
            .eq("parent_building_id", value: publicBuildingId)
            .execute()

        if let resolvedBuilding,
           resolvedBuilding.campaignId == campaignId {
            _ = try? await supabaseClient
                .from("buildings")
                .delete()
                .eq("id", value: resolvedBuilding.id)
                .execute()
        }
    }

    private func resolveBuildingIdentity(buildingId: String) async throws -> FallbackBuildingRow? {
        let normalized = buildingId.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalized.isEmpty else { return nil }

        let allBuildings: [FallbackBuildingRow] = try await supabaseClient
            .from("buildings")
            .select("id, gers_id, campaign_id")
            .execute()
            .value

        return allBuildings.first { row in
            row.id.caseInsensitiveCompare(normalized) == .orderedSame ||
            row.gersId?.caseInsensitiveCompare(normalized) == .orderedSame
        }
    }

    /// True when the body is almost certainly HTML (e.g. Next.js error/404 page) rather than an API JSON error.
    private static func responseBodyLooksLikeHTML(_ text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if trimmed.hasPrefix("<!doctype html") { return true }
        if trimmed.hasPrefix("<html") { return true }
        if text.contains("/_next/static/") { return true }
        return false
    }

    private static func geoJSONDictionary(from geometry: MapFeatureGeoJSONGeometry) -> [String: Any]? {
        guard let data = try? JSONEncoder().encode(geometry),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              JSONSerialization.isValidJSONObject(object) else {
            return nil
        }
        return object
    }
}

private struct RawBuildingAddressLink: Codable {
    let id: String
    let buildingId: String
    let addressId: String
    let matchType: String
    let confidence: Double
    let isMultiUnit: Bool
    let unitCount: Int

    enum CodingKeys: String, CodingKey {
        case id
        case buildingId = "building_id"
        case addressId = "address_id"
        case matchType = "match_type"
        case confidence
        case isMultiUnit = "is_multi_unit"
        case unitCount = "unit_count"
    }
}

private struct BuildingIdentityRow: Codable {
    let id: String
    let gersId: String?

    enum CodingKeys: String, CodingKey {
        case id
        case gersId = "gers_id"
    }
}

private struct FallbackBuildingRow: Codable {
    let id: String
    let gersId: String?
    let campaignId: String?

    enum CodingKeys: String, CodingKey {
        case id
        case gersId = "gers_id"
        case campaignId = "campaign_id"
    }
}

private struct FallbackAddressRow: Codable {
    let id: String
}

struct ManualAddressCreateInput {
    let coordinate: CLLocationCoordinate2D
    let formatted: String
    let houseNumber: String?
    let streetName: String?
    let locality: String?
    let region: String?
    let postalCode: String?
    let country: String?
    let buildingId: String?
    let addressProvenance: String?
    let userConfirmed: Bool
    let parcelId: String?
    let campaignParcelId: String?
    let hasParcelLink: Bool?

    init(
        coordinate: CLLocationCoordinate2D,
        formatted: String,
        houseNumber: String?,
        streetName: String?,
        locality: String?,
        region: String?,
        postalCode: String?,
        country: String?,
        buildingId: String?,
        addressProvenance: String? = nil,
        userConfirmed: Bool = true,
        parcelId: String? = nil,
        campaignParcelId: String? = nil,
        hasParcelLink: Bool? = nil
    ) {
        self.coordinate = coordinate
        self.formatted = formatted
        self.houseNumber = houseNumber
        self.streetName = streetName
        self.locality = locality
        self.region = region
        self.postalCode = postalCode
        self.country = country
        self.buildingId = buildingId
        self.addressProvenance = addressProvenance
        self.userConfirmed = userConfirmed
        self.parcelId = parcelId
        self.campaignParcelId = campaignParcelId
        self.hasParcelLink = hasParcelLink
    }
}

enum ManualAddressCreateSyncBehavior {
    case waitForRemoteWhenOnline
    case enqueueAndReturnLocal
}

struct ManualBuildingCreateInput {
    let polygon: [CLLocationCoordinate2D]
    let heightMeters: Double
    let unitsCount: Int
    let levels: Int
    let addressIds: [String]
}

struct ManualAddressCreateResponse: Decodable {
    let address: CampaignAddressResponse
    let linkedBuildingId: String?
    let parcelWarning: String?

    enum CodingKeys: String, CodingKey {
        case address
        case linkedBuildingId = "linked_building_id"
        case parcelWarning = "parcel_warning"
    }

    init(address: CampaignAddressResponse, linkedBuildingId: String?) {
        self.address = address
        self.linkedBuildingId = linkedBuildingId
        self.parcelWarning = nil
    }
}

struct ManualBuildingCreateResponse: Decodable {
    let building: ManualBuildingResponse
    let linkedAddressIds: [String]

    enum CodingKeys: String, CodingKey {
        case building
        case linkedAddressIds = "linked_address_ids"
    }
}

struct ManualBuildingResponse: Decodable {
    let id: String
    let rowId: String
    let source: String
    let heightMeters: Double?
    let unitsCount: Int?

    enum CodingKeys: String, CodingKey {
        case id
        case rowId = "row_id"
        case source
        case heightMeters = "height_m"
        case unitsCount = "units_count"
    }
}

struct BuildingAddressCandidateResponse: Decodable {
    let buildingId: String
    let radiusMeters: Double
    let trustDecision: AddressCandidateTrustDecision?
    let candidates: [BuildingAddressCandidate]

    enum CodingKeys: String, CodingKey {
        case buildingId = "building_id"
        case radiusMeters = "radius_meters"
        case trustDecision = "trust_decision"
        case candidates
    }
}

struct AddressCandidateTrustDecision: Decodable {
    let usedReverseGeocode: Bool
    let reason: String?
    let nearestCandidateDistanceMeters: Double?
    let nearestCandidateRejectedReason: String?

    enum CodingKeys: String, CodingKey {
        case usedReverseGeocode = "used_reverse_geocode"
        case reason
        case nearestCandidateDistanceMeters = "nearest_candidate_distance_m"
        case nearestCandidateRejectedReason = "nearest_candidate_rejected_reason"
    }
}

struct BuildingAddressCandidate: Identifiable, Decodable {
    let id: UUID
    let candidateType: String
    let isSynthetic: Bool
    let formatted: String?
    let formattedAddress: String?
    let houseNumber: String?
    let streetName: String?
    let street: String?
    let locality: String?
    let region: String?
    let postalCode: String?
    let country: String?
    let source: String?
    let coordinate: CandidateCoordinate
    let distanceMeters: Double
    let score: Double
    let reason: String
    let candidateReason: String?
    let confidenceLabel: String?
    let requiresConfirmation: Bool
    let trusted: Bool?
    let rejectedReason: String?
    let rank: Int?
    let tier: String?
    let evidenceCodes: [String]
    let sourceKind: String?

    enum CodingKeys: String, CodingKey {
        case id
        case candidateType = "candidate_type"
        case isSynthetic = "is_synthetic"
        case formatted
        case formattedAddress = "formatted_address"
        case houseNumber = "house_number"
        case streetName = "street_name"
        case street
        case locality
        case region
        case postalCode = "postal_code"
        case country
        case source
        case coordinate
        case distanceMeters = "distance_meters"
        case score
        case reason
        case candidateReason = "candidate_reason"
        case confidenceLabel = "confidence_label"
        case requiresConfirmation = "requires_confirmation"
        case trusted
        case rejectedReason = "rejected_reason"
        case rank
        case tier
        case evidenceCodes = "evidence_codes"
        case sourceKind = "source_kind"
    }

    init(
        id: UUID,
        candidateType: String = "official",
        isSynthetic: Bool = false,
        formatted: String?,
        formattedAddress: String? = nil,
        houseNumber: String?,
        streetName: String?,
        street: String? = nil,
        locality: String? = nil,
        region: String? = nil,
        postalCode: String? = nil,
        country: String? = nil,
        source: String?,
        coordinate: CandidateCoordinate,
        distanceMeters: Double,
        score: Double,
        reason: String,
        candidateReason: String? = nil,
        confidenceLabel: String? = nil,
        requiresConfirmation: Bool,
        trusted: Bool? = nil,
        rejectedReason: String? = nil,
        rank: Int? = nil,
        tier: String? = nil,
        evidenceCodes: [String] = [],
        sourceKind: String? = nil
    ) {
        self.id = id
        self.candidateType = candidateType
        self.isSynthetic = isSynthetic
        self.formatted = formatted
        self.formattedAddress = formattedAddress
        self.houseNumber = houseNumber
        self.streetName = streetName
        self.street = street
        self.locality = locality
        self.region = region
        self.postalCode = postalCode
        self.country = country
        self.source = source
        self.coordinate = coordinate
        self.distanceMeters = distanceMeters
        self.score = score
        self.reason = reason
        self.candidateReason = candidateReason
        self.confidenceLabel = confidenceLabel
        self.requiresConfirmation = requiresConfirmation
        self.trusted = trusted
        self.rejectedReason = rejectedReason
        self.rank = rank
        self.tier = tier
        self.evidenceCodes = evidenceCodes
        self.sourceKind = sourceKind
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        let decodedCandidateType = (try? container.decodeIfPresent(String.self, forKey: .candidateType)) ?? "official"
        let decodedIsSynthetic = (try? container.decodeIfPresent(Bool.self, forKey: .isSynthetic)) ?? false
        candidateType = decodedCandidateType
        isSynthetic = decodedIsSynthetic
        formatted = try? container.decodeIfPresent(String.self, forKey: .formatted)
        formattedAddress = try? container.decodeIfPresent(String.self, forKey: .formattedAddress)
        houseNumber = try? container.decodeIfPresent(String.self, forKey: .houseNumber)
        streetName = try? container.decodeIfPresent(String.self, forKey: .streetName)
        street = try? container.decodeIfPresent(String.self, forKey: .street)
        locality = try? container.decodeIfPresent(String.self, forKey: .locality)
        region = try? container.decodeIfPresent(String.self, forKey: .region)
        postalCode = try? container.decodeIfPresent(String.self, forKey: .postalCode)
        country = try? container.decodeIfPresent(String.self, forKey: .country)
        source = try? container.decodeIfPresent(String.self, forKey: .source)
        coordinate = try container.decode(CandidateCoordinate.self, forKey: .coordinate)
        distanceMeters = (try? container.decodeIfPresent(Double.self, forKey: .distanceMeters)) ?? 0
        score = (try? container.decodeIfPresent(Double.self, forKey: .score)) ?? 0
        reason = (try? container.decodeIfPresent(String.self, forKey: .reason)) ?? "Suggested address"
        candidateReason = try? container.decodeIfPresent(String.self, forKey: .candidateReason)
        confidenceLabel = try? container.decodeIfPresent(String.self, forKey: .confidenceLabel)
        requiresConfirmation = (try? container.decodeIfPresent(Bool.self, forKey: CodingKeys.requiresConfirmation))
            ?? (decodedCandidateType == "reverse_geocode" || decodedIsSynthetic)
        trusted = try? container.decodeIfPresent(Bool.self, forKey: .trusted)
        rejectedReason = try? container.decodeIfPresent(String.self, forKey: .rejectedReason)
        rank = try? container.decodeIfPresent(Int.self, forKey: .rank)
        tier = try? container.decodeIfPresent(String.self, forKey: .tier)
        evidenceCodes = (try? container.decodeIfPresent([String].self, forKey: .evidenceCodes)) ?? []
        sourceKind = try? container.decodeIfPresent(String.self, forKey: .sourceKind)
    }

    var isReverseGeocode: Bool {
        candidateType == "reverse_geocode" || isSynthetic
    }

    var displayAddress: String {
        let text = ((isReverseGeocode ? reverseGeocodeStreetLine : nil)
            ?? formattedAddress
            ?? formatted
            ?? "\(houseNumber ?? "") \(streetName ?? street ?? "")")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? "Address" : text
    }

    var resolvedStreetName: String? {
        let value = (streetName ?? street)?.trimmingCharacters(in: .whitespacesAndNewlines)
        return value?.isEmpty == false ? value : nil
    }

    var reverseGeocodeStreetLine: String? {
        let number = Self.cleanedAddressComponent(houseNumber)
        let street = Self.cleanedAddressComponent(resolvedStreetName)
        if let number, let street {
            return Self.streetLine(street, startsWithHouseNumber: number) ? street : "\(number) \(street)"
        }
        if let street {
            return street
        }
        guard let formatted = Self.cleanedAddressComponent(formattedAddress ?? formatted),
              let firstLine = formatted.split(separator: ",", maxSplits: 1).first else {
            return nil
        }
        return Self.cleanedAddressComponent(String(firstLine))
    }

    private static func cleanedAddressComponent(_ value: String?) -> String? {
        let cleaned = (value ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        return cleaned.isEmpty ? nil : cleaned
    }

    private static func streetLine(_ street: String, startsWithHouseNumber houseNumber: String) -> Bool {
        street.range(
            of: #"^\#(NSRegularExpression.escapedPattern(for: houseNumber))(\b|\s)"#,
            options: [.regularExpression, .caseInsensitive]
        ) != nil
    }
}

struct CandidateCoordinate: Decodable {
    let longitude: Double
    let latitude: Double

    enum CodingKeys: String, CodingKey {
        case longitude
        case latitude
        case lng
        case lat
    }

    init(longitude: Double, latitude: Double) {
        self.longitude = longitude
        self.latitude = latitude
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let lon = (try? container.decodeIfPresent(Double.self, forKey: .longitude))
            ?? (try? container.decodeIfPresent(Double.self, forKey: .lng))
        let lat = (try? container.decodeIfPresent(Double.self, forKey: .latitude))
            ?? (try? container.decodeIfPresent(Double.self, forKey: .lat))
        guard let lon, let lat else {
            throw DecodingError.keyNotFound(
                CodingKeys.longitude,
                DecodingError.Context(codingPath: decoder.codingPath, debugDescription: "Candidate coordinate requires longitude/latitude or lng/lat")
            )
        }
        longitude = lon
        latitude = lat
    }

    var clCoordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }
}

struct BuildingAddressMutationResponse: Decodable {
    let linkedAddressIds: [UUID]
    let unitCount: Int
    let deleted: Bool?
    let includesLinkedAddressIds: Bool

    enum CodingKeys: String, CodingKey {
        case linkedAddressIds = "linked_address_ids"
        case unitCount = "unit_count"
        case deleted
    }

    init(
        linkedAddressIds: [UUID],
        unitCount: Int? = nil,
        deleted: Bool? = nil,
        includesLinkedAddressIds: Bool = true
    ) {
        self.linkedAddressIds = linkedAddressIds
        self.unitCount = unitCount ?? linkedAddressIds.count
        self.deleted = deleted
        self.includesLinkedAddressIds = includesLinkedAddressIds
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        includesLinkedAddressIds = container.contains(.linkedAddressIds)
        linkedAddressIds = (try? container.decodeIfPresent([UUID].self, forKey: .linkedAddressIds)) ?? []
        unitCount = (try? container.decodeIfPresent(Int.self, forKey: .unitCount)) ?? max(linkedAddressIds.count, 0)
        deleted = try? container.decodeIfPresent(Bool.self, forKey: .deleted)
    }
}

struct APIErrorResponse: Decodable {
    let error: String
}

enum ManualShapeServiceError: LocalizedError {
    case api(String)

    var errorDescription: String? {
        switch self {
        case .api(let message):
            return message
        }
    }
}

// MARK: - Supporting Types

struct CampaignTileReadinessError: LocalizedError {
    let status: String
    var errorDescription: String? {
        status == "preparing" ? "Your campaign map is still preparing. Please try again shortly." :
            "Your campaign map could not finish preparing. Please try again."
    }
}

enum BuildingLinkError: LocalizedError {
    case invalidURL
    case fetchFailed
    case decodingFailed
    case notAuthenticated
    case parcelLinkFailed(String)

    var errorDescription: String? {
        switch self {
        case .invalidURL:
            return "The app couldn't build the request URL."
        case .fetchFailed:
            return "The request couldn't be completed."
        case .decodingFailed:
            return "The server response couldn't be read."
        case .notAuthenticated:
            return "You need to sign in again before making this change."
        case .parcelLinkFailed(let reason):
            return "The pin was saved, but its parcel link could not be confirmed (\(reason))."
        }
    }
}
