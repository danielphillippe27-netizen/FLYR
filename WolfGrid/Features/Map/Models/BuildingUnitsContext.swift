import Foundation
import CoreLocation

struct BuildingUnitsContext {
    let id: String
    let address: String
    let buildingIdentifiers: [String]
    let coordinate: CLLocationCoordinate2D
    let existingUnits: Set<String>

    func cachedUnits(campaignId: String) async -> Set<String> {
        let features = await CampaignRepository.shared.cachedBuildingUnitFeatures(
            campaignId: campaignId, buildingIds: buildingIdentifiers)
        return Set(features.compactMap { BuildingUnitLabels.unit(in: $0.properties.formatted ?? "") })
    }
}
