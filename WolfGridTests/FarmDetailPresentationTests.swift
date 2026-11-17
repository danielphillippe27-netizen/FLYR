import Foundation
import Testing
@testable import WolfGrid

@MainActor
struct FarmDetailPresentationTests {
    @Test func leadListsPreferFarmRecordsAndKeepNewestFirst() {
        let model = FarmDetailViewModel(farmId: UUID())
        let sharedID = UUID(), recentID = UUID(), olderID = UUID()
        model.leads = [
            FarmLead(farmId: model.farmId, leadSource: .flyer, createdAt: Date(timeIntervalSince1970: 1)),
            FarmLead(id: sharedID, farmId: model.farmId, leadSource: .doorKnock, createdAt: Date(timeIntervalSince1970: 3))
        ]
        model.fieldLeads = [
            FieldLead(id: olderID, userId: UUID(), address: "Older", status: .interested, createdAt: Date(timeIntervalSince1970: 2)),
            FieldLead(id: sharedID, userId: UUID(), address: "Duplicate", status: .interested, createdAt: Date(timeIntervalSince1970: 10)),
            FieldLead(id: recentID, userId: UUID(), address: "Recent", status: .interested, createdAt: Date(timeIntervalSince1970: 4))
        ]
        #expect(model.sortedFarmLeads.first?.id == sharedID)
        #expect(model.uniqueFieldLeads.map(\.id) == [recentID, olderID])
        #expect(model.totalLeadCount == 4)
        #expect(model.fieldLeads.count == 3) // Presentation must not delete stored leads.
    }

    @Test func planSortingPreservesDateAndCreationOrder() {
        let model = FarmDetailViewModel(farmId: UUID())
        let date = Date(timeIntervalSince1970: 100)
        let first = FarmTouch(farmId: model.farmId, date: date, type: .flyer, title: "First", createdAt: date)
        let second = FarmTouch(farmId: model.farmId, date: date, type: .doorKnock, title: "Second", createdAt: date.addingTimeInterval(1))
        let completed = FarmTouch(farmId: model.farmId, date: date.addingTimeInterval(-1), type: .custom, title: "Done", completed: true)
        model.touches = [second, first, completed]
        #expect(model.planTouches.map(\.id) == [completed.id, first.id, second.id])
        #expect(model.startablePlanTouches.map(\.id) == [first.id, second.id])
        #expect(model.touches.map(\.id) == [second.id, first.id, completed.id])
    }

    @Test func campaignSelectionRejectsAmbiguityAndPrefersExplicitLink() {
        let model = FarmDetailViewModel(farmId: UUID())
        let first = UUID(), second = UUID(), linked = UUID()
        #expect(model.primaryCampaignIdForMap == nil)
        model.touches = [FarmTouch(farmId: model.farmId, date: Date(), type: .flyer, title: "One", campaignId: first)]
        #expect(model.primaryCampaignIdForMap == first)
        model.touches.append(FarmTouch(farmId: model.farmId, date: Date(), type: .doorKnock, title: "Two", campaignId: second))
        #expect(model.primaryCampaignIdForMap == nil)
        model.linkedCampaignId = linked
        #expect(model.primaryCampaignIdForMap == linked)
    }

    @Test func popByDisplayNamingRetainsModeAndTitleRules() {
        for title in ["Pop By", "Pop-by visit", "POPBY"] {
            let touch = FarmTouch(farmId: UUID(), date: Date(), type: .event, title: title)
            #expect(touch.displayTitleForFarm == "Pop-By")
        }
        let popBy = FarmTouch(farmId: UUID(), date: Date(), type: .custom, mode: "pop_by", title: "Delivery")
        #expect(popBy.displayTitleForFarm == "Pop-By")
        let ordinary = FarmTouch(farmId: UUID(), date: Date(), type: .doorKnock, title: "Neighbour introductions")
        #expect(ordinary.displayTitleForFarm == ordinary.effectiveDisplayTitle)
    }
}
