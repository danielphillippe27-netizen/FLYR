import Foundation
import GRDB
import CoreLocation

struct CampaignDownloadState: Codable, Equatable, Sendable {
    let campaignId: String
    let status: String
    let progress: Double
    let startedAt: Date?
    let completedAt: Date?
    let errorMessage: String?
    let lastSyncedAt: Date?

    var isAvailableOffline: Bool {
        status == "ready"
    }
}

struct OfflineCampaignMapBundle: Sendable {
    let buildings: BuildingFeatureCollection
    let addresses: AddressFeatureCollection
    let parcels: ParcelFeatureCollection
    let roads: RoadFeatureCollection
    let addressOrphans: [AnyCodable]
    let buildingOrphans: [AnyCodable]
    let buildingUnits: [CanonicalTownhouseUnit]
    let metadata: CachedCampaignMapBundleMetadata?
}

struct CachedCampaignMapBundleMetadata: Sendable {
    let campaignId: String
    let assetSignature: String?
    let sourceVersion: String?
    let displayModeHint: String?
    let linksStatus: String?
    let countsJSON: String?
    let layerFetchedAtJSON: String?
    let reconciliationJSON: String?
    let reconciliationReportJSON: String?
    let addressOrphansJSON: String?
    let buildingOrphansJSON: String?
    let buildingUnitsJSON: String?
    let builtAt: String?
    let expiresAt: String?
    let updatedAt: String?

    var isFresh: Bool {
        guard let expiresAtDate = OfflineDateCodec.date(from: expiresAt) else { return false }
        return expiresAtDate > Date()
    }

    var renderVersion: String? {
        guard let countsJSON,
              let data = countsJSON.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }
        return object["render_version"] as? String
    }

    var canonicalAddressCount: Int? {
        guard let countsJSON,
              let data = countsJSON.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let count = object["addresses"] as? Int, count >= 0 else { return nil }
        return count
    }

    var hasCurrentRenderVersion: Bool {
        renderVersion == CanonicalCampaignMapBundleCounts.currentRenderVersion
    }

    var requiresClientFallback: Bool {
        linksStatus?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased() == "client_fallback_required"
    }

    var canonicalLinksAreReady: Bool {
        switch linksStatus?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "ok", "fresh", "ready":
            return true
        default:
            return false
        }
    }

    var hasUsableFreshCanonicalBundle: Bool {
        isFresh && hasCurrentRenderVersion && canonicalLinksAreReady && !requiresClientFallback
    }

    var cachedLinkCount: Int? {
        guard let countsJSON,
              let data = countsJSON.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }
        if let links = object["links"] as? Int {
            return links
        }
        return (object["links"] as? NSNumber)?.intValue
    }

    var reconciliation: CanonicalMapReconciliation? {
        guard let reconciliationJSON else { return nil }
        return OfflineJSONCodec.decode(CanonicalMapReconciliation.self, from: reconciliationJSON)
    }

    var reconciliationReport: CanonicalMapReconciliationReport? {
        guard let reconciliationReportJSON else { return nil }
        return OfflineJSONCodec.decode(CanonicalMapReconciliationReport.self, from: reconciliationReportJSON)
    }
}

struct CachedClientLinkBatch: Sendable {
    let summary: ClientLinkingSummary
    let assetSignature: String
}

struct CampaignOfflineAssetCounts: Sendable {
    let buildings: Int
    let addresses: Int
    let buildingLinks: Int
    let addressOrphans: Int
    let statuses: Int
    let roads: Int
    let metadata: Int
}

struct CampaignAddressOrphanSnapshot: Sendable {
    let addressId: String
    let nearestBuildingId: String?
    let nearestDistance: Double?
    let status: String?
    let suggestedStreet: String?
    let addressStreet: String?
    let coordinateJSON: String?
}

struct AddressCaptureMetadata: Sendable {
    let campaignId: UUID
    let addressId: UUID
    let contactName: String?
    let leadStatus: String?
    let productInterest: String?
    let followUpDate: Date?
    let rawTranscript: String?
    let aiSummary: String?
    let updatedAt: Date?
    let dirty: Bool
}

struct OfflineDeletedBuildingSnapshot: Sendable {
    let buildingIdentifiers: [String]
    let deletedAddressIds: [String]
    var pendingSync = false
}

private struct CachedCampaignRecord: Codable, FetchableRecord, PersistableRecord {
    static let databaseTableName = "cached_campaigns"

    let id: String
    let name: String?
    let mode: String?
    let boundaryGeoJSON: String?
    let payloadJSON: String?
    let downloadedAt: String?
    let updatedAt: String?

    enum Columns: String, ColumnExpression {
        case id
        case name
        case mode
        case boundaryGeoJSON = "boundary_geojson"
        case payloadJSON = "payload_json"
        case downloadedAt = "downloaded_at"
        case updatedAt = "updated_at"
    }

    enum CodingKeys: String, CodingKey {
        case id
        case name
        case mode
        case boundaryGeoJSON = "boundary_geojson"
        case payloadJSON = "payload_json"
        case downloadedAt = "downloaded_at"
        case updatedAt = "updated_at"
    }
}

private struct CachedBuildingRecord: Codable, FetchableRecord, PersistableRecord {
    static let databaseTableName = "cached_buildings"

    let id: String
    let campaignId: String
    let sourceId: String?
    let externalId: String?
    let geometryGeoJSON: String
    let propertiesJSON: String?
    let payloadJSON: String?
    let updatedAt: String?

    enum Columns: String, ColumnExpression {
        case id
        case campaignId = "campaign_id"
        case sourceId = "source_id"
        case externalId = "external_id"
        case geometryGeoJSON = "geometry_geojson"
        case propertiesJSON = "properties_json"
        case payloadJSON = "payload_json"
        case updatedAt = "updated_at"
    }

    enum CodingKeys: String, CodingKey {
        case id
        case campaignId = "campaign_id"
        case sourceId = "source_id"
        case externalId = "external_id"
        case geometryGeoJSON = "geometry_geojson"
        case propertiesJSON = "properties_json"
        case payloadJSON = "payload_json"
        case updatedAt = "updated_at"
    }
}

private struct CachedAddressRecord: Codable, FetchableRecord, PersistableRecord {
    static let databaseTableName = "cached_addresses"

    let id: String
    let campaignId: String
    let buildingId: String?
    let address: String?
    let unit: String?
    let city: String?
    let province: String?
    let postalCode: String?
    let latitude: Double?
    let longitude: Double?
    let payloadJSON: String?
    let updatedAt: String?

    enum Columns: String, ColumnExpression {
        case id
        case campaignId = "campaign_id"
        case buildingId = "building_id"
        case address
        case unit
        case city
        case province
        case postalCode = "postal_code"
        case latitude
        case longitude
        case payloadJSON = "payload_json"
        case updatedAt = "updated_at"
    }

    enum CodingKeys: String, CodingKey {
        case id
        case campaignId = "campaign_id"
        case buildingId = "building_id"
        case address
        case unit
        case city
        case province
        case postalCode = "postal_code"
        case latitude
        case longitude
        case payloadJSON = "payload_json"
        case updatedAt = "updated_at"
    }
}

private struct CachedParcelRecord: Codable, FetchableRecord, PersistableRecord {
    static let databaseTableName = "cached_parcels"

    let id: String
    let campaignId: String
    let externalId: String?
    let geometryGeoJSON: String
    let propertiesJSON: String?
    let payloadJSON: String?
    let updatedAt: String?

    enum Columns: String, ColumnExpression {
        case id
        case campaignId = "campaign_id"
        case externalId = "external_id"
        case geometryGeoJSON = "geometry_geojson"
        case propertiesJSON = "properties_json"
        case payloadJSON = "payload_json"
        case updatedAt = "updated_at"
    }

    enum CodingKeys: String, CodingKey {
        case id
        case campaignId = "campaign_id"
        case externalId = "external_id"
        case geometryGeoJSON = "geometry_geojson"
        case propertiesJSON = "properties_json"
        case payloadJSON = "payload_json"
        case updatedAt = "updated_at"
    }
}

private struct CachedCampaignMapBundleRecord: Codable, FetchableRecord, PersistableRecord {
    static let databaseTableName = "cached_campaign_map_bundles"

    let campaignId: String
    let assetSignature: String?
    let sourceVersion: String?
    let displayModeHint: String?
    let linksStatus: String?
    let countsJSON: String?
    let layerFetchedAtJSON: String?
    let reconciliationJSON: String?
    let reconciliationReportJSON: String?
    let addressOrphansJSON: String?
    let buildingOrphansJSON: String?
    let buildingUnitsJSON: String?
    let builtAt: String?
    let expiresAt: String?
    let updatedAt: String?

    enum Columns: String, ColumnExpression {
        case campaignId = "campaign_id"
        case assetSignature = "asset_signature"
        case sourceVersion = "source_version"
        case displayModeHint = "display_mode_hint"
        case linksStatus = "links_status"
        case countsJSON = "counts_json"
        case layerFetchedAtJSON = "layer_fetched_at_json"
        case reconciliationJSON = "reconciliation_json"
        case reconciliationReportJSON = "reconciliation_report_json"
        case addressOrphansJSON = "address_orphans_json"
        case buildingOrphansJSON = "building_orphans_json"
        case buildingUnitsJSON = "building_units_json"
        case builtAt = "built_at"
        case expiresAt = "expires_at"
        case updatedAt = "updated_at"
    }

    enum CodingKeys: String, CodingKey {
        case campaignId = "campaign_id"
        case assetSignature = "asset_signature"
        case sourceVersion = "source_version"
        case displayModeHint = "display_mode_hint"
        case linksStatus = "links_status"
        case countsJSON = "counts_json"
        case layerFetchedAtJSON = "layer_fetched_at_json"
        case reconciliationJSON = "reconciliation_json"
        case reconciliationReportJSON = "reconciliation_report_json"
        case addressOrphansJSON = "address_orphans_json"
        case buildingOrphansJSON = "building_orphans_json"
        case buildingUnitsJSON = "building_units_json"
        case builtAt = "built_at"
        case expiresAt = "expires_at"
        case updatedAt = "updated_at"
    }

    var metadata: CachedCampaignMapBundleMetadata {
        CachedCampaignMapBundleMetadata(
            campaignId: campaignId,
            assetSignature: assetSignature,
            sourceVersion: sourceVersion,
            displayModeHint: displayModeHint,
            linksStatus: linksStatus,
            countsJSON: countsJSON,
            layerFetchedAtJSON: layerFetchedAtJSON,
            reconciliationJSON: reconciliationJSON,
            reconciliationReportJSON: reconciliationReportJSON,
            addressOrphansJSON: addressOrphansJSON,
            buildingOrphansJSON: buildingOrphansJSON,
            buildingUnitsJSON: buildingUnitsJSON,
            builtAt: builtAt,
            expiresAt: expiresAt,
            updatedAt: updatedAt
        )
    }
}

private struct CachedBuildingAddressLinkRecord: Codable, FetchableRecord, PersistableRecord {
    static let databaseTableName = "cached_building_address_links"

    let id: String
    let campaignId: String
    let buildingId: String
    let addressId: String
    let confidence: Double?
    let source: String?
    let updatedAt: String?

    enum Columns: String, ColumnExpression {
        case id
        case campaignId = "campaign_id"
        case buildingId = "building_id"
        case addressId = "address_id"
        case confidence
        case source
        case updatedAt = "updated_at"
    }

    enum CodingKeys: String, CodingKey {
        case id
        case campaignId = "campaign_id"
        case buildingId = "building_id"
        case addressId = "address_id"
        case confidence
        case source
        case updatedAt = "updated_at"
    }
}

private struct CachedClientLinkBatchRecord: Codable, FetchableRecord, PersistableRecord {
    static let databaseTableName = "cached_client_link_batches"

    let campaignId: String
    let assetSignature: String
    let buildingCount: Int
    let addressCount: Int
    let parcelCount: Int
    let linkCount: Int
    let updatedAt: String?
    let publishedAt: String?

    enum CodingKeys: String, CodingKey {
        case campaignId = "campaign_id"
        case assetSignature = "asset_signature"
        case buildingCount = "building_count"
        case addressCount = "address_count"
        case parcelCount = "parcel_count"
        case linkCount = "link_count"
        case updatedAt = "updated_at"
        case publishedAt = "published_at"
    }
}

private struct CachedAddressOrphanRecord: Codable, FetchableRecord, PersistableRecord {
    static let databaseTableName = "cached_address_orphans"

    let id: String
    let campaignId: String
    let addressId: String
    let nearestBuildingId: String?
    let nearestDistance: Double?
    let status: String?
    let suggestedStreet: String?
    let addressStreet: String?
    let coordinateJSON: String?
    let updatedAt: String?

    enum Columns: String, ColumnExpression {
        case id
        case campaignId = "campaign_id"
        case addressId = "address_id"
        case nearestBuildingId = "nearest_building_id"
        case nearestDistance = "nearest_distance"
        case status
        case suggestedStreet = "suggested_street"
        case addressStreet = "address_street"
        case coordinateJSON = "coordinate_json"
        case updatedAt = "updated_at"
    }

    enum CodingKeys: String, CodingKey {
        case id
        case campaignId = "campaign_id"
        case addressId = "address_id"
        case nearestBuildingId = "nearest_building_id"
        case nearestDistance = "nearest_distance"
        case status
        case suggestedStreet = "suggested_street"
        case addressStreet = "address_street"
        case coordinateJSON = "coordinate_json"
        case updatedAt = "updated_at"
    }
}

private struct LocalFallbackBuildingRecord: Codable, FetchableRecord, PersistableRecord {
    static let databaseTableName = "local_fallback_buildings"

    let localGeometryId: String
    let campaignId: String
    let addressId: String
    let geometryGeoJSON: String
    let geometrySource: String
    let payloadJSON: String?
    let createdAt: String?
    let updatedAt: String?
    let syncStatus: String

    enum Columns: String, ColumnExpression {
        case localGeometryId = "local_geometry_id"
        case campaignId = "campaign_id"
        case addressId = "address_id"
        case geometryGeoJSON = "geometry_geojson"
        case geometrySource = "geometry_source"
        case payloadJSON = "payload_json"
        case createdAt = "created_at"
        case updatedAt = "updated_at"
        case syncStatus = "sync_status"
    }

    enum CodingKeys: String, CodingKey {
        case localGeometryId = "local_geometry_id"
        case campaignId = "campaign_id"
        case addressId = "address_id"
        case geometryGeoJSON = "geometry_geojson"
        case geometrySource = "geometry_source"
        case payloadJSON = "payload_json"
        case createdAt = "created_at"
        case updatedAt = "updated_at"
        case syncStatus = "sync_status"
    }
}

private struct CachedAddressStatusRecord: Codable, FetchableRecord, PersistableRecord {
    static let databaseTableName = "cached_address_statuses"

    let id: String
    let campaignId: String
    let addressId: String?
    let buildingId: String?
    let status: String?
    let outcome: String?
    let notes: String?
    let payloadJSON: String?
    let updatedAt: String?
    let dirty: Int

    enum Columns: String, ColumnExpression {
        case id
        case campaignId = "campaign_id"
        case addressId = "address_id"
        case buildingId = "building_id"
        case status
        case outcome
        case notes
        case payloadJSON = "payload_json"
        case updatedAt = "updated_at"
        case dirty
    }

    enum CodingKeys: String, CodingKey {
        case id
        case campaignId = "campaign_id"
        case addressId = "address_id"
        case buildingId = "building_id"
        case status
        case outcome
        case notes
        case payloadJSON = "payload_json"
        case updatedAt = "updated_at"
        case dirty
    }
}

private struct CachedRoadRecord: Codable, FetchableRecord, PersistableRecord {
    static let databaseTableName = "cached_roads"

    let id: String
    let campaignId: String
    let geometryGeoJSON: String
    let propertiesJSON: String?
    let updatedAt: String?

    enum Columns: String, ColumnExpression {
        case id
        case campaignId = "campaign_id"
        case geometryGeoJSON = "geometry_geojson"
        case propertiesJSON = "properties_json"
        case updatedAt = "updated_at"
    }

    enum CodingKeys: String, CodingKey {
        case id
        case campaignId = "campaign_id"
        case geometryGeoJSON = "geometry_geojson"
        case propertiesJSON = "properties_json"
        case updatedAt = "updated_at"
    }
}

private struct CampaignDownloadRecord: Codable, FetchableRecord, PersistableRecord {
    static let databaseTableName = "campaign_downloads"

    let campaignId: String
    let status: String?
    let progress: Double
    let startedAt: String?
    let completedAt: String?
    let errorMessage: String?
    let lastSyncedAt: String?

    enum Columns: String, ColumnExpression {
        case campaignId = "campaign_id"
        case status
        case progress
        case startedAt = "started_at"
        case completedAt = "completed_at"
        case errorMessage = "error_message"
        case lastSyncedAt = "last_synced_at"
    }

    enum CodingKeys: String, CodingKey {
        case campaignId = "campaign_id"
        case status
        case progress
        case startedAt = "started_at"
        case completedAt = "completed_at"
        case errorMessage = "error_message"
        case lastSyncedAt = "last_synced_at"
    }
}

private struct CachedAddressCaptureMetadataRecord: Codable, FetchableRecord, PersistableRecord {
    static let databaseTableName = "cached_address_capture_metadata"

    let id: String
    let campaignId: String
    let addressId: String
    let contactName: String?
    let leadStatus: String?
    let productInterest: String?
    let followUpDate: String?
    let rawTranscript: String?
    let aiSummary: String?
    let updatedAt: String?
    let dirty: Int

    enum Columns: String, ColumnExpression {
        case id
        case campaignId = "campaign_id"
        case addressId = "address_id"
        case contactName = "contact_name"
        case leadStatus = "lead_status"
        case productInterest = "product_interest"
        case followUpDate = "follow_up_date"
        case rawTranscript = "raw_transcript"
        case aiSummary = "ai_summary"
        case updatedAt = "updated_at"
        case dirty
    }

    enum CodingKeys: String, CodingKey {
        case id
        case campaignId = "campaign_id"
        case addressId = "address_id"
        case contactName = "contact_name"
        case leadStatus = "lead_status"
        case productInterest = "product_interest"
        case followUpDate = "follow_up_date"
        case rawTranscript = "raw_transcript"
        case aiSummary = "ai_summary"
        case updatedAt = "updated_at"
        case dirty
    }
}

