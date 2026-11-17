import XCTest
import CoreLocation
import GRDB
@testable import WolfGrid

@MainActor
final class ReverseGeocodedParcelLinkTests: XCTestCase {
    func testExplicitCurrentParcelDoesNotRetainAStaleSecondOwner() {
        let home = UUID()
        func parcel(_ id: String) -> ParcelFeature {
            ParcelFeature(id: id, geometry: .init(type: "Polygon", coordinates: .init(polygon: [[
                [-79,43],[-78.998,43],[-78.998,43.002],[-79,43.002],[-79,43]
            ]])), properties: .init(id: id, parcelId: id, externalId: nil, source: nil, areaSqm: nil, addressId: home.uuidString))
        }
        let pin = AddressFeature(id: home.uuidString,
            geometry: .init(type: "Point", coordinates: .init(point: [-78.999,43.001])),
            properties: .init(id: home.uuidString, parcelId: "current", campaignParcelId: "old", hasParcelLink: true))
        let links = SessionMapParcelLinkIndex.make(parcels: [parcel("current"), parcel("old")], addresses: [pin])
        XCTAssertEqual(links[home.uuidString.lowercased()], ["current"])
    }

    func testLegacyPinsMatchOnlyOneUnoccupiedContainingParcel() {
        let home = UUID(), other = UUID()
        func pin(_ id: UUID, x: Double) -> AddressFeature {
            AddressFeature(id: id.uuidString, geometry: .init(type: "Point", coordinates: .init(point: [x, 43.001])),
                properties: .init(id: id.uuidString, houseNumber: "12", streetName: "Main"))
        }
        let parcel = ParcelFeature(id: "lot", geometry: .init(type: "Polygon", coordinates: .init(polygon: [[
            [-79,43],[-78.998,43],[-78.998,43.002],[-79,43.002],[-79,43]
        ]])), properties: .init(id: "lot", parcelId: "lot", externalId: nil, source: nil, areaSqm: nil))
        let matched = SessionMapParcelLinkIndex.make(parcels: [parcel], addresses: [pin(home, x: -78.999)])
        XCTAssertEqual(matched[home.uuidString.lowercased()], ["lot"])
        let ambiguous = SessionMapParcelLinkIndex.make(parcels: [parcel], addresses: [pin(home, x: -78.999), pin(other, x: -78.9985)])
        XCTAssertTrue(ambiguous.isEmpty, "Two homes in one lot must not silently share a status/selection")
    }

    func testAddressCorrectionsKeepExactParcelLookupAvailable() {
        let state = CampaignMapEditState(features: [
            "address:home": .init(geometry: .init(type: "Point", coordinates: .init(point: [-78.8, 43.9])),
                                  buildingLinkSet: true, buildingId: "roof", parcelLinkSet: true, parcelId: "lot"),
            "building:old-roof": .init(hidden: true),
            "parcel:lot": .init(hidden: false)
        ])
        XCTAssertFalse(state.hasParcelGeometryChanges)
        XCTAssertTrue(state.applying([.init(.init(.parcel, "lot"), value: .init(hidden: true))]).hasParcelGeometryChanges)
        let moved = CampaignMapEditValue(geometry: .init(type: "Polygon", coordinates: .init(polygon: [
            [[0, 0], [1, 0], [1, 1], [0, 1], [0, 0]]
        ])))
        XCTAssertTrue(state.applying([.init(.init(.parcel, "lot"), value: moved)]).hasParcelGeometryChanges)
    }

    func testReverseGeocodedPinRetainsParcelAliasesAfterLocalReload() async throws {
        let queue = try DatabaseQueue()
        try OfflineMigrations.migrator().migrate(queue)
        let repository = CampaignRepository(dbQueue: queue)
        let campaign = UUID().uuidString, address = UUID()
        let coordinate = CLLocationCoordinate2D(latitude: 43.9, longitude: -78.8)
        for building in [nil, "roof"] as [String?] {
            let input = ManualAddressCreateInput(coordinate: coordinate, formatted: "12 Main Street",
                houseNumber: "12", streetName: "Main Street", locality: "Bowmanville", region: "ON",
                postalCode: nil, country: "CA", buildingId: building,
                addressProvenance: "mapbox_reverse_geocode", parcelId: "external-lot",
                campaignParcelId: "campaign-lot", hasParcelLink: true)
            try await repository.persistManualAddressLocally(campaignId: campaign, addressId: address, input: input)
            let feature = try await queue.read { db in
                let payload = try XCTUnwrap(String.fetchOne(db, sql: "SELECT payload_json FROM cached_addresses"))
                return try XCTUnwrap(OfflineJSONCodec.decode(AddressFeature.self, from: payload))
            }
            XCTAssertEqual(UUID(uuidString: feature.properties.id ?? ""), address)
            XCTAssertEqual(feature.properties.buildingGersId, building)
            XCTAssertEqual(feature.properties.hasParcelLink, true)
            let aliases = [feature.properties.parcelId, feature.properties.campaignParcelId].compactMap { $0 }
            let taps = MapLayerManager.parcelTapAddressIndex([address.uuidString: aliases])
            XCTAssertEqual(taps["external-lot"], [address])
            XCTAssertEqual(taps["campaign-lot"], [address], "Both parcel identities must reopen the saved field record")
        }
    }
}
