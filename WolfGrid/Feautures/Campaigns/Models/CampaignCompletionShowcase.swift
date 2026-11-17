import SwiftUI
import CoreLocation

enum CampaignCompletionShowcase {
    static func isJustSoldLivingCourt(_ campaignName: String) -> Bool {
        let normalized = campaignName
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        return normalized.contains("just sold") && normalized.contains("living court")
    }

    static func completedAddressStatuses(
        for campaign: CampaignV2,
        overlaidOn statuses: [String: AddressStatus]
    ) -> [String: AddressStatus] {
        guard isJustSoldLivingCourt(campaign.name), !campaign.addresses.isEmpty else {
            return statuses
        }

        var completedStatuses = statuses
        for address in campaign.addresses {
            let key = address.id.uuidString
            completedStatuses[key] = AddressStatus.preferredForDisplay(
                current: completedStatuses[key],
                incoming: .delivered
            )
        }
        return completedStatuses
    }

    static func completedAddressStatuses(
        addressIds: [UUID],
        overlaidOn statuses: [UUID: AddressStatus]
    ) -> [UUID: AddressStatus] {
        guard !addressIds.isEmpty else { return statuses }

        var completedStatuses = statuses
        for addressId in addressIds {
            completedStatuses[addressId] = AddressStatus.preferredForDisplay(
                current: completedStatuses[addressId],
                incoming: .delivered
            )
        }
        return completedStatuses
    }

    static func assortedMapAddressStatuses(
        addressIds: [UUID],
        overlaidOn statuses: [UUID: AddressStatus]
    ) -> [UUID: AddressStatus] {
        guard !addressIds.isEmpty else { return statuses }

        let sortedAddressIds = addressIds.sorted { $0.uuidString < $1.uuidString }
        let yellowIndexes = yellowHighlightIndexes(total: sortedAddressIds.count)
        var completedStatuses = statuses

        for (index, addressId) in sortedAddressIds.enumerated() {
            completedStatuses[addressId] = AddressStatus.preferredForDisplay(
                current: completedStatuses[addressId],
                incoming: assortedMapStatus(index: index, yellowIndexes: yellowIndexes)
            )
        }
        return completedStatuses
    }

    private static func assortedMapStatus(index: Int, yellowIndexes: Set<Int>) -> AddressStatus {
        if yellowIndexes.contains(index) {
            return .appointment
        }
        if index.isMultiple(of: 11) {
            return .noAnswer
        }
        if index.isMultiple(of: 5) {
            return .hotLead
        }
        return .delivered
    }

    private static func yellowHighlightIndexes(total: Int) -> Set<Int> {
        guard total > 0 else { return [] }
        if total == 1 { return [0] }
        return [
            max(0, min(total - 1, total / 3)),
            max(0, min(total - 1, (total * 2) / 3))
        ]
    }
}
