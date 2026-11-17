import Foundation
import CoreLocation

/// Navigation payload for Support from campaign feedback (draft + same suggestions as Support UI).
struct CampaignSupportFeedbackRoute: Hashable {
    let draft: String
    let hiddenAttachmentPayload: String
}

@MainActor
enum CampaignFeedbackDiagnostics {
    // MARK: - Campaign feedback diagnostics (Support)

    static func build(
        campaign: CampaignV2,
        leadsCount: Int,
        activitySessionsCount: Int
    ) async -> CampaignSupportFeedbackRoute {
        let territoryRing = await CampaignsAPI.shared.fetchTerritoryBoundary(campaignId: campaign.id)
        var coords: [CLLocationCoordinate2D] = []
        for address in campaign.addresses {
            if let c = address.coordinate {
                coords.append(c)
            }
        }
        if let ring = territoryRing {
            coords.append(contentsOf: ring)
        }

        let bboxLine: String
        if coords.isEmpty {
            bboxLine = "bbox: (no coordinates from addresses or territory)"
        } else {
            let lats = coords.map(\.latitude)
            let lons = coords.map(\.longitude)
            let minLat = lats.min() ?? 0
            let maxLat = lats.max() ?? 0
            let minLon = lons.min() ?? 0
            let maxLon = lons.max() ?? 0
            bboxLine = String(
                format: "bbox: minLat=%.6f, maxLat=%.6f, minLon=%.6f, maxLon=%.6f",
                minLat, maxLat, minLon, maxLon
            )
        }

        let polygonCount = territoryRing?.count ?? 0
        let polygonPreview: String
        if let ring = territoryRing, !ring.isEmpty {
            let sample = ring.prefix(3).map { p in
                String(format: "[%.6f,%.6f]", p.longitude, p.latitude)
            }
            polygonPreview = sample.joined(separator: ", ")
        } else {
            polygonPreview = "(none)"
        }

        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime]

        let workspaceId = await MainActor.run { WorkspaceContext.shared.workspaceId }
        let workspaceLine: String
        if let wid = workspaceId {
            workspaceLine = "workspaceId: \(wid.uuidString)"
        } else {
            workspaceLine = "workspaceId: (none)"
        }

        let seedLine: String
        if let seed = campaign.seedQuery?.trimmingCharacters(in: .whitespacesAndNewlines), !seed.isEmpty {
            seedLine = "seedQuery: \(seed)"
        } else {
            seedLine = "seedQuery: (none)"
        }

        let visibleDraft = """
        I found a campaign data issue.
        Diagnostics are attached for support review.

        What happened?
        """

        let attachmentPayload = """
        --- Campaign ---
        \(workspaceLine)
        campaignId: \(campaign.id.uuidString)
        name: \(campaign.name)
        type: \(campaign.type.dbValue)
        addressSource: \(campaign.addressSource.rawValue)
        createdAt: \(iso.string(from: campaign.createdAt))
        status: \(campaign.status.rawValue)
        progressPct: \(campaign.progressPct)

        --- Counts ---
        addressesCount: \(campaign.addresses.count)
        leadsCount: \(leadsCount)
        activitySessionsCount: \(activitySessionsCount)
        scans: \(campaign.scans)
        conversions: \(campaign.conversions)
        totalFlyers: \(campaign.totalFlyers)

        --- D (diagnostics) ---
        \(seedLine)
        \(bboxLine)
        territory_polygon_point_count: \(polygonCount)
        territory_polygon_preview_lng_lat: \(polygonPreview)
        """

        return CampaignSupportFeedbackRoute(
            draft: visibleDraft,
            hiddenAttachmentPayload: attachmentPayload
        )
    }
}
