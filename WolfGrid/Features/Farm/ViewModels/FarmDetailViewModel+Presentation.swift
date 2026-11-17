import Foundation

extension FarmDetailViewModel {
    var planTouches: [FarmTouch] {
        touches
            .sorted(by: touchSort)
    }

    var startablePlanTouches: [FarmTouch] {
        touches
            .filter { !$0.completed }
            .sorted(by: touchSort)
    }

    var primaryCampaignIdForMap: UUID? {
        if let linkedCampaignId = linkedCampaignId { return linkedCampaignId }

        let touchCampaignIds = Set(touches.compactMap(\.campaignId))
        return touchCampaignIds.count == 1 ? touchCampaignIds.first : nil
    }

    private func touchSort(_ lhs: FarmTouch, _ rhs: FarmTouch) -> Bool {
        if lhs.date == rhs.date {
            return lhs.createdAt < rhs.createdAt
        }
        return lhs.date < rhs.date
    }

    var sortedFarmLeads: [FarmLead] {
        leads.sorted { $0.createdAt > $1.createdAt }
    }

    var uniqueFieldLeads: [FieldLead] {
        let farmLeadIDs = Set(leads.map(\.id))
        return fieldLeads.filter { !farmLeadIDs.contains($0.id) }
            .sorted { $0.createdAt > $1.createdAt }
    }
}
