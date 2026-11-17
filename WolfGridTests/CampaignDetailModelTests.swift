import CoreLocation
import Foundation
import Testing
@testable import WolfGrid

@MainActor
struct CampaignDetailModelTests {
    private enum Failure: Error { case unavailable }

    private func dependencies() -> CampaignDetailDependencies {
        CampaignDetailDependencies(
            isOnline: { true }, userID: { UUID() }, workspaceID: { nil },
            cachedBoundary: { _ in [] }, remoteBoundary: { _ in nil },
            statuses: { _ in [:] }, homeCount: { _ in 0 },
            leads: { _, _, _ in [] }, cachedSessions: { _ in [] },
            sessions: { _, _, _ in [] }, updateStatus: { _, _, _ in }
        )
    }

    private func session() throws -> SessionRecord {
        let data = try JSONSerialization.data(withJSONObject: [
            "id": UUID().uuidString, "user_id": UUID().uuidString,
            "start_time": 0, "doors_hit": 3
        ])
        return try JSONDecoder().decode(SessionRecord.self, from: data)
    }

    @Test func offlineRefreshReadsStatusesWithoutRemoteRequests() async {
        let campaignID = UUID()
        var deps = dependencies()
        deps.isOnline = { false }
        deps.statuses = { id in
            #expect(id == campaignID)
            return ["home": .talked]
        }
        deps.homeCount = { _ in Issue.record("Offline home-count request"); return 0 }
        deps.leads = { _, _, _ in Issue.record("Offline leads request"); return [] }
        deps.sessions = { _, _, _ in Issue.record("Offline activity request"); return [] }
        let model = CampaignDetailModel(campaignID: campaignID, dependencies: deps)
        await model.refreshCampaignDetailData()
        #expect(model.addressStatuses["home"] == .talked)
        #expect(model.addressStatusesLoaded)
        #expect(model.campaignHomeCount == nil)
        #expect(model.leadsLoaded && model.activitiesLoaded)
        #expect(!model.activityDataVerified)
    }

    @Test func failedRefreshRetainsStatusesButInvalidatesProgressEvidence() async {
        var fails = false
        var deps = dependencies()
        deps.statuses = { _ in
            if fails { throw Failure.unavailable }
            return ["home": .delivered]
        }
        deps.homeCount = { _ in
            if fails { throw Failure.unavailable }
            return 12
        }
        let model = CampaignDetailModel(campaignID: UUID(), dependencies: deps)
        await model.refreshCampaignDetailData()
        #expect(model.campaignHomeCount == 12)
        fails = true
        await model.refreshCampaignDetailData()
        #expect(model.addressStatuses["home"] == .delivered)
        #expect(!model.addressStatusesLoaded)
        #expect(model.campaignHomeCount == nil)
    }

    @Test func offlineBoundaryUsesOnlyValidCachedCoordinates() async {
        var deps = dependencies()
        deps.isOnline = { false }
        deps.cachedBoundary = { _ in [
            CLLocationCoordinate2D(latitude: 43, longitude: -79),
            CLLocationCoordinate2D(latitude: 999, longitude: 999)
        ] }
        deps.remoteBoundary = { _ in Issue.record("Offline boundary request"); return nil }
        let id = UUID()
        let model = CampaignDetailModel(campaignID: id, dependencies: deps)
        await model.refreshTerritoryBoundary(for: id)
        #expect(model.territoryBoundary.count == 1)
        #expect(model.territoryBoundary.first?.latitude == 43)
    }

    @Test func missingRemoteBoundaryPreservesCachedBoundary() async {
        var deps = dependencies()
        deps.cachedBoundary = { _ in [CLLocationCoordinate2D(latitude: 43, longitude: -79)] }
        let id = UUID()
        let model = CampaignDetailModel(campaignID: id, dependencies: deps)
        await model.refreshTerritoryBoundary(for: id)
        #expect(model.territoryBoundary.first?.longitude == -79)
    }

