import Combine
import CoreLocation
import Foundation

/// Owns campaign detail data. Sheet selection and navigation remain in the view.
@MainActor
final class CampaignDetailModel: ObservableObject {
    let campaignID: UUID
    private let dependencies: CampaignDetailDependencies
    @Published private(set) var mapCenter: CLLocationCoordinate2D?
    @Published private(set) var territoryBoundary: [CLLocationCoordinate2D] = []
    @Published private(set) var addressStatuses: [String: AddressStatus] = [:]
    @Published private(set) var campaignHomeCount: Int?
    @Published private(set) var addressStatusesLoaded = false
    var campaignLeadsCount: Int { campaignLeads.count }
    @Published private(set) var campaignLeads: [FieldLead] = []
    @Published private(set) var leadsLoaded = false
    @Published private(set) var campaignActivities: [SessionRecord] = []
    var activityCount: Int { campaignActivities.count }
    @Published private(set) var activitiesLoaded = false
    @Published private(set) var activityDataVerified = false

    init(campaignID: UUID, dependencies: CampaignDetailDependencies? = nil) {
        self.campaignID = campaignID
        self.dependencies = dependencies ?? .live
    }

    func prepareMap(for campaign: CampaignV2) {
        territoryBoundary = []
        let coordinates = campaign.addresses
            .compactMap(\.coordinate)
            .filter(CLLocationCoordinate2DIsValid)

        guard !coordinates.isEmpty else {
            mapCenter = nil
            print("🗺️ [MAP] Campaign has no addresses; waiting for campaign map data")
            return
        }

        let latitude = coordinates.reduce(0) { $0 + $1.latitude } / Double(coordinates.count)
        let longitude = coordinates.reduce(0) { $0 + $1.longitude } / Double(coordinates.count)
        let center = CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
        mapCenter = center
        print(
            "🗺️ [MAP] Centering map on campaign address centroid: \(coordinates.count) coordinates at \(center)"
        )
    }

    func refreshTerritoryBoundary(for campaignId: UUID) async {
        let cachedBoundary = await dependencies.cachedBoundary(campaignId)
        let validCachedBoundary = cachedBoundary.filter(CLLocationCoordinate2DIsValid)
        if !validCachedBoundary.isEmpty {
            territoryBoundary = validCachedBoundary
        }

        guard dependencies.isOnline() else { return }
        guard let boundary = await dependencies.remoteBoundary(campaignId) else { return }
        let validBoundary = boundary.filter(CLLocationCoordinate2DIsValid)
        territoryBoundary = validBoundary
    }

    func refreshCampaignDetailData() async {
        async let statuses: Void = refreshAddressStatuses()
        async let count: Void = refreshCampaignHomeCount()
        guard dependencies.isOnline() else {
            _ = await (statuses, count)
            leadsLoaded = true
            activitiesLoaded = true
            activityDataVerified = false
            return
        }
        async let leads: Void = refreshCampaignLeads()
        async let activity: Void = refreshCampaignActivities()
        _ = await (statuses, count, leads, activity)
    }

    private func refreshAddressStatuses() async {
        do {
            let dict = try await dependencies.statuses(campaignID)
            addressStatuses = dict
            addressStatusesLoaded = true
        } catch {
            addressStatusesLoaded = false
            print("⚠️ [DETAIL] Failed to fetch address statuses: \(error)")
        }
    }

    private func refreshCampaignHomeCount() async {
        guard dependencies.isOnline() else { return }
        do {
            let count = try await dependencies.homeCount(campaignID)
            campaignHomeCount = count
        } catch {
            campaignHomeCount = nil
            print("⚠️ [DETAIL] Failed to fetch home count: \(error)")
        }
    }

    private func refreshCampaignLeads() async {
        guard dependencies.isOnline() else {
            leadsLoaded = true
            return
        }

        guard let userId = dependencies.userID() else {
            campaignLeads = []
            leadsLoaded = true
            return
        }

        do {
            let leads = try await dependencies.leads(userId, dependencies.workspaceID(), campaignID)
            campaignLeads = leads
            leadsLoaded = true
        } catch {
            leadsLoaded = true
        }
    }

    func refreshCampaignActivities() async {
        let cachedSessions = await dependencies.cachedSessions(campaignID)

        guard dependencies.isOnline() else {
            if !cachedSessions.isEmpty {
                campaignActivities = cachedSessions
            }
            activitiesLoaded = true
            activityDataVerified = false
            return
        }

        let userId = dependencies.userID()
        let workspaceId = dependencies.workspaceID()

        guard workspaceId != nil || userId != nil else {
            campaignActivities = cachedSessions
            activitiesLoaded = true
            activityDataVerified = false
            return
        }

        do {
            let sessions = try await dependencies.sessions(campaignID, userId, workspaceId)
            campaignActivities = sessions
            activitiesLoaded = true
            activityDataVerified = true
        } catch {
            if !cachedSessions.isEmpty {
                campaignActivities = cachedSessions
            }
            activitiesLoaded = true
            activityDataVerified = false
        }
    }

    /// Expansion retains its existing clear-on-failure policy; background refresh keeps prior leads.
    func loadLeadsIfNeeded() async {
        if !leadsLoaded && dependencies.isOnline(), let userId = dependencies.userID() {
            do {
                let leads = try await dependencies.leads(
                    userId, dependencies.workspaceID(), campaignID)
                campaignLeads = leads
                leadsLoaded = true
            } catch {
                campaignLeads = []
                leadsLoaded = true
            }
        } else if !leadsLoaded && !dependencies.isOnline() {
            leadsLoaded = true
        }
    }

    func updateLead(_ lead: FieldLead) {
        if let index = campaignLeads.firstIndex(where: { $0.id == lead.id }) {
            campaignLeads[index] = lead
        }
    }

    func updateStatus(addressID: UUID, status: AddressStatus) async throws {
        try await dependencies.updateStatus(addressID, campaignID, status)
        addressStatuses[addressID.uuidString] = status
    }
}
