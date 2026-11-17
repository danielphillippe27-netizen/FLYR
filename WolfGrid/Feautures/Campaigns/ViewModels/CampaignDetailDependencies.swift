import CoreLocation
import Foundation

/// The existing repositories and APIs used by the detail screen, replaceable in tests.
@MainActor
struct CampaignDetailDependencies {
    var isOnline: () -> Bool
    var userID: () -> UUID?
    var workspaceID: () -> UUID?
    var cachedBoundary: (UUID) async -> [CLLocationCoordinate2D]
    var remoteBoundary: (UUID) async -> [CLLocationCoordinate2D]?
    var statuses: (UUID) async throws -> [String: AddressStatus]
    var homeCount: (UUID) async throws -> Int
    var leads: (UUID, UUID?, UUID) async throws -> [FieldLead]
    var cachedSessions: (UUID) async -> [SessionRecord]
    var sessions: (UUID, UUID?, UUID?) async throws -> [SessionRecord]
    var updateStatus: (UUID, UUID, AddressStatus) async throws -> Void

    static var live: Self {
        Self(
            isOnline: { NetworkMonitor.shared.isOnline },
            userID: { AuthManager.shared.user?.id },
            workspaceID: { WorkspaceContext.shared.workspaceId },
            cachedBoundary: {
                await CampaignRepository.shared.getCampaignBoundaryCoordinates(
                    campaignId: $0.uuidString)
                    ?? []
            },
            remoteBoundary: { await CampaignsAPI.shared.fetchTerritoryBoundary(campaignId: $0) },
            statuses: { campaignID in
                let rows = try await VisitsAPI.shared.fetchStatuses(campaignId: campaignID)
                return Dictionary(
                    uniqueKeysWithValues: rows.map { ($0.key.uuidString, $0.value.status) })
            },
            homeCount: { try await FarmService.shared.campaignHomeCount(campaignId: $0) },
            leads: { userID, workspaceID, campaignID in
                try await FieldLeadsService.shared.fetchLeads(
                    userId: userID, workspaceId: workspaceID, campaignId: campaignID)
            },
            cachedSessions: {
                await SessionRepository.shared.fetchSessionsForCampaign(campaignId: $0, limit: 500)
            },
            sessions: { campaignID, userID, workspaceID in
                try await SessionsAPI.shared.fetchSessionsForCampaign(
                    campaignId: campaignID, userId: userID, workspaceId: workspaceID, limit: 500)
            },
            updateStatus: { addressID, campaignID, status in
                try await VisitsAPI.shared.updateStatus(
                    addressId: addressID, campaignId: campaignID, status: status, notes: nil)
            }
        )
    }
}