    @Test func activityUsesRemoteThenCachedFallbackWithoutClaimingVerification() async throws {
        let cached = try session()
        let remote = try session()
        let campaignID = UUID(), userID = UUID(), workspaceID = UUID()
        var fails = false
        var deps = dependencies()
        deps.userID = { userID }
        deps.workspaceID = { workspaceID }
        deps.cachedSessions = { _ in [cached] }
        deps.sessions = { campaign, user, workspace in
            #expect(campaign == campaignID && user == userID && workspace == workspaceID)
            if fails { throw Failure.unavailable }
            return [remote]
        }
        let model = CampaignDetailModel(campaignID: campaignID, dependencies: deps)
        await model.refreshCampaignActivities()
        #expect(model.campaignActivities.first?.id == remote.id)
        #expect(model.activityDataVerified)
        fails = true
        await model.refreshCampaignActivities()
        #expect(model.campaignActivities.first?.id == cached.id)
        #expect(model.activityCount == 1 && model.activitiesLoaded)
        #expect(!model.activityDataVerified)
    }

    @Test func offlineActivityRetainsCacheWithoutRemoteFetch() async throws {
        let cached = try session()
        var deps = dependencies()
        deps.isOnline = { false }
        deps.cachedSessions = { _ in [cached] }
        deps.sessions = { _, _, _ in Issue.record("Offline session request"); return [] }
        let model = CampaignDetailModel(campaignID: UUID(), dependencies: deps)
        await model.refreshCampaignActivities()
        #expect(model.campaignActivities.first?.id == cached.id)
        #expect(model.activityCount == 1 && model.activitiesLoaded)
        #expect(!model.activityDataVerified)
    }

    @Test func missingIdentityUsesCacheWithoutRemoteFetch() async throws {
        let cached = try session()
        var deps = dependencies()
        deps.userID = { nil }
        deps.cachedSessions = { _ in [cached] }
        deps.sessions = { _, _, _ in Issue.record("Unauthenticated session request"); return [] }
        let model = CampaignDetailModel(campaignID: UUID(), dependencies: deps)
        await model.refreshCampaignActivities()
        #expect(model.campaignActivities.first?.id == cached.id)
        #expect(!model.activityDataVerified)
    }

    @Test func leadExpansionLoadsOnceAndEditsKeepCountConsistent() async {
        let lead = FieldLead(userId: UUID(), address: "1 Main St", status: .interested)
        var requests = 0
        var deps = dependencies()
        deps.leads = { _, _, _ in requests += 1; return [lead] }
        let model = CampaignDetailModel(campaignID: UUID(), dependencies: deps)
        await model.loadLeadsIfNeeded()
        await model.loadLeadsIfNeeded()
        #expect(requests == 1)
        var edited = lead
        edited.name = "Updated"
        model.updateLead(edited)
        #expect(model.campaignLeads.first?.name == "Updated")
        #expect(model.campaignLeadsCount == 1)
    }

    @Test func failedLeadRefreshKeepsExistingLeads() async {
        let lead = FieldLead(userId: UUID(), address: "1 Main St", status: .interested)
        var fails = false
        var deps = dependencies()
        deps.leads = { _, _, _ in
            if fails { throw Failure.unavailable }
            return [lead]
        }
        let model = CampaignDetailModel(campaignID: UUID(), dependencies: deps)
        await model.refreshCampaignDetailData()
        fails = true
        await model.refreshCampaignDetailData()
        #expect(model.campaignLeads.first?.id == lead.id)
        #expect(model.campaignLeadsCount == 1 && model.leadsLoaded)
    }

    @Test func statusChangesOnlyAfterSuccessfulPersistence() async throws {
        let campaignID = UUID(), addressID = UUID()
        var fails = true
        var deps = dependencies()
        deps.updateStatus = { address, campaign, status in
            #expect(address == addressID && campaign == campaignID && status == .talked)
            if fails { throw Failure.unavailable }
        }
        let model = CampaignDetailModel(campaignID: campaignID, dependencies: deps)
        do {
            try await model.updateStatus(addressID: addressID, status: .talked)
            Issue.record("Expected persistence failure")
        } catch {}
        #expect(model.addressStatuses.isEmpty)
        fails = false
        try await model.updateStatus(addressID: addressID, status: .talked)
        #expect(model.addressStatuses[addressID.uuidString] == .talked)
    }
}