extension AddressStatusRow {
    init(
        id: UUID,
        addressId: UUID,
        campaignId: UUID,
        status: AddressStatus,
        lastVisitedAt: Date?,
        notes: String?,
        visitCount: Int,
        lastActionBy: UUID?,
        lastSessionId: UUID?,
        lastHomeEventId: UUID?,
        revision: Int = 0,
        sourceOccurredAt: Date? = nil,
        lastClientMutationId: String? = nil,
        createdAt: Date,
        updatedAt: Date
    ) {
        self.id = id
        self.addressId = addressId
        self.campaignId = campaignId
        self.status = status
        self.lastVisitedAt = lastVisitedAt
        self.notes = notes
        self.visitCount = visitCount
        self.lastActionBy = lastActionBy
        self.lastSessionId = lastSessionId
        self.lastHomeEventId = lastHomeEventId
        self.revision = revision
        self.sourceOccurredAt = sourceOccurredAt
        self.lastClientMutationId = lastClientMutationId
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
}

extension AddressStatusRow: Encodable {
    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(addressId, forKey: .addressId)
        try container.encode(campaignId, forKey: .campaignId)
        try container.encode(status.rawValue, forKey: .status)
        try container.encodeIfPresent(lastVisitedAt, forKey: .lastVisitedAt)
        try container.encodeIfPresent(notes, forKey: .notes)
        try container.encode(visitCount, forKey: .visitCount)
        try container.encodeIfPresent(lastActionBy, forKey: .lastActionBy)
        try container.encodeIfPresent(lastSessionId, forKey: .lastSessionId)
        try container.encodeIfPresent(lastHomeEventId, forKey: .lastHomeEventId)
        try container.encode(revision, forKey: .revision)
        try container.encodeIfPresent(sourceOccurredAt, forKey: .sourceOccurredAt)
        try container.encodeIfPresent(lastClientMutationId, forKey: .lastClientMutationId)
        try container.encode(createdAt, forKey: .createdAt)
        try container.encode(updatedAt, forKey: .updatedAt)
    }
}

/// Keeps consecutive offline status mutations on the same address in the same
/// revision sequence the server will apply. A local write represents a pending
/// server revision, so the next local write must use it as its base instead of
/// repeatedly submitting the last downloaded server revision.
enum CampaignStatusRevisionChain {
    static func baseRevision(from currentRevision: Int?) -> Int {
        max(currentRevision ?? 0, 0)
    }

    static func optimisticRevision(after currentRevision: Int?) -> Int {
        baseRevision(from: currentRevision) + 1
    }
}

final class CampaignRepository {
    static let shared = CampaignRepository()

    private let dbQueue: DatabaseQueue
    // Access only inside dbQueue closures; map-table triggers invalidate affected campaigns.
    private var decodedMapBundles: [String: (revision: Int, bundle: OfflineCampaignMapBundle)] = [:]
    private var decodedMapBundleOrder: [String] = []
    private let decodedMapBundleLock = NSLock()

    private func cachedMapBundle(campaignId: String, revision: Int) -> OfflineCampaignMapBundle? {
        decodedMapBundleLock.lock(); defer { decodedMapBundleLock.unlock() }
        guard let cached = decodedMapBundles[campaignId], cached.revision == revision else { return nil }
        return cached.bundle
    }

    private func cacheMapBundle(_ bundle: OfflineCampaignMapBundle, campaignId: String, revision: Int) {
        decodedMapBundleLock.lock(); defer { decodedMapBundleLock.unlock() }
        decodedMapBundles[campaignId] = (revision, bundle)
        decodedMapBundleOrder.removeAll { $0 == campaignId }
        decodedMapBundleOrder.append(campaignId)
        while decodedMapBundleOrder.count > 2 {
            decodedMapBundles.removeValue(forKey: decodedMapBundleOrder.removeFirst())
        }
    }


    private let metadataReadQueue: DatabaseQueue?

    private init() {
        let queue = OfflineDatabase.shared.dbQueue
        dbQueue = queue
        // A short read on its own connection avoids waiting behind unrelated
        // work queued on the writer. If it cannot open, retain the old path.
        var configuration = Configuration()
        configuration.readonly = true
        metadataReadQueue = try? DatabaseQueue(path: queue.path, configuration: configuration)
    }

    init(dbQueue: DatabaseQueue, metadataReadQueue: DatabaseQueue? = nil) {
        self.dbQueue = dbQueue
        self.metadataReadQueue = metadataReadQueue
    }

    func upsertCampaign(
        id: String,
        name: String?,
        mode: String?,
        boundaryGeoJSON: String?,
        payloadJSON: String?,
        downloadedAt: Date?,
        updatedAt: Date = Date()
    ) async {
        let record = CachedCampaignRecord(
            id: id,
            name: name,
            mode: mode,
            boundaryGeoJSON: boundaryGeoJSON,
            payloadJSON: payloadJSON,
            downloadedAt: downloadedAt.map(OfflineDateCodec.string(from:)),
            updatedAt: OfflineDateCodec.string(from: updatedAt)
        )
        try? await dbQueue.write { db in
            try record.save(db)
        }
    }

    func upsertCampaignMetadataRows(
        _ rows: [CampaignDBRow],
        addressCounts: [UUID: Int],
        workspaceId: UUID
    ) async {
        let updatedAt = OfflineDateCodec.string(from: Date())
        let workspaceIdString = workspaceId.uuidString.lowercased()
        try? await dbQueue.write { db in
            for row in rows {
                let existing = try CachedCampaignRecord.fetchOne(db, key: row.id.uuidString)
                let payloadJSON = Self.campaignPayloadJSON(from: row, totalFlyers: addressCounts[row.id])
                    ?? existing?.payloadJSON
                let record = CachedCampaignRecord(
                    id: row.id.uuidString,
                    name: row.title,
                    mode: row.status?.rawValue ?? existing?.mode,
                    boundaryGeoJSON: existing?.boundaryGeoJSON,
                    payloadJSON: payloadJSON,
                    downloadedAt: existing?.downloadedAt,
                    updatedAt: updatedAt
                )
                try record.save(db)
                try db.execute(
                    sql: "UPDATE cached_campaigns SET workspace_id = ? WHERE id = ?",
                    arguments: [workspaceIdString, row.id.uuidString]
                )
            }
        }
    }

    func updateCachedCampaignStatus(campaignId: UUID, status: CampaignStatus) async {
        let id = campaignId.uuidString
        let updatedAt = OfflineDateCodec.string(from: Date())
        try? await dbQueue.write { db in
            guard let existing = try CachedCampaignRecord.fetchOne(db, key: id) else { return }
            let record = CachedCampaignRecord(
                id: existing.id,
                name: existing.name,
                mode: status.rawValue,
                boundaryGeoJSON: existing.boundaryGeoJSON,
                payloadJSON: Self.campaignPayloadJSON(existing.payloadJSON, updatingStatus: status),
                downloadedAt: existing.downloadedAt,
                updatedAt: updatedAt
            )
            try record.save(db)
        }
    }

    func removeCachedCampaign(campaignId: UUID) async {
        try? await dbQueue.write { db in
            try CachedCampaignRecord
                .filter(Column("id") == campaignId.uuidString)
                .deleteAll(db)
        }
    }

    func getCachedCampaigns(workspaceId: UUID) async -> [CampaignV2] {
        let workspaceIdString = workspaceId.uuidString.lowercased()
        return (try? await dbQueue.read { db in
            let campaignRecords = try CachedCampaignRecord
                .filter(Column("workspace_id") == workspaceIdString)
                .order(Column("updated_at").desc)
                .fetchAll(db)
            let addressCounts = try Self.cachedAddressCounts(db)

            let campaigns = campaignRecords.compactMap { record -> CampaignV2? in
                guard let campaignId = UUID(uuidString: record.id) else { return nil }
                return Self.cachedCampaign(
                    campaignId: campaignId,
                    record: record,
                    addressRecords: [],
                    cachedAddressCount: addressCounts[record.id]
                )
            }

            return campaigns.sorted { lhs, rhs in
                if lhs.createdAt != rhs.createdAt { return lhs.createdAt > rhs.createdAt }
                return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
            }
        }) ?? []
    }

    func getCachedCampaignAddressCounts(campaignIds: Set<UUID>) async -> [UUID: Int] {
        guard !campaignIds.isEmpty else { return [:] }
        let idStrings = Set(campaignIds.map { $0.uuidString.lowercased() })
        return (try? await dbQueue.read { db in
            let records = try CachedCampaignRecord.fetchAll(db)
            let cachedAddressCounts = try Self.cachedAddressCounts(db)
            return Dictionary(uniqueKeysWithValues: records.compactMap { record in
                guard idStrings.contains(record.id.lowercased()),
                      let campaignId = UUID(uuidString: record.id) else { return nil }
                let campaign = Self.cachedCampaign(
                    campaignId: campaignId,
                    record: record,
                    addressRecords: [],
                    cachedAddressCount: cachedAddressCounts[record.id]
                )
                return (campaignId, campaign.houseCount)
            })
        }) ?? [:]
    }

    func getRecentlyUpdatedCampaignIds(since cutoff: Date) async -> [UUID] {
        let cutoffString = OfflineDateCodec.string(from: cutoff)
        return (try? await dbQueue.read { db in
            try CachedCampaignRecord
                .filter(Column("updated_at") >= cutoffString)
                .order(Column("updated_at").desc)
                .fetchAll(db)
                .compactMap { UUID(uuidString: $0.id) }
        }) ?? []
    }

    func offlineCampaignEvictionCandidates(excluding excludedCampaignIds: Set<UUID>) async -> [UUID] {
        let excludedIds = Set(excludedCampaignIds.map(\.uuidString))
        return (try? await dbQueue.read { db in
            // Pending mutations may reference campaign data indirectly. Until every
            // mutation has a reliable campaign key, retain all assets while any
            // unsynced work exists rather than risk deleting its local context.
            let pending = try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM sync_outbox WHERE synced_at IS NULL") ?? 0
            guard pending == 0 else { return [] }
            return try CachedCampaignRecord
                .order(Column("updated_at").asc)
                .fetchAll(db)
                .compactMap { record in
                    guard !excludedIds.contains(record.id) else { return nil }
                    return UUID(uuidString: record.id)
                }
        }) ?? []
    }

    func estimatedOfflineStorageBytes() async -> Int64 {
        let rootURL = OfflineDatabase.shared.storageDirectory
        var total: Int64 = 0
        guard let enumerator = FileManager.default.enumerator(
            at: rootURL,
            includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey],
            options: [.skipsHiddenFiles]
        ) else {
            return 0
        }

        for case let url as URL in enumerator {
            guard let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]),
                  values.isRegularFile == true else {
                continue
            }
            total += Int64(values.fileSize ?? 0)
        }
        return total
    }

    func evictOfflineAssets(campaignId: UUID) async {
        let campaignIdString = campaignId.uuidString
        try? await dbQueue.write { db in
            // Recheck in the same database transaction as deletion: a user may
            // have made a change since the eviction candidates were selected.
            let pending = try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM sync_outbox WHERE synced_at IS NULL") ?? 0
            guard pending == 0 else { return }
            let campaignScopedTables = [
                "cached_buildings",
                "cached_addresses",
                "cached_parcels",
                "cached_campaign_map_bundles",
                "cached_building_address_links",
                "cached_client_link_batches",
                "cached_address_orphans",
                "cached_address_statuses",
                "cached_roads",
                "cached_address_capture_metadata",
                "local_fallback_buildings",
                "cached_contacts"
            ]
            for table in campaignScopedTables {
                try db.execute(sql: "DELETE FROM \(table) WHERE campaign_id = ?", arguments: [campaignIdString])
            }

            try db.execute(
                sql: """
                DELETE FROM cached_contact_activities
                WHERE contact_id NOT IN (SELECT id FROM cached_contacts)
                """
            )
            try db.execute(sql: "DELETE FROM campaign_downloads WHERE campaign_id = ?", arguments: [campaignIdString])

            if let existing = try CachedCampaignRecord.fetchOne(db, key: campaignIdString) {
                let record = CachedCampaignRecord(
                    id: existing.id,
                    name: existing.name,
                    mode: existing.mode,
                    boundaryGeoJSON: existing.boundaryGeoJSON,
                    payloadJSON: existing.payloadJSON,
                    downloadedAt: nil,
                    updatedAt: OfflineDateCodec.string(from: Date())
                )
                try record.save(db)
            }
        }
    }

    func getCampaignBoundaryCoordinates(campaignId: String) async -> [CLLocationCoordinate2D]? {
        try? await dbQueue.read { db in
            guard let record = try CachedCampaignRecord
                .filter(Column("id") == campaignId)
                .fetchOne(db),
                  let boundaryGeoJSON = record.boundaryGeoJSON,
                  let data = boundaryGeoJSON.data(using: .utf8),
                  let polygon = try? JSONDecoder().decode(GeoJSONPolygon.self, from: data) else {
                return nil
            }

            let ring = polygon.coordinates.first ?? []
            let coordinates = ring.compactMap { point -> CLLocationCoordinate2D? in
                guard point.count >= 2 else { return nil }
                let coordinate = CLLocationCoordinate2D(latitude: point[1], longitude: point[0])
                return CLLocationCoordinate2DIsValid(coordinate) ? coordinate : nil
            }

            return coordinates.isEmpty ? nil : coordinates
        }
    }

    func getCachedCampaign(campaignId: UUID) async -> CampaignV2? {
        let campaignIdString = campaignId.uuidString
        return try? await dbQueue.read { db in
            let campaignRecord = try CachedCampaignRecord
                .filter(Column("id") == campaignIdString)
                .fetchOne(db)
            let addressRecords = try CachedAddressRecord
                .filter(Column("campaign_id") == campaignIdString)
                .fetchAll(db)

            guard campaignRecord != nil || !addressRecords.isEmpty else {
                return nil
            }

            return Self.cachedCampaign(
                campaignId: campaignId,
                record: campaignRecord,
                addressRecords: addressRecords
            )
        }
    }

    func getCachedAddressRows(campaignId: UUID) async -> [CampaignAddressRow] {
        let campaignIdString = campaignId.uuidString
        return (try? await dbQueue.read { db in
            let records = try CachedAddressRecord
                .filter(Column("campaign_id") == campaignIdString)
                .fetchAll(db)
            return Self.addressRows(from: records, campaignId: campaignIdString)
        }) ?? []
    }

    func upsertBuildings(campaignId: String, features: [BuildingFeature]) async {
        let updatedAt = OfflineDateCodec.string(from: Date())
        try? await dbQueue.write { db in
            try CachedBuildingRecord.filter(Column("campaign_id") == campaignId).deleteAll(db)
            for feature in features {
                let sourceId = feature.properties.canonicalBuildingIdentifier ?? feature.id ?? UUID().uuidString
                let record = CachedBuildingRecord(
                    id: cacheScopedId(campaignId: campaignId, entityId: sourceId),
                    campaignId: campaignId,
                    sourceId: sourceId,
                    externalId: feature.properties.gersId ?? feature.properties.buildingId,
                    geometryGeoJSON: OfflineJSONCodec.encodeMapCache(feature.geometry) ?? "{}",
                    propertiesJSON: OfflineJSONCodec.encode(feature.properties),
                    payloadJSON: OfflineJSONCodec.encodeMapCache(feature),
                    updatedAt: updatedAt
                )
                try record.save(db)
            }
        }
    }

    func upsertAddresses(campaignId: String, features: [AddressFeature]) async {
        let updatedAt = OfflineDateCodec.string(from: Date())
        try? await dbQueue.write { db in
            let pendingLocations = try Self.pendingManualAddressRecords(in: db, campaignId: campaignId)
            let pendingIds = try Self.pendingAddressMutationIds(in: db, campaignId: campaignId)
            try CachedAddressRecord.filter(Column("campaign_id") == campaignId).deleteAll(db)
            for feature in features {
                let sourceId = feature.properties.id ?? feature.id ?? UUID().uuidString
                guard !pendingIds.contains(sourceId.lowercased()) else { continue }
                let coordinate = feature.geometry.asPoint
                let formatted = feature.properties.formatted?.trimmingCharacters(in: .whitespacesAndNewlines)
                let record = CachedAddressRecord(
                    id: cacheScopedId(campaignId: campaignId, entityId: sourceId),
                    campaignId: campaignId,
                    buildingId: feature.properties.buildingGersId,
                    address: formatted?.isEmpty == false ? formatted : [feature.properties.houseNumber, feature.properties.streetName].compactMap { $0 }.joined(separator: " "),
                    unit: nil,
                    city: feature.properties.locality,
                    province: nil,
                    postalCode: feature.properties.postalCode,
                    latitude: coordinate?[safe: 1],
                    longitude: coordinate?[safe: 0],
                    payloadJSON: OfflineJSONCodec.encodeMapCache(feature),
                    updatedAt: updatedAt
                )
                try record.save(db)
            }
            for record in pendingLocations { try record.save(db) }
        }
    }

    private static func pendingManualAddressRecords(in db: Database, campaignId: String) throws -> [CachedAddressRecord] {
        try CachedAddressRecord.fetchAll(db, sql: """
            SELECT a.* FROM cached_addresses a
            WHERE lower(a.campaign_id) = ? AND EXISTS (
                SELECT 1 FROM sync_outbox o
                WHERE o.operation IN ('create_manual_address', 'unlink_address_from_building',
                    'link_address_to_building', 'move_address', 'delete_address', 'delete_manual_address')
                  AND o.synced_at IS NULL
                  AND lower(o.entity_id) = lower(a.id)
            )
            """, arguments: [campaignId.lowercased()])
    }

    static func pendingAddressMutationIds(in db: Database, campaignId: String) throws -> Set<String> {
        Set(try String.fetchAll(db, sql: """
            SELECT lower(json_extract(CASE WHEN json_valid(payload_json) THEN payload_json ELSE '{}' END, '$.addressId')) FROM sync_outbox
            WHERE synced_at IS NULL AND json_valid(payload_json)
              AND operation IN ('create_manual_address', 'unlink_address_from_building',
                  'link_address_to_building', 'move_address', 'delete_address', 'delete_manual_address')
              AND lower(json_extract(CASE WHEN json_valid(payload_json) THEN payload_json ELSE '{}' END, '$.campaignId')) = ?
              AND json_extract(CASE WHEN json_valid(payload_json) THEN payload_json ELSE '{}' END, '$.addressId') IS NOT NULL
            """, arguments: [campaignId.lowercased()]))
    }

    func mergingPendingAddressMutations(campaignId: String, into addresses: AddressFeatureCollection) async -> AddressFeatureCollection {
        (try? await dbQueue.read { db in
            let pendingIds = try Self.pendingAddressMutationIds(in: db, campaignId: campaignId)
            let pendingFeatures = try Self.pendingManualAddressRecords(in: db, campaignId: campaignId)
                .compactMap { OfflineJSONCodec.decode(AddressFeature.self, from: $0.payloadJSON) }
            return AddressFeatureCollection(type: addresses.type, features:
                addresses.features.filter { !pendingIds.contains(($0.properties.id ?? $0.id ?? "").lowercased()) } + pendingFeatures)
        }) ?? addresses
    }

    /// The downloaded field index can lag a unit that was just saved or synced.
    func cachedBuildingUnitFeatures(campaignId: String, buildingIds: [String]) async -> [AddressFeature] {
        let identifiers = Set(buildingIds.map { $0.lowercased() }).filter { !$0.isEmpty }
        guard !identifiers.isEmpty else { return [] }
        let campaignKeys = Set([campaignId, campaignId.lowercased(), campaignId.uppercased()])
        return (try? await dbQueue.read { db in
            try CachedAddressRecord
                .filter(campaignKeys.contains(Column("campaign_id")))
                .filter(identifiers.contains(Column("building_id").collating(.nocase)))
                .fetchAll(db)
                .compactMap { record in
                    guard BuildingUnitLabels.unit(in: record.address ?? "") != nil else { return nil }
                    return OfflineJSONCodec.decode(AddressFeature.self, from: record.payloadJSON)
                }
        }) ?? []
    }

    /// A stale rendered footprint must reuse an already saved location after
    /// navigating away and back, rather than manufacture a second address UUID.
    func cachedBuildingLocation(campaignId: String, buildingId: String) async throws -> CachedBuildingLocation? {
        try await dbQueue.read { db in
            let records = try CachedAddressRecord.fetchAll(db, sql: """
                SELECT a.* FROM cached_addresses a
                JOIN cached_building_address_links l
                  ON lower(a.id) = lower(l.campaign_id || ':' || l.address_id)
                WHERE lower(l.campaign_id) = ? AND lower(l.building_id) = ?
                ORDER BY a.id
                """, arguments: [campaignId.lowercased(), buildingId.lowercased()])
            let ids = records.compactMap { Self.uuidValue(from: $0, campaignId: campaignId) }
            guard let record = records.first,
                  let id = Self.uuidValue(from: record, campaignId: campaignId),
                  let feature = OfflineJSONCodec.decode(AddressFeature.self, from: record.payloadJSON),
                  let latitude = record.latitude, let longitude = record.longitude else { return nil }
            let properties = feature.properties
            return CachedBuildingLocation(response: ManualAddressCreateResponse(
                address: CampaignAddressResponse(
                    id: id, houseNumber: properties.houseNumber, streetName: properties.streetName,
                    formatted: properties.formatted, locality: properties.locality,
                    region: record.province, postalCode: properties.postalCode, gersId: properties.gersId, buildingGersId: buildingId
                ), linkedBuildingId: buildingId
            ), coordinate: CLLocationCoordinate2D(latitude: latitude, longitude: longitude), linkedAddressIds: ids, source: properties.source)
        }
    }

    func upsertParcels(campaignId: String, features: [ParcelFeature]) async {
        let updatedAt = OfflineDateCodec.string(from: Date())
        try? await dbQueue.write { db in
            try CachedParcelRecord.filter(Column("campaign_id") == campaignId).deleteAll(db)
            for feature in features {
                let sourceId = feature.properties.parcelId
                    ?? feature.properties.externalId
                    ?? feature.properties.id
                    ?? feature.id
                    ?? UUID().uuidString
                let record = CachedParcelRecord(
                    id: cacheScopedId(campaignId: campaignId, entityId: sourceId),
                    campaignId: campaignId,
                    externalId: feature.properties.externalId ?? feature.properties.parcelId,
                    geometryGeoJSON: OfflineJSONCodec.encodeMapCache(feature.geometry) ?? "{}",
                    propertiesJSON: OfflineJSONCodec.encode(feature.properties),
                    payloadJSON: OfflineJSONCodec.encodeMapCache(feature),
                    updatedAt: updatedAt
                )
                try record.save(db)
            }
        }
    }

    func upsertManualAddressLocally(
        campaignId: String,
        addressId: UUID,
        input: ManualAddressCreateInput
    ) async {
        try? await persistManualAddressLocally(campaignId: campaignId, addressId: addressId, input: input)
    }

    /// The map exposes actions only after both the location and its creation
    /// request are committed together. A failed enqueue cannot leave a usable
    /// local address that will never exist on the server.
    func persistManualAddressLocally(
        campaignId: String,
        addressId: UUID,
        input: ManualAddressCreateInput,
        outboxEntry: OutboxEntry? = nil
    ) async throws {
        guard CLLocationCoordinate2DIsValid(input.coordinate),
              let geometry = Self.pointGeometry(for: input.coordinate) else {
            throw BuildingLinkError.fetchFailed
        }

        let trimmedFormatted = input.formatted.trimmingCharacters(in: .whitespacesAndNewlines)
        let formatted = trimmedFormatted.isEmpty ? "Manual Address" : trimmedFormatted
        let featureType = input.addressProvenance == "field_manual_pin" && input.buildingId == nil ? "manual_pin" : nil
        let updatedAt = OfflineDateCodec.string(from: Date())
        let feature = AddressFeature(
            type: "Feature",
            id: addressId.uuidString,
            geometry: geometry,
            properties: AddressProperties(
                id: addressId.uuidString,
                gersId: nil,
                buildingGersId: input.buildingId,
                houseNumber: input.houseNumber,
                houseNumberLabel: input.houseNumber,
                streetName: input.streetName,
                postalCode: input.postalCode,
                locality: input.locality,
                formatted: formatted,
                source: featureType == "manual_pin" ? "manual_pin" : "manual",
                featureType: featureType,
                parcelId: input.parcelId,
                campaignParcelId: input.campaignParcelId,
                hasBuildingLink: input.buildingId != nil,
                hasParcelLink: input.hasParcelLink,
                labelVisibilityMode: input.buildingId != nil || input.hasParcelLink == true ? "all_modes" : "address_mode_only",
                pinPlacement: input.hasParcelLink == true ? "building_parcel_centroid" : nil,
                labelAnchorLon: input.coordinate.longitude,
                labelAnchorLat: input.coordinate.latitude,
                labelPriority: 95
            )
        )

        try await dbQueue.write { db in
            let record = CachedAddressRecord(
                id: cacheScopedId(campaignId: campaignId, entityId: addressId.uuidString),
                campaignId: campaignId,
                buildingId: input.buildingId,
                address: formatted,
                unit: nil,
                city: input.locality,
                province: input.region,
                postalCode: input.postalCode,
                latitude: input.coordinate.latitude,
                longitude: input.coordinate.longitude,
                payloadJSON: OfflineJSONCodec.encodeMapCache(feature),
                updatedAt: updatedAt
            )
            try record.save(db)

            if let outboxEntry { try outboxEntry.insert(db) }

            guard let buildingId = input.buildingId?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !buildingId.isEmpty else {
                return
            }

            let linkRecord = CachedBuildingAddressLinkRecord(
                id: cacheScopedId(campaignId: campaignId, entityId: "\(buildingId.lowercased()):\(addressId.uuidString.lowercased())"),
                campaignId: campaignId,
                buildingId: buildingId,
                addressId: addressId.uuidString.lowercased(),
                confidence: 1,
                source: "manual",
                updatedAt: updatedAt
            )
            try linkRecord.save(db)
        }
    }

    /// Local/offline activity must protect a source address even before it has
    /// reached the server. Failures propagate rather than authorizing a hide.
    func addressesWithoutLocalActivity(campaignId: String, candidates: Set<UUID>) async throws -> Set<UUID> {
        try await dbQueue.read { db in
            let statuses = try CachedAddressStatusRecord.filter(Column("campaign_id") == campaignId).fetchAll(db)
            let contacts = try String.fetchAll(db, sql: "SELECT address_id FROM cached_contacts WHERE address_id IS NOT NULL")
            let pending = try String.fetchAll(db, sql: "SELECT payload_json FROM sync_outbox WHERE synced_at IS NULL")
            let protected = Set(statuses.compactMap { $0.addressId.flatMap(UUID.init(uuidString:)) } +
                                contacts.compactMap(UUID.init(uuidString:)))
            return candidates.subtracting(protected).filter { id in
                !pending.contains { $0.localizedCaseInsensitiveContains(id.uuidString) }
            }
        }
    }

    func updateManualAddressGeocodeLocally(
        campaignId: String,
        addressId: UUID,
        coordinate: CLLocationCoordinate2D?,
        formatted: String,
        houseNumber: String?,
        streetName: String?,
        locality: String?,
        region: String?,
        postalCode: String?
    ) async {
        let trimmedFormatted = formatted.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedFormatted.isEmpty else { return }

        let updatedAt = OfflineDateCodec.string(from: Date())
        let normalizedAddressId = addressId.uuidString.lowercased()

        try? await dbQueue.write { db in
            var records = try CachedAddressRecord
                .filter(Column("id") == cacheScopedId(campaignId: campaignId, entityId: addressId.uuidString))
                .fetchAll(db)

            if records.isEmpty {
                records = try CachedAddressRecord
                    .filter(Column("campaign_id") == campaignId)
                    .fetchAll(db)
                    .filter { Self.record($0, campaignId: campaignId, matchesAddressId: normalizedAddressId) }
            }

            for record in records {
                let feature = OfflineJSONCodec.decode(AddressFeature.self, from: record.payloadJSON)
                let updatedFeature: AddressFeature?
                if let feature {
                    let properties = feature.properties
                    let geometry = coordinate.flatMap(Self.pointGeometry(for:)) ?? feature.geometry
                    updatedFeature = AddressFeature(
                        type: feature.type,
                        id: feature.id,
                        geometry: geometry,
                        properties: AddressProperties(
                            id: properties.id,
                            gersId: properties.gersId,
                            buildingGersId: properties.buildingGersId,
                            linkedBuildingId: properties.linkedBuildingId,
                            houseNumber: houseNumber ?? properties.houseNumber,
                            houseNumberLabel: houseNumber ?? properties.houseNumberLabel,
                            streetName: streetName ?? properties.streetName,
                            postalCode: postalCode ?? properties.postalCode,
                            locality: locality ?? properties.locality,
                            formatted: trimmedFormatted,
                            source: properties.source,
                            featureType: properties.featureType,
                            parcelId: properties.parcelId,
                            campaignParcelId: properties.campaignParcelId,
                            hasBuildingLink: properties.hasBuildingLink,
                            hasParcelLink: properties.hasParcelLink,
                            labelVisibilityMode: properties.labelVisibilityMode,
                            pinPlacement: properties.pinPlacement,
                            labelAnchorLon: properties.labelAnchorLon ?? coordinate?.longitude,
                            labelAnchorLat: properties.labelAnchorLat ?? coordinate?.latitude,
                            labelGroupKey: properties.labelGroupKey,
                            labelGroupIndex: properties.labelGroupIndex,
                            labelGroupCount: properties.labelGroupCount,
                            labelPriority: properties.labelPriority
                        )
                    )
                } else {
                    updatedFeature = nil
                }

                let updated = CachedAddressRecord(
                    id: record.id,
                    campaignId: record.campaignId,
                    buildingId: record.buildingId,
                    address: trimmedFormatted,
                    unit: record.unit,
                    city: locality ?? record.city,
                    province: region ?? record.province,
                    postalCode: postalCode ?? record.postalCode,
                    latitude: coordinate?.latitude ?? record.latitude,
                    longitude: coordinate?.longitude ?? record.longitude,
                    payloadJSON: updatedFeature.flatMap { OfflineJSONCodec.encodeMapCache($0) } ?? record.payloadJSON,
                    updatedAt: updatedAt
                )
                try updated.save(db)
            }
        }
    }

    func upsertBuildingAddressLinks(campaignId: String, links: [BuildingAddressLink]) async {
        let updatedAt = OfflineDateCodec.string(from: Date())
        try? await dbQueue.write { db in
            let pendingIds = try Self.pendingAddressMutationIds(in: db, campaignId: campaignId)
            let protected = try CachedBuildingAddressLinkRecord
                .filter(Column("campaign_id") == campaignId)
                .fetchAll(db)
                .filter { ($0.source ?? "").lowercased().hasPrefix("manual") }
            try CachedBuildingAddressLinkRecord.filter(Column("campaign_id") == campaignId).deleteAll(db)
            for link in links {
                guard !pendingIds.contains(link.addressId.lowercased()) else { continue }
                let record = CachedBuildingAddressLinkRecord(
                    id: cacheScopedId(campaignId: campaignId, entityId: "\(link.buildingId.lowercased()):\(link.addressId.lowercased())"),
                    campaignId: campaignId,
                    buildingId: link.buildingId,
                    addressId: link.addressId,
                    confidence: link.confidence,
                    source: link.matchType,
                    updatedAt: updatedAt
                )
                try record.save(db)
            }
            for record in protected { try record.save(db) }
        }
    }

    func upsertClientGeneratedBuildingAddressLinks(
        campaignId: String,
        links: [ClientBuildingAddressLink],
        assetSignature: String,
        buildingCount: Int,
        addressCount: Int,
        parcelCount: Int
    ) async {
        let updatedAt = OfflineDateCodec.string(from: Date())
        try? await dbQueue.write { db in
            let existingLinks = try CachedBuildingAddressLinkRecord
                .filter(Column("campaign_id") == campaignId)
                .fetchAll(db)

            let protectedAddressIds = Set(
                existingLinks
                    .filter { ($0.source ?? "").lowercased().hasPrefix("manual") }
                    .map { $0.addressId.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
            )

            let generatedIdsToDelete = existingLinks
                .filter { ($0.source ?? "").caseInsensitiveCompare("client_auto") == .orderedSame }
                .map(\.id)
            if !generatedIdsToDelete.isEmpty {
                try CachedBuildingAddressLinkRecord
                    .filter(generatedIdsToDelete.contains(Column("id")))
                    .deleteAll(db)
            }

            var writableLinksByAddress: [String: ClientBuildingAddressLink] = [:]
            for link in links {
                let normalizedAddressId = link.addressId.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                guard !normalizedAddressId.isEmpty,
                      !protectedAddressIds.contains(normalizedAddressId) else {
                    continue
                }

                if let existing = writableLinksByAddress[normalizedAddressId],
                   existing.confidence >= link.confidence {
                    continue
                }
                writableLinksByAddress[normalizedAddressId] = link
            }
            let writableLinks = Array(writableLinksByAddress.values)

            let replacedAddressIds = Set(writableLinks.map {
                $0.addressId.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            })
            if !replacedAddressIds.isEmpty {
                let linkIdsToReplace = existingLinks
                    .filter {
                        replacedAddressIds.contains($0.addressId.trimmingCharacters(in: .whitespacesAndNewlines).lowercased())
                    }
                    .map(\.id)
                if !linkIdsToReplace.isEmpty {
                    try CachedBuildingAddressLinkRecord
                        .filter(linkIdsToReplace.contains(Column("id")))
                        .deleteAll(db)
                }
            }

            let batchRecord = CachedClientLinkBatchRecord(
                campaignId: campaignId,
                assetSignature: assetSignature,
                buildingCount: buildingCount,
                addressCount: addressCount,
                parcelCount: parcelCount,
                linkCount: writableLinks.count,
                updatedAt: updatedAt,
                publishedAt: nil
            )
            try batchRecord.save(db)

            for link in writableLinks {
                let normalizedAddressId = link.addressId.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                let normalizedBuildingId = link.buildingId.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !normalizedAddressId.isEmpty, !normalizedBuildingId.isEmpty else { continue }
                let record = CachedBuildingAddressLinkRecord(
                    id: cacheScopedId(campaignId: campaignId, entityId: "\(normalizedBuildingId.lowercased()):\(normalizedAddressId)"),
                    campaignId: campaignId,
                    buildingId: normalizedBuildingId,
                    addressId: normalizedAddressId,
                    confidence: link.confidence,
                    source: "client_auto",
                    updatedAt: updatedAt
                )
                try record.save(db)

                let addressRecords = try CachedAddressRecord
                    .filter(Column("campaign_id") == campaignId)
                    .fetchAll(db)
                    .filter { Self.record($0, campaignId: campaignId, matchesAddressId: normalizedAddressId) }

                for addressRecord in addressRecords {
                    let feature = OfflineJSONCodec.decode(AddressFeature.self, from: addressRecord.payloadJSON)
                    let updatedFeature: AddressFeature?
                    if let feature {
                        updatedFeature = AddressFeature(
                            type: feature.type,
                            id: feature.id,
                            geometry: feature.geometry,
                            properties: AddressProperties(
                                id: feature.properties.id,
                                gersId: feature.properties.gersId,
                                buildingGersId: normalizedBuildingId,
                                houseNumber: feature.properties.houseNumber,
                                streetName: feature.properties.streetName,
                                postalCode: feature.properties.postalCode,
                                locality: feature.properties.locality,
                                formatted: feature.properties.formatted,
                                source: feature.properties.source
                            )
                        )
                    } else {
                        updatedFeature = nil
                    }

                    let updated = CachedAddressRecord(
                        id: addressRecord.id,
                        campaignId: addressRecord.campaignId,
                        buildingId: normalizedBuildingId,
                        address: addressRecord.address,
                        unit: addressRecord.unit,
                        city: addressRecord.city,
                        province: addressRecord.province,
                        postalCode: addressRecord.postalCode,
                        latitude: addressRecord.latitude,
                        longitude: addressRecord.longitude,
                        payloadJSON: updatedFeature.flatMap { OfflineJSONCodec.encodeMapCache($0) } ?? addressRecord.payloadJSON,
                        updatedAt: updatedAt
                    )
                    try updated.save(db)
                }
            }
        }
    }

    func getClientGeneratedLinkBatch(
        campaignId: String,
        assetSignature: String
    ) async -> CachedClientLinkBatch? {
        try? await dbQueue.read { db in
            guard let batch = try CachedClientLinkBatchRecord
                .filter(Column("campaign_id") == campaignId)
                .filter(Column("asset_signature") == assetSignature)
                .fetchOne(db) else {
                return nil
            }

            let records = try CachedBuildingAddressLinkRecord
                .filter(Column("campaign_id") == campaignId)
                .filter(Column("source") == "client_auto")
                .fetchAll(db)

            let links = records.map { record in
                ClientBuildingAddressLink(
                    id: record.id,
                    buildingId: record.buildingId,
                    addressId: record.addressId,
                    matchType: record.source ?? "client_auto",
                    confidence: record.confidence ?? 0.5,
                    distanceMeters: 0
                )
            }
            let progress = ClientLinkingProgress(
                processed: batch.addressCount,
                total: batch.addressCount,
                linked: links.count
            )
            return CachedClientLinkBatch(
                summary: ClientLinkingSummary(links: links, progress: progress),
                assetSignature: batch.assetSignature
            )
        }
    }

    func getBuildingAddressLinks(campaignId: String) async -> [BuildingAddressLink] {
        (try? await dbQueue.read { db in
            let records = try CachedBuildingAddressLinkRecord
                .filter(Column("campaign_id") == campaignId)
                .fetchAll(db)

            return records.map { record in
                BuildingAddressLink(
                    id: record.id,
                    buildingId: record.buildingId,
                    addressId: record.addressId,
                    matchType: record.source ?? "cached",
                    confidence: record.confidence ?? 1,
                    isMultiUnit: false,
                    unitCount: 1
                )
            }
        }) ?? []
    }

    func upsertAddressOrphans(campaignId: String, orphans: [CampaignAddressOrphanSnapshot]) async {
        let updatedAt = OfflineDateCodec.string(from: Date())
        try? await dbQueue.write { db in
            try CachedAddressOrphanRecord.filter(Column("campaign_id") == campaignId).deleteAll(db)
            for orphan in orphans {
                let addressId = orphan.addressId.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !addressId.isEmpty else { continue }
                let nearestBuildingId = orphan.nearestBuildingId?.trimmingCharacters(in: .whitespacesAndNewlines)
                let record = CachedAddressOrphanRecord(
                    id: cacheScopedId(campaignId: campaignId, entityId: "\(nearestBuildingId ?? "none"):\(addressId)"),
                    campaignId: campaignId,
                    addressId: addressId.lowercased(),
                    nearestBuildingId: nearestBuildingId?.isEmpty == false ? nearestBuildingId : nil,
                    nearestDistance: orphan.nearestDistance,
                    status: orphan.status,
                    suggestedStreet: orphan.suggestedStreet,
                    addressStreet: orphan.addressStreet,
                    coordinateJSON: orphan.coordinateJSON,
                    updatedAt: updatedAt
                )
                try record.save(db)
            }
        }
    }

    func getAddressOrphans(campaignId: String) async -> [CampaignAddressOrphanSnapshot] {
        (try? await dbQueue.read { db in
            let records = try CachedAddressOrphanRecord
                .filter(Column("campaign_id") == campaignId)
                .fetchAll(db)

            return records.map { record in
                CampaignAddressOrphanSnapshot(
                    addressId: record.addressId,
                    nearestBuildingId: record.nearestBuildingId,
                    nearestDistance: record.nearestDistance,
                    status: record.status,
                    suggestedStreet: record.suggestedStreet,
                    addressStreet: record.addressStreet,
                    coordinateJSON: record.coordinateJSON
                )
            }
        }) ?? []
    }

    func upsertBuildingAddressLinkLocally(
        campaignId: String,
        buildingId: String,
        addressId: String,
        coordinate: CLLocationCoordinate2D? = nil,
        confidence: Double = 1,
        source: String = "manual"
    ) async {
        let normalizedAddressId = addressId.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let normalizedBuildingId = buildingId.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalizedAddressId.isEmpty, !normalizedBuildingId.isEmpty else { return }

        let updatedAt = OfflineDateCodec.string(from: Date())
        try? await dbQueue.write { db in
            let previousLinks = try CachedBuildingAddressLinkRecord
                .filter(Column("campaign_id") == campaignId)
                .filter(Column("address_id") == normalizedAddressId)
                .fetchAll(db)
            if !previousLinks.isEmpty {
                try CachedBuildingAddressLinkRecord
                    .filter(previousLinks.map(\.id).contains(Column("id")))
                    .deleteAll(db)
            }

            let linkRecord = CachedBuildingAddressLinkRecord(
                id: cacheScopedId(campaignId: campaignId, entityId: "\(normalizedBuildingId.lowercased()):\(normalizedAddressId)"),
                campaignId: campaignId,
                buildingId: normalizedBuildingId,
                addressId: normalizedAddressId,
                confidence: confidence,
                source: source,
                updatedAt: updatedAt
            )
            try linkRecord.save(db)

            var records = try CachedAddressRecord
                .filter(Column("id") == cacheScopedId(campaignId: campaignId, entityId: normalizedAddressId))
                .fetchAll(db)

            if records.isEmpty {
                records = try CachedAddressRecord
                    .filter(Column("campaign_id") == campaignId)
                    .fetchAll(db)
                    .filter { Self.record($0, campaignId: campaignId, matchesAddressId: normalizedAddressId) }
            }

            for record in records {
                let feature = OfflineJSONCodec.decode(AddressFeature.self, from: record.payloadJSON)
                let updatedFeature: AddressFeature?
                if let feature {
                    let updatedProperties = feature.properties.linkingBuilding(normalizedBuildingId)
                    let geometry = coordinate.flatMap(Self.pointGeometry(for:)) ?? feature.geometry
                    updatedFeature = AddressFeature(
                        type: feature.type,
                        id: feature.id,
                        geometry: geometry,
                        properties: updatedProperties
                    )
                } else {
                    updatedFeature = nil
                }

                let updated = CachedAddressRecord(
                    id: record.id,
                    campaignId: record.campaignId,
                    buildingId: normalizedBuildingId,
                    address: record.address,
                    unit: record.unit,
                    city: record.city,
                    province: record.province,
                    postalCode: record.postalCode,
                    latitude: coordinate?.latitude ?? record.latitude,
                    longitude: coordinate?.longitude ?? record.longitude,
                    payloadJSON: updatedFeature.flatMap { OfflineJSONCodec.encodeMapCache($0) } ?? record.payloadJSON,
                    updatedAt: updatedAt
                )
                try updated.save(db)
            }
        }
    }

    func fallbackBuildingId(addressId: UUID) -> String {
        Self.fallbackBuildingId(addressId: addressId)
    }

    func hasLocalFallbackBuilding(campaignId: String, addressId: UUID) async -> Bool {
        let normalizedAddressId = addressId.uuidString.lowercased()
        return (try? await dbQueue.read { db in
            try LocalFallbackBuildingRecord
                .filter(Column("campaign_id") == campaignId)
                .filter(Column("address_id") == normalizedAddressId)
                .fetchCount(db) > 0
        }) ?? false
    }

    func upsertFallbackBuildingLocally(
        campaignId: String,
        addressId: UUID
    ) async -> BuildingFeature? {
        let normalizedAddressId = addressId.uuidString.lowercased()
        let fallbackId = Self.fallbackBuildingId(addressId: addressId)
        let now = OfflineDateCodec.string(from: Date())

        return try? await dbQueue.write { db in
            if let existing = try LocalFallbackBuildingRecord
                .filter(Column("campaign_id") == campaignId)
                .filter(Column("address_id") == normalizedAddressId)
                .fetchOne(db),
               let feature = Self.decodeLocalFallbackBuildingFeature(from: existing) {
                return feature
            }

            let addressRecords = try CachedAddressRecord
                .filter(Column("campaign_id") == campaignId)
                .fetchAll(db)
            guard let addressRecord = addressRecords.first(where: {
                Self.record($0, campaignId: campaignId, matchesAddressId: normalizedAddressId)
            }) else {
                return nil
            }

            let addressFeature = OfflineJSONCodec.decode(AddressFeature.self, from: addressRecord.payloadJSON)
            let coordinate = addressFeature
                .flatMap { CampaignTargetResolver.coordinate(for: $0.geometry) }
                ?? addressRecord.latitude.flatMap { latitude in
                    addressRecord.longitude.map { longitude in
                        CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
                    }
                }
            guard let coordinate, CLLocationCoordinate2DIsValid(coordinate),
                  let geometry = Self.fallbackRectangleGeometry(center: coordinate) else {
                return nil
            }

            let displayAddress = addressFeature?.properties.formatted
                ?? addressRecord.address
                ?? [addressFeature?.properties.houseNumber, addressFeature?.properties.streetName]
                    .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
                    .filter { !$0.isEmpty }
                    .joined(separator: " ")
            let trimmedDisplayAddress = displayAddress.trimmingCharacters(in: .whitespacesAndNewlines)

            let properties = BuildingProperties(
                id: fallbackId,
                buildingId: fallbackId,
                addressId: addressId.uuidString,
                gersId: fallbackId,
                height: 8,
                heightM: 8,
                minHeight: 0,
                isTownhome: false,
                unitsCount: 1,
                addressText: trimmedDisplayAddress.isEmpty ? nil : trimmedDisplayAddress,
                matchMethod: "manual_fallback",
                featureStatus: "matched",
                featureType: "manual_fallback",
                status: "not_visited",
                scansToday: 0,
                scansTotal: 0,
                lastScanSecondsAgo: nil,
                houseNumber: addressFeature?.properties.houseNumber,
                streetName: addressFeature?.properties.streetName,
                confidence: 1,
                source: "manual_fallback",
                addressCount: 1,
                areaSqm: 80,
                buildingType: "residential",
                qrScanned: false,
                isLinked: true
            )
            let feature = BuildingFeature(
                type: "Feature",
                id: fallbackId,
                geometry: geometry,
                properties: properties
            )
            let record = LocalFallbackBuildingRecord(
                localGeometryId: fallbackId,
                campaignId: campaignId,
                addressId: normalizedAddressId,
                geometryGeoJSON: OfflineJSONCodec.encodeMapCache(geometry) ?? "{}",
                geometrySource: "manual_fallback",
                payloadJSON: OfflineJSONCodec.encodeMapCache(feature),
                createdAt: now,
                updatedAt: now,
                syncStatus: "pending"
            )
            try record.save(db)

            let previousLinks = try CachedBuildingAddressLinkRecord
                .filter(Column("campaign_id") == campaignId)
                .filter(Column("address_id") == normalizedAddressId)
                .fetchAll(db)
            if !previousLinks.isEmpty {
                try CachedBuildingAddressLinkRecord
                    .filter(previousLinks.map(\.id).contains(Column("id")))
                    .deleteAll(db)
            }

            let linkRecord = CachedBuildingAddressLinkRecord(
                id: cacheScopedId(campaignId: campaignId, entityId: "\(fallbackId.lowercased()):\(normalizedAddressId)"),
                campaignId: campaignId,
                buildingId: fallbackId,
                addressId: normalizedAddressId,
                confidence: 1,
                source: "manual_fallback",
                updatedAt: now
            )
            try linkRecord.save(db)

            let updatedFeature: AddressFeature?
            if let addressFeature {
                updatedFeature = AddressFeature(
                    type: addressFeature.type,
                    id: addressFeature.id,
                    geometry: addressFeature.geometry,
                    properties: AddressProperties(
                        id: addressFeature.properties.id,
                        gersId: addressFeature.properties.gersId,
                        buildingGersId: fallbackId,
                        houseNumber: addressFeature.properties.houseNumber,
                        houseNumberLabel: addressFeature.properties.houseNumberLabel,
                        streetName: addressFeature.properties.streetName,
                        postalCode: addressFeature.properties.postalCode,
                        locality: addressFeature.properties.locality,
                        formatted: addressFeature.properties.formatted,
                        source: addressFeature.properties.source,
                        parcelId: addressFeature.properties.parcelId,
                        campaignParcelId: addressFeature.properties.campaignParcelId,
                        hasBuildingLink: true,
                        hasParcelLink: addressFeature.properties.hasParcelLink,
                        labelVisibilityMode: "all_modes",
                        pinPlacement: addressFeature.properties.pinPlacement,
                        labelAnchorLon: addressFeature.properties.labelAnchorLon,
                        labelAnchorLat: addressFeature.properties.labelAnchorLat,
                        labelGroupKey: addressFeature.properties.labelGroupKey,
                        labelGroupIndex: addressFeature.properties.labelGroupIndex,
                        labelGroupCount: addressFeature.properties.labelGroupCount,
                        labelPriority: addressFeature.properties.labelPriority
                    )
                )
            } else {
                updatedFeature = nil
            }

            let updatedAddressRecord = CachedAddressRecord(
                id: addressRecord.id,
                campaignId: addressRecord.campaignId,
                buildingId: fallbackId,
                address: addressRecord.address,
                unit: addressRecord.unit,
                city: addressRecord.city,
                province: addressRecord.province,
                postalCode: addressRecord.postalCode,
                latitude: addressRecord.latitude,
                longitude: addressRecord.longitude,
                payloadJSON: updatedFeature.flatMap { OfflineJSONCodec.encodeMapCache($0) } ?? addressRecord.payloadJSON,
                updatedAt: now
            )
            try updatedAddressRecord.save(db)

            return feature
        }
    }

    func markFallbackBuildingSynced(campaignId: String, addressId: UUID) async {
        await updateFallbackBuildingSyncStatus(campaignId: campaignId, addressId: addressId, status: "synced")
    }

    func markFallbackBuildingFailed(campaignId: String, addressId: UUID) async {
        await updateFallbackBuildingSyncStatus(campaignId: campaignId, addressId: addressId, status: "failed")
    }

    private func updateFallbackBuildingSyncStatus(campaignId: String, addressId: UUID, status: String) async {
        let updatedAt = OfflineDateCodec.string(from: Date())
        try? await dbQueue.write { db in
            try db.execute(
                sql: """
                UPDATE local_fallback_buildings
                SET sync_status = ?,
                    updated_at = ?
                WHERE campaign_id = ?
                  AND address_id = ?
                """,
                arguments: [status, updatedAt, campaignId, addressId.uuidString.lowercased()]
            )
        }
    }

    func mergeLocalFallbackBuildings(
        campaignId: String,
        into collection: BuildingFeatureCollection
    ) async -> BuildingFeatureCollection {
        let fallbackFeatures = await getLocalFallbackBuildingFeatures(campaignId: campaignId)
        guard !fallbackFeatures.isEmpty else { return collection }

        var seen = Set(collection.features.compactMap { ($0.id ?? $0.properties.canonicalBuildingIdentifier)?.lowercased() })
        var merged = collection.features
        for feature in fallbackFeatures {
            let identifier = (feature.id ?? feature.properties.canonicalBuildingIdentifier ?? feature.properties.id).lowercased()
            guard seen.insert(identifier).inserted else { continue }
            merged.append(feature)
        }
        return BuildingFeatureCollection(type: collection.type, features: merged)
    }

    func getLocalFallbackBuildingFeatures(campaignId: String) async -> [BuildingFeature] {
        (try? await dbQueue.read { db in
            let records = try LocalFallbackBuildingRecord
                .filter(Column("campaign_id") == campaignId)
                .fetchAll(db)
            return records.compactMap(Self.decodeLocalFallbackBuildingFeature(from:))
        }) ?? []
    }

    func unlinkAddressFromBuildingLocally(
        campaignId: String,
        buildingId: String,
        addressId: String,
        deleteManualAddress: Bool
    ) async -> [UUID] {
        let normalizedAddressId = addressId.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let normalizedBuildingId = buildingId.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !normalizedAddressId.isEmpty, !normalizedBuildingId.isEmpty else { return [] }

        let updatedAt = OfflineDateCodec.string(from: Date())
        return (try? await dbQueue.write { db in
            let buildingRecords = try CachedBuildingRecord
                .filter(Column("campaign_id") == campaignId)
                .fetchAll(db)

            var buildingIdentifiers = Set([normalizedBuildingId])
            for record in buildingRecords {
                let feature = OfflineJSONCodec.decode(BuildingFeature.self, from: record.payloadJSON)
                let recordIdentifiers = Set(
                    ([record.sourceId, record.externalId, feature?.id, feature?.properties.gersId, feature?.properties.buildingId, feature?.properties.id]
                        .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
                        + (feature?.properties.buildingIdentifierCandidates.map { $0.lowercased() } ?? []))
                )
                if recordIdentifiers.contains(normalizedBuildingId) {
                    buildingIdentifiers.formUnion(recordIdentifiers)
                }
            }

            let linkRecords = try CachedBuildingAddressLinkRecord
                .filter(Column("campaign_id") == campaignId)
                .fetchAll(db)

            let linkIdsToDelete = linkRecords.compactMap { record -> String? in
                let linkAddressId = record.addressId.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                let linkBuildingId = record.buildingId.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                return linkAddressId == normalizedAddressId && buildingIdentifiers.contains(linkBuildingId)
                    ? record.id
                    : nil
            }
            if !linkIdsToDelete.isEmpty {
                try CachedBuildingAddressLinkRecord
                    .filter(linkIdsToDelete.contains(Column("id")))
                    .deleteAll(db)
            }

            if deleteManualAddress {
                try Self.deleteAddressRows(
                    db,
                    campaignId: campaignId,
                    normalizedAddressId: normalizedAddressId
                )
            } else {
                let addressRecords = try CachedAddressRecord
                    .filter(Column("campaign_id") == campaignId)
                    .fetchAll(db)

                for record in addressRecords where Self.record(record, campaignId: campaignId, matchesAddressId: normalizedAddressId) {
                    let feature = OfflineJSONCodec.decode(AddressFeature.self, from: record.payloadJSON)
                    let updatedFeature: AddressFeature?
                    if let feature {
                        let updatedProperties = AddressProperties(
                            id: feature.properties.id,
                            gersId: feature.properties.gersId,
                            buildingGersId: nil,
                            houseNumber: feature.properties.houseNumber,
                            streetName: feature.properties.streetName,
                            postalCode: feature.properties.postalCode,
                            locality: feature.properties.locality,
                            formatted: feature.properties.formatted,
                            source: feature.properties.source
                        )
                        updatedFeature = AddressFeature(
                            type: feature.type,
                            id: feature.id,
                            geometry: feature.geometry,
                            properties: updatedProperties
                        )
                    } else {
                        updatedFeature = nil
                    }

                    let updated = CachedAddressRecord(
                        id: record.id,
                        campaignId: record.campaignId,
                        buildingId: nil,
                        address: record.address,
                        unit: record.unit,
                        city: record.city,
                        province: record.province,
                        postalCode: record.postalCode,
                        latitude: record.latitude,
                        longitude: record.longitude,
                        payloadJSON: updatedFeature.flatMap { OfflineJSONCodec.encodeMapCache($0) } ?? record.payloadJSON,
                        updatedAt: updatedAt
                    )
                    try updated.save(db)
                }
            }

            let remainingLinks = try CachedBuildingAddressLinkRecord
                .filter(Column("campaign_id") == campaignId)
                .fetchAll(db)

            return remainingLinks.compactMap { record -> UUID? in
                let linkBuildingId = record.buildingId.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                guard buildingIdentifiers.contains(linkBuildingId) else { return nil }
                return UUID(uuidString: record.addressId)
            }
        }) ?? []
    }

    func deleteAddressAndEnqueue(campaignId: String, addressId: UUID, entry: OutboxEntry) async throws {
        let normalizedAddressId = addressId.uuidString.lowercased()
        try await dbQueue.write { db in
            try entry.insert(db)
            try Self.deleteAddressRows(db, campaignId: campaignId, normalizedAddressId: normalizedAddressId)
        }
    }

    func moveAddressLocally(
        campaignId: String,
        addressId: String,
        coordinate: CLLocationCoordinate2D
    ) async {
        let normalizedAddressId = addressId.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !normalizedAddressId.isEmpty,
              CLLocationCoordinate2DIsValid(coordinate) else {
            return
        }

        let updatedAt = OfflineDateCodec.string(from: Date())
        try? await dbQueue.write { db in
            let records = try CachedAddressRecord
                .filter(Column("campaign_id") == campaignId)
                .fetchAll(db)

            for record in records {
                let feature = OfflineJSONCodec.decode(AddressFeature.self, from: record.payloadJSON)
                let featureIds = [
                    feature?.properties.id,
                    feature?.id,
                    record.id.replacingOccurrences(of: "\(campaignId.lowercased()):", with: "")
                ]
                .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }

                guard featureIds.contains(normalizedAddressId) else { continue }

                let movedFeature: AddressFeature?
                if let feature,
                   let geometry = Self.pointGeometry(for: coordinate) {
                    movedFeature = AddressFeature(
                        type: feature.type,
                        id: feature.id,
                        geometry: geometry,
                        properties: feature.properties
                    )
                } else {
                    movedFeature = nil
                }

                let updated = CachedAddressRecord(
                    id: record.id,
                    campaignId: record.campaignId,
                    buildingId: record.buildingId,
                    address: record.address,
                    unit: record.unit,
                    city: record.city,
                    province: record.province,
                    postalCode: record.postalCode,
                    latitude: coordinate.latitude,
                    longitude: coordinate.longitude,
                    payloadJSON: movedFeature.flatMap { OfflineJSONCodec.encodeMapCache($0) } ?? record.payloadJSON,
                    updatedAt: updatedAt
                )
                try updated.save(db)
            }
        }
    }

    func moveBuildingLocally(
        campaignId: String,
        buildingId: String,
        geometry: MapFeatureGeoJSONGeometry
    ) async {
        let normalizedBuildingId = buildingId.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !normalizedBuildingId.isEmpty else { return }

        let updatedAt = OfflineDateCodec.string(from: Date())
        try? await dbQueue.write { db in
            let records = try CachedBuildingRecord
                .filter(Column("campaign_id") == campaignId)
                .fetchAll(db)

            for record in records {
                let feature = OfflineJSONCodec.decode(BuildingFeature.self, from: record.payloadJSON)
                let featureIds = Set(
                    ([record.sourceId, record.externalId, feature?.id, feature?.properties.gersId, feature?.properties.buildingId, feature?.properties.id]
                        .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() })
                )

                guard featureIds.contains(normalizedBuildingId) else { continue }

                let movedFeature: BuildingFeature?
                if let feature {
                    movedFeature = BuildingFeature(
                        type: feature.type,
                        id: feature.id,
                        geometry: geometry,
                        properties: feature.properties
                    )
                } else {
                    movedFeature = nil
                }

                let updated = CachedBuildingRecord(
                    id: record.id,
                    campaignId: record.campaignId,
                    sourceId: record.sourceId,
                    externalId: record.externalId,
                    geometryGeoJSON: OfflineJSONCodec.encodeMapCache(geometry) ?? record.geometryGeoJSON,
                    propertiesJSON: record.propertiesJSON,
                    payloadJSON: movedFeature.flatMap { OfflineJSONCodec.encodeMapCache($0) } ?? record.payloadJSON,
                    updatedAt: updatedAt
                )
                try updated.save(db)
            }
        }
    }

    @discardableResult
    func upsertStatuses(rows: [AddressStatusRow], preserveDirty: Bool = true, acknowledgingThrough: Date? = nil) async -> Bool {
        let now = Date()
        do {
            try await dbQueue.write { db in
                for row in rows {
                    let recordId = cacheScopedId(campaignId: row.campaignId.uuidString, entityId: row.addressId.uuidString)
                    if let existing = try CachedAddressStatusRecord.fetchOne(db, key: recordId) {
                        let current = OfflineJSONCodec.decode(AddressStatusRow.self, from: existing.payloadJSON)
                        if preserveDirty && existing.dirty != 0 { continue }
                        // A response acknowledges only the queued edit that produced it.
                        // A newer local edit must remain dirty and keep its own revision.
                        if let acknowledgingThrough, existing.dirty != 0,
                           let currentDate = OfflineDateCodec.date(from: existing.updatedAt),
                           currentDate > acknowledgingThrough { continue }
                        if (preserveDirty || acknowledgingThrough != nil), let current,
                           current.revision > row.revision { continue }
                    }

                    let record = CachedAddressStatusRecord(
                        id: recordId,
                        campaignId: row.campaignId.uuidString,
                        addressId: row.addressId.uuidString,
                        buildingId: nil,
                        status: row.status.rawValue,
                        outcome: row.status.persistedRPCValue,
                        notes: row.notes,
                        payloadJSON: OfflineJSONCodec.encode(row),
                        updatedAt: OfflineDateCodec.string(from: row.updatedAt),
                        dirty: 0
                    )
                    try record.save(db)
                }

                let affectedCampaignIds = Set(rows.map(\.campaignId.uuidString))
                for campaignId in affectedCampaignIds {
                    try db.execute(
                        sql: """
                        UPDATE campaign_downloads
                        SET last_synced_at = ?
                        WHERE campaign_id = ?
                        """,
                        arguments: [OfflineDateCodec.string(from: now), campaignId]
                    )
                }
            }
            return true
        } catch {
            return false
        }
    }

    func upsertAddressCaptureMetadata(
        campaignId: UUID,
        addressId: UUID,
        contactName: String? = nil,
        leadStatus: String? = nil,
        productInterest: String? = nil,
        followUpDate: Date? = nil,
        rawTranscript: String? = nil,
        aiSummary: String? = nil,
        dirty: Bool,
        replaceAll: Bool = false
    ) async {
        let campaignIdString = campaignId.uuidString
        let addressIdString = addressId.uuidString
        let cacheId = cacheScopedId(campaignId: campaignIdString, entityId: addressIdString)
        let updatedAt = OfflineDateCodec.string(from: Date())

        try? await dbQueue.write { db in
            let existing = try CachedAddressCaptureMetadataRecord.fetchOne(db, key: cacheId)
            let record = CachedAddressCaptureMetadataRecord(
                id: cacheId,
                campaignId: campaignIdString,
                addressId: addressIdString,
                contactName: replaceAll ? contactName : (contactName ?? existing?.contactName),
                leadStatus: replaceAll ? leadStatus : (leadStatus ?? existing?.leadStatus),
                productInterest: replaceAll ? productInterest : (productInterest ?? existing?.productInterest),
                followUpDate: replaceAll
                    ? followUpDate.map(OfflineDateCodec.string(from:))
                    : (followUpDate.map(OfflineDateCodec.string(from:)) ?? existing?.followUpDate),
                rawTranscript: replaceAll ? rawTranscript : (rawTranscript ?? existing?.rawTranscript),
                aiSummary: replaceAll ? aiSummary : (aiSummary ?? existing?.aiSummary),
                updatedAt: updatedAt,
                dirty: dirty ? 1 : 0
            )
            try record.save(db)
        }
    }

    func upsertAddressCaptureMetadata(
        campaignId: UUID,
        responses: [CampaignAddressResponse],
        dirty: Bool = false
    ) async {
        guard !responses.isEmpty else { return }
        try? await dbQueue.write { db in
            for response in responses {
                let record = CachedAddressCaptureMetadataRecord(
                    id: cacheScopedId(campaignId: campaignId.uuidString, entityId: response.id.uuidString),
                    campaignId: campaignId.uuidString,
                    addressId: response.id.uuidString,
                    contactName: response.contactName,
                    leadStatus: response.leadStatus,
                    productInterest: response.productInterest,
                    followUpDate: response.followUpDate.map(OfflineDateCodec.string(from:)),
                    rawTranscript: response.rawTranscript,
                    aiSummary: response.aiSummary,
                    updatedAt: OfflineDateCodec.string(from: Date()),
                    dirty: dirty ? 1 : 0
                )
                try record.save(db)
            }
        }
    }

    func clearAddressCaptureMetadata(
        campaignId: UUID,
        addressId: UUID,
        dirty: Bool
    ) async {
        await upsertAddressCaptureMetadata(
            campaignId: campaignId,
            addressId: addressId,
            contactName: nil,
            leadStatus: nil,
            productInterest: nil,
            followUpDate: nil,
            rawTranscript: nil,
            aiSummary: nil,
            dirty: dirty,
            replaceAll: true
        )
    }

    func getAddressCaptureMetadata(
        campaignId: UUID,
        addressId: UUID
    ) async -> AddressCaptureMetadata? {
        try? await dbQueue.read { db in
            let cacheId = cacheScopedId(campaignId: campaignId.uuidString, entityId: addressId.uuidString)
            guard let record = try CachedAddressCaptureMetadataRecord.fetchOne(db, key: cacheId) else {
                return nil
            }
            return AddressCaptureMetadata(
                campaignId: campaignId,
                addressId: addressId,
                contactName: record.contactName,
                leadStatus: record.leadStatus,
                productInterest: record.productInterest,
                followUpDate: OfflineDateCodec.date(from: record.followUpDate),
                rawTranscript: record.rawTranscript,
                aiSummary: record.aiSummary,
                updatedAt: OfflineDateCodec.date(from: record.updatedAt),
                dirty: record.dirty != 0
            )
        }
    }

    func markAddressCaptureMetadataSynced(
        campaignId: UUID,
        addressId: UUID,
        at date: Date = Date()
    ) async {
        let cacheId = cacheScopedId(campaignId: campaignId.uuidString, entityId: addressId.uuidString)
        try? await dbQueue.write { db in
            try db.execute(
                sql: """
                UPDATE cached_address_capture_metadata
                SET dirty = 0, updated_at = ?
                WHERE id = ?
                """,
                arguments: [OfflineDateCodec.string(from: date), cacheId]
            )
        }
    }

    func markStatusRowsSynced(campaignId: UUID, addressIds: [UUID], at date: Date = Date(), acknowledgingThrough: Date) async throws {
        let updatedAt = OfflineDateCodec.string(from: date)
        let ids = addressIds.map(\.uuidString)
        guard !ids.isEmpty else { return }

        try await dbQueue.write { db in
            try db.execute(
                sql: """
                UPDATE cached_address_statuses
                SET dirty = 0, updated_at = ?
                WHERE campaign_id = ? AND address_id IN (\(ids.map { _ in "?" }.joined(separator: ","))) AND updated_at <= ?
                """,
                arguments: StatementArguments([updatedAt, campaignId.uuidString] + ids + [OfflineDateCodec.string(from: acknowledgingThrough)])
            )
        }
    }

    func updateStatusLocally(
        addressIds: [UUID],
        campaignId: UUID,
        buildingId: String?,
        status: AddressStatus,
        notes: String?,
        occurredAt: Date,
        sessionId: UUID?,
        farmExecutionContext: FarmExecutionContext?,
        undoingMutationId: String? = nil,
        makePayload: @escaping ([String: Int]) -> AddressStatusOutboxPayload
    ) async throws -> [AddressStatusRow] {
        let timestamp = OfflineDateCodec.string(from: occurredAt)
        let campaignIdString = campaignId.uuidString

        let queuedAt = Date()
        let mutationId = UUID().uuidString
        return try await dbQueue.write { db in
            var rows: [AddressStatusRow] = []
            var baseRevisions: [String: Int] = [:]
            let transactionTrace = PerfTrace.begin("home_status", "status_transaction_commit")
            db.afterNextTransaction(onCommit: { _ in transactionTrace.end(status: "committed") },
                onRollback: { _ in transactionTrace.end(status: "rolled_back") })
            PerfTrace.event("home_status", "database_queue_wait", fields: ["durationMs": Int(Date().timeIntervalSince(queuedAt) * 1000)])
            let execution = PerfTrace.begin("home_status", "database_execution")
            defer { execution.end(status: "finished") }
            for addressId in addressIds {
                let existing = try CachedAddressStatusRecord
                    .filter(Column("campaign_id") == campaignIdString && Column("address_id") == addressId.uuidString)
                    .fetchOne(db)
                let createdAt = OfflineDateCodec.date(from: existing?.updatedAt) ?? occurredAt
                let existingRow = OfflineJSONCodec.decode(AddressStatusRow.self, from: existing?.payloadJSON)
                if let undoingMutationId, existingRow?.lastClientMutationId != undoingMutationId {
                    throw NSError(domain: "OfflineStatus", code: 3, userInfo: [
                        NSLocalizedDescriptionKey: "This home has a newer outcome. Undo is no longer available."
                    ])
                }
                // Match the outcome RPC: blank notes on an ordinary status change
                // mean "keep the note". Resetting to none/untouched clears it.
                // Preserve each home's own note for bulk status-only edits.
                let trimmedNotes = notes?.trimmingCharacters(in: CharacterSet(charactersIn: " "))
                let incomingNotes = trimmedNotes.flatMap { $0.isEmpty ? nil : $0 }
                let resetsStatus = status == .none || status == .untouched
                let savedNotes = resetsStatus ? incomingNotes : (incomingNotes ?? existingRow?.notes ?? existing?.notes)
                baseRevisions[addressId.uuidString.lowercased()] = CampaignStatusRevisionChain.baseRevision(from: existingRow?.revision)
                let existingVisitCount = existingRow?.visitCount ?? 0
                let visitCount: Int
                switch status {
                case .none, .untouched, .doNotKnock:
                    visitCount = existingVisitCount
                default:
                    visitCount = max(existingVisitCount, 0) + 1
                }
                let localRow = AddressStatusRow(
                    id: addressId,
                    addressId: addressId,
                    campaignId: campaignId,
                    status: status == .untouched ? .none : status,
                    lastVisitedAt: !status.countsAsSessionDoor ? existing.flatMap { OfflineJSONCodec.decode(AddressStatusRow.self, from: $0.payloadJSON)?.lastVisitedAt } : occurredAt,
                    notes: savedNotes,
                    visitCount: visitCount,
                    lastActionBy: nil,
                    lastSessionId: sessionId,
                    lastHomeEventId: nil,
                    revision: CampaignStatusRevisionChain.optimisticRevision(
                        after: existingRow?.revision
                    ),
                    sourceOccurredAt: occurredAt,
                    lastClientMutationId: mutationId,
                    createdAt: createdAt,
                    updatedAt: occurredAt
                )
                let record = CachedAddressStatusRecord(
                    id: cacheScopedId(campaignId: campaignIdString, entityId: addressId.uuidString),
                    campaignId: campaignIdString,
                    addressId: addressId.uuidString,
                    buildingId: buildingId,
                    status: localRow.status.rawValue,
                    outcome: status.persistedRPCValue,
                    notes: savedNotes,
                    payloadJSON: OfflineJSONCodec.encode(localRow),
                    updatedAt: timestamp,
                    dirty: 1
                )
                try record.save(db)
                if let cycle = farmExecutionContext?.cycleNumber {
                    try Self.saveRoundStatus(localRow, cycle: cycle, in: db)
                }
                rows.append(localRow)
            }
            let payload = makePayload(baseRevisions)
            guard let entry = OutboxRepository.makeEntry(
                entityType: "address_status", entityId: addressIds.map(\.uuidString).joined(separator: ","),
                operation: .upsertAddressStatus, payload: payload, clientMutationId: mutationId,
                dependencyKey: farmExecutionContext.map { "farm_touch:" + $0.touchId.uuidString.lowercased() }
                    ?? "address_status:" + campaignId.uuidString.lowercased() + ":" + addressIds.map { $0.uuidString.lowercased() }.joined(separator: ",")
            ) else { throw NSError(domain: "OfflineStatus", code: 1, userInfo: [NSLocalizedDescriptionKey: "Could not encode the status sync operation."]) }
            try entry.insert(db)
            if let farmExecutionContext {
                for addressId in addressIds {
                    try FarmOfflineRepository.persistAddressOutcome(in: db, context: farmExecutionContext,
                        addressId: addressId, status: status, notes: notes, occurredAt: occurredAt, dirty: true)
                }
            }
            return rows
        }
    }

    func upsertRoads(campaignId: String, corridors: [StreetCorridor]) async {
        let updatedAt = OfflineDateCodec.string(from: Date())
        try? await dbQueue.write { db in
            try CachedRoadRecord.filter(Column("campaign_id") == campaignId).deleteAll(db)
            for (index, corridor) in corridors.enumerated() {
                let geometry = RoadGeometry(type: "LineString", coordinates: corridor.polyline.map { [$0.longitude, $0.latitude] })
                let properties = RoadProperties(
                    id: corridor.id ?? "road-\(index)",
                    gersId: corridor.id,
                    roadClass: corridor.roadClass,
                    name: corridor.roadName
                )
                let record = CachedRoadRecord(
                    id: cacheScopedId(campaignId: campaignId, entityId: corridor.id ?? "road-\(index)"),
                    campaignId: campaignId,
                    geometryGeoJSON: OfflineJSONCodec.encodeMapCache(geometry) ?? "{}",
                    propertiesJSON: OfflineJSONCodec.encode(properties),
                    updatedAt: updatedAt
                )
                try record.save(db)
            }
        }
    }

    @discardableResult
    func replaceCampaignMapBundle(campaignId: String, bundle: CanonicalCampaignMapBundle) async -> Bool {
        let updatedAt = bundle.updatedAt ?? OfflineDateCodec.string(from: Date())

        do {
            try await dbQueue.write { db in
                let pendingLocations = try Self.pendingManualAddressRecords(in: db, campaignId: campaignId)
                let pendingIds = try Self.pendingAddressMutationIds(in: db, campaignId: campaignId)
                let existingLinks = try CachedBuildingAddressLinkRecord
                    .filter(Column("campaign_id") == campaignId)
                    .fetchAll(db)
                let protectedLinks = existingLinks.filter {
                    ($0.source ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased().hasPrefix("manual")
                }
                let protectedAddressIds = Set(
                    protectedLinks.map { $0.addressId.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
                )

                try CachedBuildingRecord.filter(Column("campaign_id") == campaignId).deleteAll(db)
                try CachedAddressRecord.filter(Column("campaign_id") == campaignId).deleteAll(db)
                try CachedParcelRecord.filter(Column("campaign_id") == campaignId).deleteAll(db)
                try CachedRoadRecord.filter(Column("campaign_id") == campaignId).deleteAll(db)

                let generatedLinkIds = existingLinks
                    .filter {
                        !($0.source ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased().hasPrefix("manual")
                    }
                    .map(\.id)
                if !generatedLinkIds.isEmpty {
                    try CachedBuildingAddressLinkRecord
                        .filter(generatedLinkIds.contains(Column("id")))
                        .deleteAll(db)
                }

                for feature in bundle.buildings.features {
                    let sourceId = feature.properties.canonicalBuildingIdentifier ?? feature.id ?? UUID().uuidString
                    let record = CachedBuildingRecord(
                        id: cacheScopedId(campaignId: campaignId, entityId: sourceId),
                        campaignId: campaignId,
                        sourceId: sourceId,
                        externalId: feature.properties.gersId ?? feature.properties.buildingId,
                        geometryGeoJSON: OfflineJSONCodec.encodeMapCache(feature.geometry) ?? "{}",
                        propertiesJSON: OfflineJSONCodec.encode(feature.properties),
                        payloadJSON: OfflineJSONCodec.encodeMapCache(feature),
                        updatedAt: updatedAt
                    )
                    try record.save(db)
                }

                for feature in bundle.addresses.features {
                    let sourceId = feature.properties.id ?? feature.id ?? UUID().uuidString
                    guard !pendingIds.contains(sourceId.lowercased()) else { continue }
                    let coordinate = feature.geometry.asPoint
                    let formatted = feature.properties.formatted?.trimmingCharacters(in: .whitespacesAndNewlines)
                    let record = CachedAddressRecord(
                        id: cacheScopedId(campaignId: campaignId, entityId: sourceId),
                        campaignId: campaignId,
                        buildingId: feature.properties.buildingGersId,
                        address: formatted?.isEmpty == false ? formatted : [feature.properties.houseNumber, feature.properties.streetName].compactMap { $0 }.joined(separator: " "),
                        unit: nil,
                        city: feature.properties.locality,
                        province: nil,
                        postalCode: feature.properties.postalCode,
                        latitude: coordinate?[safe: 1],
                        longitude: coordinate?[safe: 0],
                        payloadJSON: OfflineJSONCodec.encodeMapCache(feature),
                        updatedAt: updatedAt
                    )
                    try record.save(db)
                }

                for record in pendingLocations { try record.save(db) }

                for feature in bundle.parcels.features {
                    let sourceId = feature.properties.parcelId
                        ?? feature.properties.externalId
                        ?? feature.properties.id
                        ?? feature.id
                        ?? UUID().uuidString
                    let record = CachedParcelRecord(
                        id: cacheScopedId(campaignId: campaignId, entityId: sourceId),
                        campaignId: campaignId,
                        externalId: feature.properties.externalId ?? feature.properties.parcelId,
                        geometryGeoJSON: OfflineJSONCodec.encodeMapCache(feature.geometry) ?? "{}",
                        propertiesJSON: OfflineJSONCodec.encode(feature.properties),
                        payloadJSON: OfflineJSONCodec.encodeMapCache(feature),
                        updatedAt: updatedAt
                    )
                    try record.save(db)
                }

                for feature in bundle.roads.features {
                    let sourceId = feature.properties.id ?? feature.id ?? UUID().uuidString
                    let record = CachedRoadRecord(
                        id: cacheScopedId(campaignId: campaignId, entityId: sourceId),
                        campaignId: campaignId,
                        geometryGeoJSON: OfflineJSONCodec.encodeMapCache(feature.geometry) ?? "{}",
                        propertiesJSON: OfflineJSONCodec.encode(feature.properties),
                        updatedAt: updatedAt
                    )
                    try record.save(db)
                }

                var linksByAddress: [String: ClientBuildingAddressLink] = [:]
                for link in bundle.links {
                    let normalizedAddressId = link.addressId.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                    let normalizedBuildingId = link.buildingId.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !normalizedAddressId.isEmpty,
                          !normalizedBuildingId.isEmpty,
                          !pendingIds.contains(normalizedAddressId),
                          !protectedAddressIds.contains(normalizedAddressId) else {
                        continue
                    }
                    if let existing = linksByAddress[normalizedAddressId],
                       existing.confidence >= link.confidence {
                        continue
                    }
                    linksByAddress[normalizedAddressId] = link
                }

                // Index address aliases once. Scanning and decoding the whole campaign
                // for every link makes map opening quadratic and blocks all cache reads.
                let addressRecords = try CachedAddressRecord
                    .filter(Column("campaign_id") == campaignId)
                    .fetchAll(db)
                var addressesByCacheId = Dictionary(uniqueKeysWithValues: addressRecords.map { ($0.id, $0) })
                var cacheIdsByAddressId: [String: [String]] = [:]
                let scopedPrefix = "\(campaignId.lowercased()):"
                for record in addressRecords {
                    let feature = OfflineJSONCodec.decode(AddressFeature.self, from: record.payloadJSON)
                    let unscopedId = record.id.lowercased().hasPrefix(scopedPrefix)
                        ? String(record.id.dropFirst(scopedPrefix.count))
                        : record.id
                    let aliases = Set([feature?.properties.id, feature?.id, unscopedId]
                        .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
                        .filter { !$0.isEmpty })
                    for alias in aliases {
                        cacheIdsByAddressId[alias, default: []].append(record.id)
                    }
                }

                func applyAddressLink(addressId: String, buildingId: String) throws {
                    let normalizedAddressId = addressId.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                    guard !normalizedAddressId.isEmpty else { return }
                    for cacheId in cacheIdsByAddressId[normalizedAddressId] ?? [] {
                        guard let addressRecord = addressesByCacheId[cacheId] else { continue }
                        let feature = OfflineJSONCodec.decode(AddressFeature.self, from: addressRecord.payloadJSON)
                        let updatedFeature = feature.map {
                            AddressFeature(
                                type: $0.type,
                                id: $0.id,
                                geometry: $0.geometry,
                                properties: AddressProperties(
                                    id: $0.properties.id,
                                    gersId: $0.properties.gersId,
                                    buildingGersId: buildingId,
                                    houseNumber: $0.properties.houseNumber,
                                    streetName: $0.properties.streetName,
                                    postalCode: $0.properties.postalCode,
                                    locality: $0.properties.locality,
                                    formatted: $0.properties.formatted,
                                    source: $0.properties.source
                                )
                            )
                        }
                        let updated = CachedAddressRecord(
                            id: addressRecord.id,
                            campaignId: addressRecord.campaignId,
                            buildingId: buildingId,
                            address: addressRecord.address,
                            unit: addressRecord.unit,
                            city: addressRecord.city,
                            province: addressRecord.province,
                            postalCode: addressRecord.postalCode,
                            latitude: addressRecord.latitude,
                            longitude: addressRecord.longitude,
                            payloadJSON: updatedFeature.flatMap { OfflineJSONCodec.encodeMapCache($0) } ?? addressRecord.payloadJSON,
                            updatedAt: updatedAt
                        )
                        try updated.save(db)
                        addressesByCacheId[cacheId] = updated
                    }
                }

                for link in linksByAddress.values {
                    let normalizedAddressId = link.addressId.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                    let normalizedBuildingId = link.buildingId.trimmingCharacters(in: .whitespacesAndNewlines)
                    let record = CachedBuildingAddressLinkRecord(
                        id: cacheScopedId(campaignId: campaignId, entityId: "\(normalizedBuildingId.lowercased()):\(normalizedAddressId)"),
                        campaignId: campaignId,
                        buildingId: normalizedBuildingId,
                        addressId: normalizedAddressId,
                        confidence: link.confidence,
                        source: link.matchType,
                        updatedAt: updatedAt
                    )
                    try record.save(db)
                    try applyAddressLink(addressId: normalizedAddressId, buildingId: normalizedBuildingId)
                }

                for link in protectedLinks {
                    try applyAddressLink(addressId: link.addressId, buildingId: link.buildingId)
                }

                let metadata = CachedCampaignMapBundleRecord(
                    campaignId: campaignId,
                    assetSignature: bundle.assetSignature,
                    sourceVersion: bundle.sourceVersion,
                    displayModeHint: bundle.displayModeHint,
                    linksStatus: bundle.linksStatus,
                    countsJSON: bundle.tileMetadataCountsJSON,
                    layerFetchedAtJSON: bundle.layerFetchedAt.flatMap { OfflineJSONCodec.encode($0) },
                    reconciliationJSON: bundle.reconciliation.flatMap { OfflineJSONCodec.encode($0) },
                    reconciliationReportJSON: bundle.reconciliationReport.flatMap { OfflineJSONCodec.encode($0) },
                    addressOrphansJSON: bundle.addressOrphans.flatMap { OfflineJSONCodec.encode($0) },
                    buildingOrphansJSON: bundle.buildingOrphans.flatMap { OfflineJSONCodec.encode($0) },
                    buildingUnitsJSON: bundle.buildingUnits.flatMap { OfflineJSONCodec.encode($0) },
                    builtAt: bundle.builtAt,
                    expiresAt: bundle.expiresAt,
                    updatedAt: updatedAt
                )
                try metadata.save(db)
            }
            return true
        } catch {
            print("⚠️ [CampaignRepository] Failed to replace campaign map bundle atomically: \(error.localizedDescription)")
            return false
        }
    }

    private static func decodeCachedBuildingFeature(from record: CachedBuildingRecord) -> BuildingFeature? {
        if let feature = OfflineJSONCodec.decode(BuildingFeature.self, from: record.payloadJSON) {
            return feature
        }
        guard let geometry = OfflineJSONCodec.decode(MapFeatureGeoJSONGeometry.self, from: record.geometryGeoJSON),
              let properties = OfflineJSONCodec.decode(BuildingProperties.self, from: record.propertiesJSON) else {
            return nil
        }
        return BuildingFeature(
            type: "Feature",
            id: record.sourceId ?? record.id,
            geometry: geometry,
            properties: properties
        )
    }

    private static func decodeCachedParcelFeature(from record: CachedParcelRecord) -> ParcelFeature? {
        if let feature = OfflineJSONCodec.decode(ParcelFeature.self, from: record.payloadJSON) {
            return feature
        }
        guard let geometry = OfflineJSONCodec.decode(MapFeatureGeoJSONGeometry.self, from: record.geometryGeoJSON),
              let properties = OfflineJSONCodec.decode(ParcelProperties.self, from: record.propertiesJSON) else {
            return nil
        }
        return ParcelFeature(
            type: "Feature",
            id: record.externalId ?? record.id,
            geometry: geometry,
            properties: properties
        )
    }

    private static func decodeLocalFallbackBuildingFeature(from record: LocalFallbackBuildingRecord) -> BuildingFeature? {
        if let feature = OfflineJSONCodec.decode(BuildingFeature.self, from: record.payloadJSON) {
            return feature
        }
        guard let geometry = OfflineJSONCodec.decode(MapFeatureGeoJSONGeometry.self, from: record.geometryGeoJSON) else {
            return nil
        }
        let properties = BuildingProperties(
            id: record.localGeometryId,
            buildingId: record.localGeometryId,
            addressId: record.addressId,
            gersId: record.localGeometryId,
            height: 8,
            heightM: 8,
            minHeight: 0,
            isTownhome: false,
            unitsCount: 1,
            addressText: nil,
            matchMethod: "manual_fallback",
            featureStatus: "matched",
            featureType: "manual_fallback",
            status: "not_visited",
            scansToday: 0,
            scansTotal: 0,
            lastScanSecondsAgo: nil,
            houseNumber: nil,
            streetName: nil,
            confidence: 1,
            source: record.geometrySource,
            addressCount: 1,
            areaSqm: 80,
            buildingType: "residential",
            qrScanned: false,
            isLinked: true
        )
        return BuildingFeature(
            type: "Feature",
            id: record.localGeometryId,
            geometry: geometry,
            properties: properties
        )
    }

    /// Same presence rule as getCampaignMapBundle, without loading or decoding map geometry.
    func hasCampaignMapBundle(campaignId: String) async -> Bool {
        (try? await dbQueue.read { db in
            try !CachedBuildingRecord.filter(Column("campaign_id") == campaignId).isEmpty(db) ||
                !CachedAddressRecord.filter(Column("campaign_id") == campaignId).isEmpty(db) ||
                !CachedParcelRecord.filter(Column("campaign_id") == campaignId).isEmpty(db) ||
                !CachedRoadRecord.filter(Column("campaign_id") == campaignId).isEmpty(db)
        }) ?? false
    }

    private static func mapContentRevision(_ db: Database, campaignId: String) throws -> Int {
        try Int.fetchOne(db, sql: "SELECT revision FROM campaign_map_content_revisions WHERE campaign_id = ?", arguments: [campaignId]) ?? 0
    }

    private struct MapBundleRecordSnapshot: @unchecked Sendable {
        let revision: Int
        let buildingRecords: [CachedBuildingRecord]
        let fallbackRecords: [LocalFallbackBuildingRecord]
        let addressRecords: [CachedAddressRecord]
        let linkRecords: [CachedBuildingAddressLinkRecord]
        let roadRecords: [CachedRoadRecord]
        let parcelRecords: [CachedParcelRecord]
        let metadataRecord: CachedCampaignMapBundleRecord?
    }

    private enum MapBundleRead: @unchecked Sendable {
        case cached(OfflineCampaignMapBundle)
        case snapshot(MapBundleRecordSnapshot)
    }

    func getCampaignMapBundle(campaignId: String) async -> OfflineCampaignMapBundle? {
        let trace = PerfTrace.begin("campaign_open", "local_map_snapshot", fields: ["campaign": campaignId])
        let readTrace = PerfTrace.begin("campaign_open", "local_map_database_read", fields: ["campaign": campaignId])
        let readQueue = metadataReadQueue ?? dbQueue
        func readSnapshot(on queue: DatabaseQueue) async throws -> MapBundleRead? {
        try await queue.read { db in
            let revision = try Self.mapContentRevision(db, campaignId: campaignId)
            if let cached = self.cachedMapBundle(campaignId: campaignId, revision: revision) {
                return .cached(cached)
            }
            let buildings = try CachedBuildingRecord.filter(Column("campaign_id") == campaignId).fetchAll(db)
            let fallbacks = try LocalFallbackBuildingRecord.filter(Column("campaign_id") == campaignId).fetchAll(db)
            let addresses = try CachedAddressRecord.filter(Column("campaign_id") == campaignId).fetchAll(db)
            let links = try CachedBuildingAddressLinkRecord.filter(Column("campaign_id") == campaignId).fetchAll(db)
            let roads = try CachedRoadRecord.filter(Column("campaign_id") == campaignId).fetchAll(db)
            let parcels = try CachedParcelRecord.filter(Column("campaign_id") == campaignId).fetchAll(db)
            let metadata = try CachedCampaignMapBundleRecord.filter(Column("campaign_id") == campaignId).fetchOne(db)
            guard !buildings.isEmpty || !addresses.isEmpty || !parcels.isEmpty || !roads.isEmpty else { return nil }
            return .snapshot(MapBundleRecordSnapshot(revision: revision, buildingRecords: buildings,
                fallbackRecords: fallbacks, addressRecords: addresses, linkRecords: links,
                roadRecords: roads, parcelRecords: parcels, metadataRecord: metadata))
        }
        }
        let read: MapBundleRead?
        do { read = try await readSnapshot(on: readQueue) }
        catch { read = try? await readSnapshot(on: dbQueue) }
        readTrace.end(status: read == nil ? "missing" : "ready")
        guard let read else {
            trace.end(status: "missing")
            return nil
        }
        switch read {
        case .cached(let bundle):
            trace.end(status: "memory_cache")
            return bundle
        case .snapshot(let snapshot):
            let bundle = await Task.detached(priority: .userInitiated) {
                Self.decodeMapBundleSnapshot(snapshot)
            }.value
            // A write during decoding may have changed the map. Never publish a
            // stale snapshot: fall back to the original serialized read in that case.
            let committed = (try? await readQueue.read { db -> Bool in
                guard try Self.mapContentRevision(db, campaignId: campaignId) == snapshot.revision else { return false }
                self.cacheMapBundle(bundle, campaignId: campaignId, revision: snapshot.revision)
                return true
            }) ?? false
            if committed {
                trace.end(status: "decoded_off_queue")
                return bundle
            }
            let fresh = await getCampaignMapBundleLocked(campaignId: campaignId)
            trace.end(status: "concurrent_write_serialized_retry")
            return fresh
        }
    }

    /// Decode small batches with one decoder while retaining the row-by-row
    /// fallback for legacy records or an invalid payload.
    private static func decodeCachedBatch<Record, Feature: Decodable>(
        _ records: ArraySlice<Record>, payload: (Record) -> String?, fallback: (Record) -> Feature?
    ) -> [Feature] {
        let batchSize = 256
        var result: [Feature] = []
        result.reserveCapacity(records.count)
        var start = records.startIndex
        while start < records.endIndex {
            let end = min(start + batchSize, records.endIndex)
            let batch = records[start..<end]
            let payloads = batch.compactMap(payload)
            if payloads.count == batch.count,
               let data = ("[" + payloads.joined(separator: ",") + "]").data(using: .utf8),
               let decoded = try? JSONDecoder.supabaseDates.decode([Feature].self, from: data),
               decoded.count == batch.count {
                result.append(contentsOf: decoded)
            } else {
                result.append(contentsOf: batch.compactMap(fallback))
            }
            start = end
        }
        return result
    }

    private static func decodeMapBundleSnapshot(_ snapshot: MapBundleRecordSnapshot) -> OfflineCampaignMapBundle {
        let buildingRecords = snapshot.buildingRecords
        let fallbackRecords = snapshot.fallbackRecords
        let addressRecords = snapshot.addressRecords
        let linkRecords = snapshot.linkRecords
        let roadRecords = snapshot.roadRecords
        let parcelRecords = snapshot.parcelRecords
        let metadataRecord = snapshot.metadataRecord
        var buildings: [BuildingFeature] = []
        var addresses: [AddressFeature] = []
        var parcels: [ParcelFeature] = []
        let decodeTrace = PerfTrace.begin("campaign_open", "local_map_decode", fields: [
            "buildings": buildingRecords.count, "addresses": addressRecords.count, "parcels": parcelRecords.count
        ])
        if buildingRecords.count + addressRecords.count + parcelRecords.count >= 3_000 {
            // Split each independent collection into ordered chunks. A large
            // parcel collection no longer leaves the other decode workers idle.
            let chunksPerKind = 2
            let resultLock = NSLock()
            var buildingChunks = [[BuildingFeature]?](repeating: nil, count: chunksPerKind)
            var addressChunks = [[AddressFeature]?](repeating: nil, count: chunksPerKind)
            var parcelChunks = [[ParcelFeature]?](repeating: nil, count: chunksPerKind)
            func bounds(_ count: Int, _ chunk: Int) -> Range<Int> {
                (count * chunk / chunksPerKind)..<(count * (chunk + 1) / chunksPerKind)
            }
            DispatchQueue.concurrentPerform(iterations: chunksPerKind * 3) { index in
                let chunk = index % chunksPerKind
                switch index / chunksPerKind {
                case 0:
                    let result: [BuildingFeature] = Self.decodeCachedBatch(buildingRecords[bounds(buildingRecords.count, chunk)], payload: { $0.payloadJSON }, fallback: Self.decodeCachedBuildingFeature(from:))
                    resultLock.lock(); buildingChunks[chunk] = result; resultLock.unlock()
                case 1:
                    let result: [AddressFeature] = Self.decodeCachedBatch(addressRecords[bounds(addressRecords.count, chunk)], payload: { $0.payloadJSON }, fallback: { OfflineJSONCodec.decode(AddressFeature.self, from: $0.payloadJSON) })
                    resultLock.lock(); addressChunks[chunk] = result; resultLock.unlock()
                default:
                    let result: [ParcelFeature] = Self.decodeCachedBatch(parcelRecords[bounds(parcelRecords.count, chunk)], payload: { $0.payloadJSON }, fallback: Self.decodeCachedParcelFeature(from:))
                    resultLock.lock(); parcelChunks[chunk] = result; resultLock.unlock()
                }
            }
            buildings = buildingChunks.flatMap { $0 ?? [] }
            addresses = addressChunks.flatMap { $0 ?? [] }
            parcels = parcelChunks.flatMap { $0 ?? [] }
        } else {
            buildings = buildingRecords.compactMap(Self.decodeCachedBuildingFeature(from:))
            addresses = addressRecords.compactMap { OfflineJSONCodec.decode(AddressFeature.self, from: $0.payloadJSON) }
            parcels = parcelRecords.compactMap(Self.decodeCachedParcelFeature(from:))
        }
        decodeTrace.end()
        let fallbackBuildings = fallbackRecords.compactMap(Self.decodeLocalFallbackBuildingFeature(from:))
        var seenBuildingIds = Set(buildings.compactMap { ($0.id ?? $0.properties.canonicalBuildingIdentifier)?.lowercased() })
        let mergedBuildings = buildings + fallbackBuildings.filter { feature in
            let identifier = (feature.id ?? feature.properties.canonicalBuildingIdentifier ?? feature.properties.id).lowercased()
            return seenBuildingIds.insert(identifier).inserted
        }
        let linkTrace = PerfTrace.begin("campaign_open", "local_map_merge_links", fields: ["links": linkRecords.count])
        let linkedBundle = Self.mergeCachedBuildingAddressLinks(
            linkRecords,
            buildings: mergedBuildings,
            addresses: addresses
        )
        linkTrace.end()
        let roads = roadRecords.compactMap { record -> RoadFeature? in
            guard let geometry = OfflineJSONCodec.decode(MapFeatureGeoJSONGeometry.self, from: record.geometryGeoJSON),
                  let properties = OfflineJSONCodec.decode(RoadProperties.self, from: record.propertiesJSON) else {
                return nil
            }
            return RoadFeature(
                type: "Feature",
                id: properties.id ?? record.id,
                geometry: geometry,
                properties: properties
            )
        }

        let bundle = OfflineCampaignMapBundle(
            buildings: BuildingFeatureCollection(type: "FeatureCollection", features: linkedBundle.buildings),
            addresses: AddressFeatureCollection(type: "FeatureCollection", features: linkedBundle.addresses),
            parcels: ParcelFeatureCollection(type: "FeatureCollection", features: parcels),
            roads: RoadFeatureCollection(type: "FeatureCollection", features: roads),
            addressOrphans: metadataRecord?.addressOrphansJSON.flatMap {
                OfflineJSONCodec.decode([AnyCodable].self, from: $0)
            } ?? [],
            buildingOrphans: metadataRecord?.buildingOrphansJSON.flatMap {
                OfflineJSONCodec.decode([AnyCodable].self, from: $0)
            } ?? [],
            buildingUnits: metadataRecord?.buildingUnitsJSON.flatMap {
                OfflineJSONCodec.decode([CanonicalTownhouseUnit].self, from: $0)
            } ?? [],
            metadata: metadataRecord?.metadata
        )
        return bundle
    }

    private func getCampaignMapBundleLocked(campaignId: String) async -> OfflineCampaignMapBundle? {
        try? await dbQueue.read { db in
            let revision = try Self.mapContentRevision(db, campaignId: campaignId)
            if let cached = self.cachedMapBundle(campaignId: campaignId, revision: revision) {
                return cached
            }
            let buildingRecords = try CachedBuildingRecord
                .filter(Column("campaign_id") == campaignId)
                .fetchAll(db)
            let fallbackRecords = try LocalFallbackBuildingRecord
                .filter(Column("campaign_id") == campaignId)
                .fetchAll(db)
            let addressRecords = try CachedAddressRecord
                .filter(Column("campaign_id") == campaignId)
                .fetchAll(db)
            let linkRecords = try CachedBuildingAddressLinkRecord
                .filter(Column("campaign_id") == campaignId)
                .fetchAll(db)
            let roadRecords = try CachedRoadRecord
                .filter(Column("campaign_id") == campaignId)
                .fetchAll(db)
            let parcelRecords = try CachedParcelRecord
                .filter(Column("campaign_id") == campaignId)
                .fetchAll(db)
            let metadataRecord = try CachedCampaignMapBundleRecord
                .filter(Column("campaign_id") == campaignId)
                .fetchOne(db)

            guard !buildingRecords.isEmpty || !addressRecords.isEmpty || !parcelRecords.isEmpty || !roadRecords.isEmpty else {
                return nil
            }

            let bundle = Self.decodeMapBundleSnapshot(MapBundleRecordSnapshot(
                revision: revision, buildingRecords: buildingRecords, fallbackRecords: fallbackRecords,
                addressRecords: addressRecords, linkRecords: linkRecords, roadRecords: roadRecords,
                parcelRecords: parcelRecords, metadataRecord: metadataRecord
            ))
            self.cacheMapBundle(bundle, campaignId: campaignId, revision: revision)
            return bundle
        }
    }

    func getCampaignMapBundleMetadata(campaignId: String) async -> CachedCampaignMapBundleMetadata? {
        func read(_ queue: DatabaseQueue) async throws -> CachedCampaignMapBundleMetadata? {
            try await queue.read { db in
                let trace = PerfTrace.begin("campaign_open", "local_metadata_query", fields: ["campaign": campaignId])
                defer { trace.end() }
                return try CachedCampaignMapBundleRecord
                    .filter(Column("campaign_id") == campaignId)
                    .fetchOne(db)?
                    .metadata
            }
        }
        if let metadataReadQueue {
            do { if let metadata = try await read(metadataReadQueue) { return metadata } }
            catch { /* Fall back to the main queue if the reader is unavailable. */ }
        }
        return try? await read(dbQueue)
    }

    private static func mergeCachedBuildingAddressLinks(
        _ linkRecords: [CachedBuildingAddressLinkRecord],
        buildings: [BuildingFeature],
        addresses: [AddressFeature]
    ) -> (buildings: [BuildingFeature], addresses: [AddressFeature]) {
        guard !linkRecords.isEmpty else {
            return (buildings, addresses)
        }

        let linksByBuilding = Dictionary(grouping: linkRecords) {
            $0.buildingId.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        }
        let linksByAddress = Dictionary(
            grouping: linkRecords,
            by: { $0.addressId.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
        ).compactMapValues { records in
            records.sorted { ($0.confidence ?? 0) > ($1.confidence ?? 0) }.first
        }
        let addressesById = Dictionary(uniqueKeysWithValues: addresses.compactMap { feature -> (String, AddressFeature)? in
            guard let id = feature.properties.id ?? feature.id else { return nil }
            return (id.lowercased(), feature)
        })

        let updatedBuildings = buildings.map { feature -> BuildingFeature in
            let identifiers = feature.properties.buildingIdentifierCandidates.map { $0.lowercased() }
            let links = identifiers.flatMap { linksByBuilding[$0] ?? [] }
            guard !links.isEmpty else { return feature }

            let addressIds = Array(Set(links.map {
                $0.addressId.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            }.filter { !$0.isEmpty })).sorted()
            let linkedAddresses = addressIds.compactMap { addressesById[$0] }
            let firstAddress = linkedAddresses.first
            let bestConfidence = max(
                feature.properties.confidence ?? 0,
                links.compactMap(\.confidence).max() ?? 0
            )
            let bestMatch = links
                .sorted { ($0.confidence ?? 0) > ($1.confidence ?? 0) }
                .first?
                .source

            let updatedProperties = BuildingProperties(
                id: feature.properties.id,
                buildingId: feature.properties.buildingId ?? links.first?.buildingId,
                addressId: addressIds.count == 1 ? addressIds.first : feature.properties.addressId,
                addressIds: addressIds,
                gersId: feature.properties.gersId,
                height: feature.properties.height,
                heightM: feature.properties.heightM,
                minHeight: feature.properties.minHeight,
                isTownhome: addressIds.count > 1,
                unitsCount: max(addressIds.count, 1),
                addressText: addressIds.count == 1 ? firstAddress?.properties.formatted ?? feature.properties.addressText : feature.properties.addressText,
                matchMethod: feature.properties.matchMethod ?? bestMatch,
                featureStatus: "matched",
                featureType: "matched_house",
                status: feature.properties.status,
                scansToday: feature.properties.scansToday,
                scansTotal: feature.properties.scansTotal,
                lastScanSecondsAgo: feature.properties.lastScanSecondsAgo,
                houseNumber: addressIds.count == 1 ? firstAddress?.properties.houseNumber ?? feature.properties.houseNumber : feature.properties.houseNumber,
                streetName: addressIds.count == 1 ? firstAddress?.properties.streetName ?? feature.properties.streetName : feature.properties.streetName,
                confidence: bestConfidence > 0 ? bestConfidence : feature.properties.confidence,
                source: feature.properties.source,
                addressCount: addressIds.count,
                areaSqm: feature.properties.areaSqm,
                buildingType: feature.properties.buildingType,
                qrScanned: feature.properties.qrScanned,
                isLinked: !addressIds.isEmpty
            )
            return BuildingFeature(
                type: feature.type,
                id: feature.id,
                geometry: feature.geometry,
                properties: updatedProperties
            )
        }

        let updatedAddresses = addresses.map { feature -> AddressFeature in
            guard let id = feature.properties.id ?? feature.id,
                  let link = linksByAddress[id.lowercased()] else {
                return feature
            }

            let updatedProperties = AddressProperties(
                id: feature.properties.id,
                gersId: feature.properties.gersId,
                buildingGersId: feature.properties.buildingGersId ?? link.buildingId,
                houseNumber: feature.properties.houseNumber,
                streetName: feature.properties.streetName,
                postalCode: feature.properties.postalCode,
                locality: feature.properties.locality,
                formatted: feature.properties.formatted,
                source: feature.properties.source
            )
            return AddressFeature(
                type: feature.type,
                id: feature.id,
                geometry: feature.geometry,
                properties: updatedProperties
            )
        }

        return (updatedBuildings, updatedAddresses)
    }

    private static func saveRoundStatus(_ row: AddressStatusRow, cycle: Int, in db: Database) throws {
        guard let payload = OfflineJSONCodec.encode(row) else { return }
        try db.execute(sql: """
            INSERT INTO cached_round_statuses(campaign_id,cycle_number,address_id,payload_json,updated_at)
            VALUES (?,?,?,?,?) ON CONFLICT(campaign_id,cycle_number,address_id) DO UPDATE
            SET payload_json=excluded.payload_json, updated_at=excluded.updated_at
            WHERE excluded.updated_at >= cached_round_statuses.updated_at
            """, arguments: [row.campaignId.uuidString, cycle, row.addressId.uuidString, payload, OfflineDateCodec.string(from: row.updatedAt)])
    }

    func cacheRoundStatuses(campaignId: UUID, cycle: Int, rows: [AddressStatusRow]) async throws {
        try await dbQueue.write { db in
            let pending = try OutboxEntry.fetchAll(db, sql: "SELECT * FROM sync_outbox WHERE synced_at IS NULL")
                .compactMap { $0.decodedPayload(AddressStatusOutboxPayload.self) }
                .filter { $0.campaignId.caseInsensitiveCompare(campaignId.uuidString) == .orderedSame && $0.farmExecutionContext?.cycleNumber == cycle }
            let retained = Set(rows.map { $0.addressId.uuidString }).union(pending.flatMap(\.addressIds).compactMap(UUID.init(uuidString:)).map(\.uuidString))
            let existing = try String.fetchAll(db, sql: "SELECT address_id FROM cached_round_statuses WHERE campaign_id=? AND cycle_number=?", arguments: [campaignId.uuidString, cycle])
            for id in existing where !retained.contains(id) {
                try db.execute(sql: "DELETE FROM cached_round_statuses WHERE campaign_id=? AND cycle_number=? AND address_id=?", arguments: [campaignId.uuidString, cycle, id])
            }
            for row in rows { try Self.saveRoundStatus(row, cycle: cycle, in: db) }
            try db.execute(sql: "INSERT OR IGNORE INTO cached_round_status_snapshots VALUES (?,?)", arguments: [campaignId.uuidString, cycle])
        }
    }

    func roundStatuses(campaignId: UUID, cycle: Int, requireSnapshot: Bool) async throws -> [UUID: AddressStatusRow] {
        try await dbQueue.read { db in
            let hasSnapshot = try Bool.fetchOne(db, sql: "SELECT EXISTS(SELECT 1 FROM cached_round_status_snapshots WHERE campaign_id=? AND cycle_number=?)", arguments: [campaignId.uuidString, cycle]) ?? false
            if requireSnapshot && !hasSnapshot {
                throw NSError(domain: "FarmRound", code: 2, userInfo: [NSLocalizedDescriptionKey: "Connect once to load this round’s saved progress."])
            }
            let payloads = try String.fetchAll(db, sql: "SELECT payload_json FROM cached_round_statuses WHERE campaign_id=? AND cycle_number=?", arguments: [campaignId.uuidString, cycle])
            return Dictionary(uniqueKeysWithValues: payloads.compactMap { OfflineJSONCodec.decode(AddressStatusRow.self, from: $0) }.map { ($0.addressId, $0) })
        }
    }

    func getStatuses(campaignId: UUID, addressIds: [UUID]? = nil) async -> [UUID: AddressStatusRow] {
        if let addressIds, addressIds.isEmpty { return [:] }
        return (try? await dbQueue.read { db in
            var request = CachedAddressStatusRecord
                .filter(Column("campaign_id") == campaignId.uuidString)
            if let addressIds {
                request = request.filter(addressIds.map(\.uuidString).contains(Column("address_id")))
            }
            let records = try request.fetchAll(db)

            var rows: [UUID: AddressStatusRow] = [:]
            for record in records {
                if let row = OfflineJSONCodec.decode(AddressStatusRow.self, from: record.payloadJSON) {
                    rows[row.addressId] = row
                } else if let addressIdString = record.addressId,
                          let addressId = UUID(uuidString: addressIdString) {
                    let status = AddressStatus(rawValue: record.status ?? "") ?? .none
                    let updatedAt = OfflineDateCodec.date(from: record.updatedAt) ?? Date()
                    rows[addressId] = AddressStatusRow(
                        id: addressId,
                        addressId: addressId,
                        campaignId: campaignId,
                        status: status,
                        lastVisitedAt: status == .none ? nil : updatedAt,
                        notes: record.notes,
                        visitCount: 0,
                        lastActionBy: nil,
                        lastSessionId: nil,
                        lastHomeEventId: nil,
                        revision: 0,
                        sourceOccurredAt: updatedAt,
                        lastClientMutationId: nil,
                        createdAt: updatedAt,
                        updatedAt: updatedAt
                    )
                }
            }
            return rows
        }) ?? [:]
    }

    func getDirtyStatuses(campaignId: UUID) async -> [UUID: AddressStatusRow] {
        (try? await dbQueue.read { db in
            let records = try CachedAddressStatusRecord
                .filter(Column("campaign_id") == campaignId.uuidString && Column("dirty") != 0)
                .fetchAll(db)

            var rows: [UUID: AddressStatusRow] = [:]
            for record in records {
                if let row = OfflineJSONCodec.decode(AddressStatusRow.self, from: record.payloadJSON) {
                    rows[row.addressId] = row
                } else if let addressIdString = record.addressId,
                          let addressId = UUID(uuidString: addressIdString) {
                    let status = AddressStatus(rawValue: record.status ?? "") ?? .none
                    let updatedAt = OfflineDateCodec.date(from: record.updatedAt) ?? Date()
                    rows[addressId] = AddressStatusRow(
                        id: addressId,
                        addressId: addressId,
                        campaignId: campaignId,
                        status: status,
                        lastVisitedAt: status == .none ? nil : updatedAt,
                        notes: record.notes,
                        visitCount: 0,
                        lastActionBy: nil,
                        lastSessionId: nil,
                        lastHomeEventId: nil,
                        revision: 0,
                        sourceOccurredAt: updatedAt,
                        lastClientMutationId: nil,
                        createdAt: updatedAt,
                        updatedAt: updatedAt
                    )
                }
            }
            return rows
        }) ?? [:]
    }

    func getOfflineAssetCounts(campaignId: String) async -> CampaignOfflineAssetCounts {
        (try? await dbQueue.read { db in
            let buildings = try CachedBuildingRecord
                .filter(Column("campaign_id") == campaignId)
                .fetchCount(db)
            let addresses = try CachedAddressRecord
                .filter(Column("campaign_id") == campaignId)
                .fetchCount(db)
            let buildingLinks = try CachedBuildingAddressLinkRecord
                .filter(Column("campaign_id") == campaignId)
                .fetchCount(db)
            let addressOrphans = try CachedAddressOrphanRecord
                .filter(Column("campaign_id") == campaignId)
                .fetchCount(db)
            let statuses = try CachedAddressStatusRecord
                .filter(Column("campaign_id") == campaignId)
                .fetchCount(db)
            let roads = try CachedRoadRecord
                .filter(Column("campaign_id") == campaignId)
                .fetchCount(db)
            let metadata = try CachedAddressCaptureMetadataRecord
                .filter(Column("campaign_id") == campaignId)
                .fetchCount(db)

            return CampaignOfflineAssetCounts(
                buildings: buildings,
                addresses: addresses,
                buildingLinks: buildingLinks,
                addressOrphans: addressOrphans,
                statuses: statuses,
                roads: roads,
                metadata: metadata
            )
        }) ?? CampaignOfflineAssetCounts(
            buildings: 0,
            addresses: 0,
            buildingLinks: 0,
            addressOrphans: 0,
            statuses: 0,
            roads: 0,
            metadata: 0
        )
    }

    func deleteBuildingLocally(
        campaignId: String,
        buildingId: String
    ) async -> OfflineDeletedBuildingSnapshot {
        let normalizedBuildingId = buildingId
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()

        guard !normalizedBuildingId.isEmpty else {
            return OfflineDeletedBuildingSnapshot(buildingIdentifiers: [], deletedAddressIds: [])
        }

        return (try? await dbQueue.write { db in
            let buildingRecords = try CachedBuildingRecord
                .filter(Column("campaign_id") == campaignId)
                .fetchAll(db)

            var matchedBuildingCacheIds = Set<String>()
            var buildingIdentifiers = Set([normalizedBuildingId])

            for record in buildingRecords {
                let sourceId = record.sourceId?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                let externalId = record.externalId?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                let feature = OfflineJSONCodec.decode(BuildingFeature.self, from: record.payloadJSON)
                let featureIdentifiers = Set(
                    (feature?.properties.buildingIdentifierCandidates ?? [])
                        .map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
                        .filter { !$0.isEmpty }
                )

                let recordIdentifiers = Set([sourceId, externalId].compactMap { $0 }).union(featureIdentifiers)
                guard recordIdentifiers.contains(normalizedBuildingId) else { continue }

                matchedBuildingCacheIds.insert(record.id)
                buildingIdentifiers.formUnion(recordIdentifiers)
            }

            let linkRecords = try CachedBuildingAddressLinkRecord
                .filter(Column("campaign_id") == campaignId)
                .fetchAll(db)

            var linkCacheIdsToDelete = Set<String>()
            let linkedAddressIds = Set(linkRecords.compactMap { record -> String? in
                let normalizedLinkBuildingId = record.buildingId
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                    .lowercased()
                guard buildingIdentifiers.contains(normalizedLinkBuildingId) else { return nil }
                linkCacheIdsToDelete.insert(record.id)
                return record.addressId.lowercased()
            })

            let addressRecords = try CachedAddressRecord
                .filter(Column("campaign_id") == campaignId)
                .fetchAll(db)

            var addressCacheIdsToDelete = Set<String>()
            var deletedAddressIds = linkedAddressIds

            for record in addressRecords {
                let normalizedAddressBuildingId = record.buildingId?
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                    .lowercased()
                let normalizedAddressId = record.id
                    .split(separator: ":", maxSplits: 1)
                    .last
                    .map(String.init)?
                    .lowercased()

                let shouldDelete = (normalizedAddressBuildingId.map { buildingIdentifiers.contains($0) } ?? false)
                    || (normalizedAddressId.map { linkedAddressIds.contains($0) } ?? false)

                guard shouldDelete else { continue }
                addressCacheIdsToDelete.insert(record.id)
                if let normalizedAddressId {
                    deletedAddressIds.insert(normalizedAddressId)
                }
            }

            if !matchedBuildingCacheIds.isEmpty {
                try CachedBuildingRecord
                    .filter(matchedBuildingCacheIds.contains(Column("id")))
                    .deleteAll(db)
            }

            if !buildingIdentifiers.isEmpty {
                try CachedBuildingAddressLinkRecord
                    .filter(linkCacheIdsToDelete.contains(Column("id")))
                    .deleteAll(db)
            }

            if !addressCacheIdsToDelete.isEmpty {
                try CachedAddressRecord
                    .filter(addressCacheIdsToDelete.contains(Column("id")))
                    .deleteAll(db)
            }

            if !deletedAddressIds.isEmpty {
                let statusCacheIdsToDelete = try CachedAddressStatusRecord
                    .filter(Column("campaign_id") == campaignId)
                    .fetchAll(db)
                    .compactMap { record -> String? in
                        guard let addressId = record.addressId?
                            .trimmingCharacters(in: .whitespacesAndNewlines)
                            .lowercased(),
                              deletedAddressIds.contains(addressId) else {
                            return nil
                        }
                        return record.id
                    }

                let metadataCacheIdsToDelete = try CachedAddressCaptureMetadataRecord
                    .filter(Column("campaign_id") == campaignId)
                    .fetchAll(db)
                    .compactMap { record -> String? in
                        let addressId = record.addressId
                            .trimmingCharacters(in: .whitespacesAndNewlines)
                            .lowercased()
                        return deletedAddressIds.contains(addressId) ? record.id : nil
                    }

                if !statusCacheIdsToDelete.isEmpty {
                    try CachedAddressStatusRecord
                        .filter(statusCacheIdsToDelete.contains(Column("id")))
                        .deleteAll(db)
                }

                if !metadataCacheIdsToDelete.isEmpty {
                    try CachedAddressCaptureMetadataRecord
                        .filter(metadataCacheIdsToDelete.contains(Column("id")))
                        .deleteAll(db)
                }
            }

            return OfflineDeletedBuildingSnapshot(
                buildingIdentifiers: Array(buildingIdentifiers),
                deletedAddressIds: Array(deletedAddressIds)
            )
        }) ?? OfflineDeletedBuildingSnapshot(buildingIdentifiers: [], deletedAddressIds: [])
    }

    func updateDownloadState(
        campaignId: String,
        status: String,
        progress: Double,
        startedAt: Date? = nil,
        completedAt: Date? = nil,
        errorMessage: String? = nil,
        lastSyncedAt: Date? = nil
    ) async {
        let record = CampaignDownloadRecord(
            campaignId: campaignId,
            status: status,
            progress: progress,
            startedAt: startedAt.map(OfflineDateCodec.string(from:)),
            completedAt: completedAt.map(OfflineDateCodec.string(from:)),
            errorMessage: errorMessage,
            lastSyncedAt: lastSyncedAt.map(OfflineDateCodec.string(from:))
        )
        try? await dbQueue.write { db in
            try record.save(db)
        }
    }

    func markCampaignLastSynced(campaignId: String, at date: Date = Date()) async {
        try? await dbQueue.write { db in
            try db.execute(
                sql: """
                INSERT INTO campaign_downloads (campaign_id, status, progress, last_synced_at)
                VALUES (?, COALESCE((SELECT status FROM campaign_downloads WHERE campaign_id = ?), 'ready'), COALESCE((SELECT progress FROM campaign_downloads WHERE campaign_id = ?), 1), ?)
                ON CONFLICT(campaign_id) DO UPDATE SET last_synced_at = excluded.last_synced_at
                """,
                arguments: [campaignId, campaignId, campaignId, OfflineDateCodec.string(from: date)]
            )
        }
    }

    func getDownloadState(campaignId: String) async -> CampaignDownloadState? {
        try? await dbQueue.read { db in
            guard let record = try CampaignDownloadRecord.fetchOne(db, key: campaignId) else { return nil }
            return CampaignDownloadState(
                campaignId: record.campaignId,
                status: record.status ?? "not_downloaded",
                progress: record.progress,
                startedAt: OfflineDateCodec.date(from: record.startedAt),
                completedAt: OfflineDateCodec.date(from: record.completedAt),
                errorMessage: record.errorMessage,
                lastSyncedAt: OfflineDateCodec.date(from: record.lastSyncedAt)
            )
        }
    }

    private func cacheScopedId(campaignId: String, entityId: String) -> String {
        "\(campaignId.lowercased()):\(entityId.lowercased())"
    }

    private static func cachedCampaign(
        campaignId: UUID,
        record: CachedCampaignRecord?,
        addressRecords: [CachedAddressRecord],
        cachedAddressCount: Int? = nil
    ) -> CampaignV2 {
        let payload = jsonObject(from: record?.payloadJSON)
        let addresses = campaignAddresses(from: addressRecords, campaignId: campaignId.uuidString)
        let createdAt = dateValue(payload["created_at"])
            ?? dateValue(payload["createdAt"])
            ?? OfflineDateCodec.date(from: record?.downloadedAt)
            ?? OfflineDateCodec.date(from: record?.updatedAt)
            ?? Date()
        let totalFlyers = intValue(payload["total_flyers"])
            ?? intValue(payload["totalFlyers"])
            ?? intValue(payload["address_count"])
            ?? cachedAddressCount
            ?? addresses.count

        return CampaignV2(
            id: campaignId,
            name: stringValue(payload["title"]) ?? stringValue(payload["name"]) ?? record?.name ?? "Campaign",
            type: (stringValue(payload["type"]).flatMap(CampaignType.init(dbValue:))
                ?? stringValue(payload["type"]).flatMap(CampaignType.init(rawValue:)))
                ?? .flyer,
            addressSource: stringValue(payload["address_source"]).flatMap(AddressSource.init(rawValue:))
                ?? stringValue(payload["addressSource"]).flatMap(AddressSource.init(rawValue:))
                ?? .closestHome,
            addresses: addresses,
            totalFlyers: totalFlyers,
            scans: intValue(payload["scans"]) ?? 0,
            conversions: intValue(payload["conversions"]) ?? 0,
            createdAt: createdAt,
            status: stringValue(payload["status"]).flatMap(CampaignStatus.init(rawValue:))
                ?? record?.mode.flatMap(CampaignStatus.init(rawValue:))
                ?? .draft,
            seedQuery: stringValue(payload["region"]) ?? stringValue(payload["seedQuery"]),
            dataConfidence: codableValue(CampaignDataConfidenceSummary.self, from: payload["data_confidence_summary"])
                ?? codableValue(CampaignDataConfidenceSummary.self, from: payload["dataConfidence"]),
            provisionStatus: stringValue(payload["provision_status"]).flatMap(CampaignProvisionStatus.init(rawValue:))
                ?? stringValue(payload["provisionStatus"]).flatMap(CampaignProvisionStatus.init(rawValue:)),
            provisionSource: stringValue(payload["provision_source"]).flatMap(CampaignProvisionSource.init(rawValue:))
                ?? stringValue(payload["provisionSource"]).flatMap(CampaignProvisionSource.init(rawValue:)),
            provisionPhase: stringValue(payload["provision_phase"]).flatMap(CampaignProvisionPhase.init(rawValue:))
                ?? stringValue(payload["provisionPhase"]).flatMap(CampaignProvisionPhase.init(rawValue:)),
            addressesReadyAt: dateValue(payload["addresses_ready_at"]) ?? dateValue(payload["addressesReadyAt"]),
            mapReadyAt: dateValue(payload["map_ready_at"]) ?? dateValue(payload["mapReadyAt"]),
            optimizedAt: dateValue(payload["optimized_at"]) ?? dateValue(payload["optimizedAt"]),
            hasParcels: boolValue(payload["has_parcels"]) ?? boolValue(payload["hasParcels"]),
            buildingLinkConfidence: doubleValue(payload["building_link_confidence"]) ?? doubleValue(payload["buildingLinkConfidence"]),
            mapMode: stringValue(payload["map_mode"]).flatMap(CampaignMapMode.init(rawValue:))
                ?? stringValue(payload["mapMode"]).flatMap(CampaignMapMode.init(rawValue:)),
            coverageScore: intValue(payload["coverage_score"]) ?? intValue(payload["coverageScore"]),
            dataQuality: stringValue(payload["data_quality"]).flatMap(CampaignDataQuality.init(rawValue:))
                ?? stringValue(payload["dataQuality"]).flatMap(CampaignDataQuality.init(rawValue:)),
            standardModeRecommended: boolValue(payload["standard_mode_recommended"]) ?? boolValue(payload["standardModeRecommended"]),
            dataQualityReason: stringValue(payload["data_quality_reason"]) ?? stringValue(payload["dataQualityReason"]),
            tags: stringValue(payload["tags"])
        )
    }

    private static func cachedAddressCounts(_ db: Database) throws -> [String: Int] {
        struct AddressCountRow: Decodable, FetchableRecord {
            let campaignId: String
            let addressCount: Int

            enum CodingKeys: String, CodingKey {
                case campaignId = "campaign_id"
                case addressCount = "address_count"
            }
        }

        let rows = try AddressCountRow.fetchAll(
            db,
            sql: """
            SELECT campaign_id, COUNT(*) AS address_count
            FROM cached_addresses
            GROUP BY campaign_id
            """
        )
        return Dictionary(uniqueKeysWithValues: rows.map { ($0.campaignId, $0.addressCount) })
    }

    private static func campaignPayloadJSON(from row: CampaignDBRow, totalFlyers: Int?) -> String? {
        guard
            let encoded = OfflineJSONCodec.encode(row),
            let data = encoded.data(using: .utf8),
            var payload = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else {
            return nil
        }

        if let totalFlyers {
            payload["total_flyers"] = totalFlyers
            payload["address_count"] = totalFlyers
        }

        guard JSONSerialization.isValidJSONObject(payload),
              let payloadData = try? JSONSerialization.data(withJSONObject: payload, options: [.sortedKeys]) else {
            return encoded
        }
        return String(data: payloadData, encoding: .utf8)
    }

    private static func campaignPayloadJSON(_ payloadJSON: String?, updatingStatus status: CampaignStatus) -> String? {
        guard
            let data = payloadJSON?.data(using: .utf8),
            var payload = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else {
            return payloadJSON
        }

        payload["status"] = status.rawValue

        guard JSONSerialization.isValidJSONObject(payload),
              let payloadData = try? JSONSerialization.data(withJSONObject: payload, options: [.sortedKeys]) else {
            return payloadJSON
        }
        return String(data: payloadData, encoding: .utf8)
    }

    private static func campaignAddresses(
        from records: [CachedAddressRecord],
        campaignId: String
    ) -> [CampaignAddress] {
        records.compactMap { record in
            guard let addressId = uuidValue(from: record, campaignId: campaignId) else { return nil }
            let feature = OfflineJSONCodec.decode(AddressFeature.self, from: record.payloadJSON)
            let coordinate = coordinateValue(from: record, feature: feature)
            let label = feature?.properties.formatted?.trimmingCharacters(in: .whitespacesAndNewlines)
                ?? record.address?.trimmingCharacters(in: .whitespacesAndNewlines)
                ?? "Address"

            return CampaignAddress(
                id: addressId,
                address: label.isEmpty ? "Address" : label,
                coordinate: coordinate
            )
        }
    }

    private static func addressRows(
        from records: [CachedAddressRecord],
        campaignId: String
    ) -> [CampaignAddressRow] {
        records.compactMap { record in
            guard let addressId = uuidValue(from: record, campaignId: campaignId) else { return nil }
            let feature = OfflineJSONCodec.decode(AddressFeature.self, from: record.payloadJSON)
            guard let coordinate = coordinateValue(from: record, feature: feature) else { return nil }
            let label = feature?.properties.formatted?.trimmingCharacters(in: .whitespacesAndNewlines)
                ?? record.address?.trimmingCharacters(in: .whitespacesAndNewlines)
                ?? "Address"

            return CampaignAddressRow(
                id: addressId,
                formatted: label.isEmpty ? "Address" : label,
                lat: coordinate.latitude,
                lon: coordinate.longitude
            )
        }
    }

    private static func uuidValue(from record: CachedAddressRecord, campaignId: String) -> UUID? {
        let feature = OfflineJSONCodec.decode(AddressFeature.self, from: record.payloadJSON)
        let scopedPrefix = "\(campaignId.lowercased()):"
        let unscopedRecordId = record.id.lowercased().hasPrefix(scopedPrefix)
            ? String(record.id.dropFirst(scopedPrefix.count))
            : record.id

        return [
            feature?.properties.id,
            feature?.id,
            unscopedRecordId
        ]
        .compactMap { $0 }
        .lazy
        .compactMap(UUID.init(uuidString:))
        .first
    }

    private static func record(
        _ record: CachedAddressRecord,
        campaignId: String,
        matchesAddressId normalizedAddressId: String
    ) -> Bool {
        let feature = OfflineJSONCodec.decode(AddressFeature.self, from: record.payloadJSON)
        let scopedPrefix = "\(campaignId.lowercased()):"
        let unscopedRecordId = record.id.lowercased().hasPrefix(scopedPrefix)
            ? String(record.id.dropFirst(scopedPrefix.count))
            : record.id

        let ids = [
            feature?.properties.id,
            feature?.id,
            unscopedRecordId
        ]
        .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }

        return ids.contains(normalizedAddressId)
    }

    private static func deleteAddressRows(
        _ db: Database,
        campaignId: String,
        normalizedAddressId: String
    ) throws {
        let campaignKeys = [campaignId, campaignId.lowercased(), campaignId.uppercased()]
        // Prefer the address ID over the GeoJSON feature ID, which may
        // identify different geometry in older downloads.
        try db.execute(sql: """
            DELETE FROM cached_addresses WHERE campaign_id IN (?, ?, ?) AND
                COALESCE(
                    CASE WHEN json_valid(payload_json) THEN
                        COALESCE(json_extract(payload_json, '$.properties.id'), json_extract(payload_json, '$.id'))
                    END,
                    CASE WHEN instr(id, ':') > 0 THEN substr(id, instr(id, ':') + 1) ELSE id END
                ) COLLATE NOCASE = ?
            """, arguments: StatementArguments(campaignKeys + [normalizedAddressId]))
        for table in [CachedBuildingAddressLinkRecord.databaseTableName, CachedAddressStatusRecord.databaseTableName,
                      CachedAddressCaptureMetadataRecord.databaseTableName] {
            try db.execute(sql: "DELETE FROM \(table) WHERE campaign_id IN (?, ?, ?) AND address_id COLLATE NOCASE = ?",
                           arguments: StatementArguments(campaignKeys + [normalizedAddressId]))
        }
    }

    private static func coordinateValue(
        from record: CachedAddressRecord,
        feature: AddressFeature?
    ) -> CLLocationCoordinate2D? {
        if let latitude = record.latitude,
           let longitude = record.longitude {
            let coordinate = CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
            return CLLocationCoordinate2DIsValid(coordinate) ? coordinate : nil
        }

        if let point = feature?.geometry.asPoint,
           point.count >= 2 {
            let coordinate = CLLocationCoordinate2D(latitude: point[1], longitude: point[0])
            return CLLocationCoordinate2DIsValid(coordinate) ? coordinate : nil
        }

        return nil
    }

    private static func jsonObject(from string: String?) -> [String: Any] {
        guard let string,
              let data = string.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return [:]
        }
        return object
    }

    private static func isQuickStartCampaign(payloadJSON: String?) -> Bool {
        let payload = jsonObject(from: payloadJSON)
        return (stringValue(payload["tags"]) ?? "")
            .lowercased()
            .contains("quick_start")
    }

    private static func codableValue<T: Decodable>(_ type: T.Type, from value: Any?) -> T? {
        guard let value,
              JSONSerialization.isValidJSONObject(value),
              let data = try? JSONSerialization.data(withJSONObject: value) else {
            return nil
        }
        return try? JSONDecoder.supabaseDates.decode(type, from: data)
    }

    private static func stringValue(_ value: Any?) -> String? {
        switch value {
        case let value as String:
            return value
        case let value as NSNumber:
            return value.stringValue
        default:
            return nil
        }
    }

    private static func intValue(_ value: Any?) -> Int? {
        switch value {
        case let value as Int:
            return value
        case let value as NSNumber:
            return value.intValue
        case let value as String:
            return Int(value)
        default:
            return nil
        }
    }

    private static func doubleValue(_ value: Any?) -> Double? {
        switch value {
        case let value as Double:
            return value
        case let value as NSNumber:
            return value.doubleValue
        case let value as String:
            return Double(value)
        default:
            return nil
        }
    }

    private static func boolValue(_ value: Any?) -> Bool? {
        switch value {
        case let value as Bool:
            return value
        case let value as NSNumber:
            return value.boolValue
        case let value as String:
            return Bool(value)
        default:
            return nil
        }
    }

    private static func dateValue(_ value: Any?) -> Date? {
        if let value = value as? String {
            return OfflineDateCodec.date(from: value) ?? ISO8601DateFormatter().date(from: value)
        }
        return nil
    }

    private static func pointGeometry(for coordinate: CLLocationCoordinate2D) -> MapFeatureGeoJSONGeometry? {
        mapFeatureGeometry(type: "Point", coordinates: [coordinate.longitude, coordinate.latitude])
    }

    private static func fallbackBuildingId(addressId: UUID) -> String {
        "fallback_\(addressId.uuidString.lowercased())"
    }

    private static func fallbackRectangleGeometry(
        center: CLLocationCoordinate2D,
        widthMeters: Double = 10,
        depthMeters: Double = 8
    ) -> MapFeatureGeoJSONGeometry? {
        guard CLLocationCoordinate2DIsValid(center) else { return nil }
        let metersPerDegreeLatitude = 111_320.0
        let latitudeRadians = center.latitude * .pi / 180
        let metersPerDegreeLongitude = max(1, metersPerDegreeLatitude * cos(latitudeRadians))
        let halfLatitude = (depthMeters / 2) / metersPerDegreeLatitude
        let halfLongitude = (widthMeters / 2) / metersPerDegreeLongitude
        let west = center.longitude - halfLongitude
        let east = center.longitude + halfLongitude
        let south = center.latitude - halfLatitude
        let north = center.latitude + halfLatitude
        let ring = [
            [west, south],
            [east, south],
            [east, north],
            [west, north],
            [west, south]
        ]
        return mapFeatureGeometry(type: "Polygon", coordinates: [ring])
    }

    private static func mapFeatureGeometry(type: String, coordinates: Any) -> MapFeatureGeoJSONGeometry? {
        let payload: [String: Any] = [
            "type": type,
            "coordinates": coordinates
        ]
        guard JSONSerialization.isValidJSONObject(payload),
              let data = try? JSONSerialization.data(withJSONObject: payload) else {
            return nil
        }
        return try? JSONDecoder().decode(MapFeatureGeoJSONGeometry.self, from: data)
    }
}

private extension Array {
    subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}
