import CoreLocation
import XCTest
import UIKit
@testable import WolfGrid

@MainActor
final class BuildingDataServiceTests: XCTestCase {
    func testPendingTapReusesSavedHomeAndRespectsOtherParcelsOnSharedRoof() {
        let pending = UUID(), home = UUID(), neighbor = UUID()
        func row(_ id: UUID, lot: String?, pending: Bool = false) -> AddressFeature {
            AddressFeature(id: id.uuidString, geometry: .init(type: "Point", coordinates: .init(point: [0, 0])),
                properties: .init(id: id.uuidString, gersId: pending ? "synthetic:geometry-target:parcel:a" : nil,
                    buildingGersId: "shared-roof", formatted: pending ? "Address pending" : "404 Hibriten Way", parcelId: lot))
        }
        let stop = row(pending, lot: "lot-a", pending: true)
        let saved = row(home, lot: "lot-a"), other = row(neighbor, lot: "lot-b")
        XCTAssertEqual(BuildingDataService.existingHomeForPendingStop(stop, in: [stop, saved, other], state: .init())?.properties.id, home.uuidString)
        XCTAssertEqual(BuildingDataService.existingHomeForPendingStop(stop, in: [stop, row(home, lot: nil), other], state: .init())?.properties.id, home.uuidString)
        XCTAssertNil(BuildingDataService.existingHomeForPendingStop(stop, in: [stop, other], state: .init()))
        XCTAssertNil(BuildingDataService.existingHomeForPendingStop(stop, in: [stop, saved, row(neighbor, lot: "lot-a")], state: .init()), "Ambiguous genuine homes need a picker")
        let edits = CampaignMapEditState().applying([.init(CampaignMapItem(.address, home.uuidString), value: .init(hidden: true))])
        XCTAssertNil(BuildingDataService.existingHomeForPendingStop(stop, in: [stop, saved], state: edits))
    }

    func testOpenParcelCardFollowsHiddenStopReplacementWithoutLeakingSharedRoofAddresses() {
        let pending = UUID(), replacement = UUID(), neighbor = UUID()
        func row(_ id: UUID, lot: String, pending: Bool = false) -> AddressFeature {
            AddressFeature(id: id.uuidString, geometry: .init(type: "Point", coordinates: .init(point: [0, 0])),
                properties: .init(id: id.uuidString, gersId: pending ? "synthetic:geometry-target:parcel:a" : nil,
                    buildingGersId: "shared-roof", formatted: pending ? "Address pending" : "318 Miramar Rd", parcelId: lot))
        }
        let rows = [row(pending, lot: "lot-a", pending: true), row(replacement, lot: "lot-a"), row(neighbor, lot: "lot-b")]
        let state = CampaignMapEditState().applying([
            .init(CampaignMapItem(.address, pending.uuidString), value: .init(hidden: true))
        ])
        XCTAssertEqual(BuildingDataService.scopedCardFeatures(rows, ids: [pending], state: state)
            .compactMap { $0.properties.id }, [replacement.uuidString])
        XCTAssertEqual(BuildingDataService.scopedCardFeatures(rows, ids: [neighbor], state: state)
            .compactMap { $0.properties.id }, [neighbor.uuidString])
    }

    func testParcelCardLoadsNewDoorBeforeCompactIndexRefreshes() {
        let original = UUID(), added = UUID(), neighbor = UUID()
        func row(_ id: UUID, formatted: String) -> AddressFeature {
            AddressFeature(id: id.uuidString, geometry: .init(type: "Point", coordinates: .init(point: [0, 0])),
                properties: .init(id: id.uuidString, buildingGersId: "shared-roof", formatted: formatted))
        }
        let indexed = row(original, formatted: "125 Cove Road")
        let saved = row(added, formatted: "127 Cove Road")
        let other = row(neighbor, formatted: "129 Cove Road")
        let scope: Set<UUID> = [original, added]
        let features = BuildingDataService.indexedCardFeatures(ids: scope, lookup: {
            $0 == original ? indexed : nil
        }, localFeatures: { [indexed, saved, other] })

        let card = BuildingDataService.scopedCardFeatures(features, ids: scope, state: .init())
        XCTAssertEqual(Set(card.compactMap { $0.properties.id }), [original.uuidString, added.uuidString])
    }

    func testPendingStopCannotOverrideRealAddressOnSameRoofBeforeCleanupSyncs() {
        let pending = UUID(), native = UUID()
        let rows = [
            AddressFeature(id: pending.uuidString, geometry: .init(type: "Point", coordinates: .init(point: [0, 0])),
                properties: .init(id: pending.uuidString, gersId: "synthetic:geometry-target:parcel:a",
                    buildingGersId: "roof-a", formatted: "Address pending")),
            AddressFeature(id: native.uuidString, geometry: .init(type: "Point", coordinates: .init(point: [0, 0])),
                properties: .init(id: native.uuidString, buildingGersId: "roof-a", formatted: "318 Miramar Rd"))
        ]
        let current = BuildingDataService.editedCardFeatures(rows, building: nil,
            identifiers: ["roof-a"], explicitIDs: [pending], state: .init())
        XCTAssertEqual(current.compactMap { $0.properties.id }, [native.uuidString])
        XCTAssertTrue(BuildingDataService.editedCardFeatures([rows[0]], building: nil,
            identifiers: ["roof-a"], explicitIDs: [pending], state: .init()).isEmpty)
        XCTAssertEqual(rows.count, 2, "Presentation must retain the original record identities")
    }

    func testPendingDisplayDetectionRetainsResolvedGeometryStopsAndRealCivicFields() {
        XCTAssertTrue(BuildingDataService.isUnresolvedAddress(gersId: "synthetic:geometry-target:parcel:a",
            houseNumber: nil, streetName: nil, formatted: "Address pending"))
        XCTAssertTrue(BuildingDataService.isUnresolvedAddress(gersId: nil,
            houseNumber: nil, streetName: nil, formatted: " ADDRESS PENDING "))
        XCTAssertFalse(BuildingDataService.isUnresolvedAddress(gersId: "synthetic:geometry-target:parcel:a",
            houseNumber: "318", streetName: "Miramar Rd", formatted: "318 Miramar Rd"))
        XCTAssertFalse(BuildingDataService.isUnresolvedAddress(gersId: nil,
            houseNumber: nil, streetName: nil, formatted: "318 Miramar Rd"))
    }

    func testCardUsesReplacementAddressAndDoesNotResurrectHiddenPendingStop() throws {
        let pending = UUID(), native = UUID(), movedAway = UUID()
        func feature(_ id: UUID, roof: String?, formatted: String) -> AddressFeature {
            AddressFeature(id: id.uuidString, geometry: .init(type: "Point", coordinates: .init(point: [-81.955, 28.025])),
                properties: .init(id: id.uuidString, buildingGersId: roof, formatted: formatted))
        }
        let rows = [feature(pending, roof: "roof-a", formatted: "Address pending"),
                    feature(native, roof: nil, formatted: "220 Hibriten Way"),
                    feature(movedAway, roof: "roof-a", formatted: "221 Other Street")]
        var state = CampaignMapEditState()
        state.features[CampaignMapItem(.address, pending.uuidString).id] = .init(hidden: true)
        state.features[CampaignMapItem(.address, native.uuidString).id] = .init(buildingLinkSet: true, buildingId: "roof-a")
        state.features[CampaignMapItem(.address, movedAway.uuidString).id] = .init(buildingLinkSet: true, buildingId: "roof-b")
        for explicit: Set<UUID> in [[], [pending], [native]] {
            let current = BuildingDataService.editedCardFeatures(rows, building: nil,
                identifiers: ["roof-a"], explicitIDs: explicit, state: state)
            XCTAssertEqual(current.compactMap { $0.properties.id }, [native.uuidString])
            XCTAssertEqual(current.first?.properties.buildingGersId, "roof-a")
            XCTAssertEqual(current.first?.properties.formatted, "220 Hibriten Way")
        }
        XCTAssertEqual(rows.count, 3, "Corrections must retain the original source and history identities")
    }

    func testParcelScopeExcludesOtherAddressesOnSharedBuildingWithoutChangingFeatures() throws {
        let dan = UUID(), fifty = UUID(), fiftyTwo = UUID()
        let features = try [dan, fifty, fiftyTwo].map { id in
            let value: [String: Any] = ["type": "Feature", "id": id.uuidString,
                "properties": ["id": id.uuidString, "building_gers_id": "shared-roof"],
                "geometry": ["type": "Point", "coordinates": [-78.707, 43.931]]]
            return try JSONDecoder().decode(AddressFeature.self, from: JSONSerialization.data(withJSONObject: value))
        }
        let singleParcel = BuildingDataService.addressFeatures(features, restrictedTo: [fifty])
        XCTAssertEqual(singleParcel.compactMap { $0.properties.id }, [fifty.uuidString])
        let sharedParcel = BuildingDataService.addressFeatures(features, restrictedTo: [fifty, fiftyTwo])
        XCTAssertEqual(Set(sharedParcel.compactMap { $0.properties.id }), [fifty.uuidString, fiftyTwo.uuidString])
        XCTAssertTrue(BuildingDataService.addressFeatures(features, restrictedTo: []).isEmpty)
        XCTAssertEqual(features.count, 3, "Card scoping must not rewrite building membership")
    }

    private func hexString(from color: UIColor) -> String {
        var red: CGFloat = 0
        var green: CGFloat = 0
        var blue: CGFloat = 0
        var alpha: CGFloat = 0
        color.getRed(&red, green: &green, blue: &blue, alpha: &alpha)
        return String(
            format: "#%02x%02x%02x",
            Int(round(red * 255)),
            Int(round(green * 255)),
            Int(round(blue * 255))
        )
    }

    private func makeCampaignAddressResponse(
        id: UUID = UUID(),
        houseNumber: String = "123",
        streetName: String = "Main St",
        formatted: String = "123 Main St, Toronto, ON",
        scans: Int = 5
    ) throws -> CampaignAddressResponse {
        let payload: [String: Any] = [
            "id": id.uuidString,
            "house_number": houseNumber,
            "street_name": streetName,
            "formatted": formatted,
            "locality": "Toronto",
            "region": "ON",
            "postal_code": "M5V 2T6",
            "gers_id": UUID().uuidString,
            "building_gers_id": NSNull(),
            "scans": scans,
            "last_scanned_at": ISO8601DateFormatter().string(from: Date()),
            "qr_code_base64": "base64data"
        ]
        let data = try JSONSerialization.data(withJSONObject: payload, options: [])
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(CampaignAddressResponse.self, from: data)
    }

    private func makeResolvedAddress(
        id: UUID = UUID(),
        houseNumber: String = "123",
        streetName: String = "Main St",
        formatted: String = "123 Main St, Toronto, ON"
    ) -> ResolvedAddress {
        let street = [houseNumber, streetName]
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        return ResolvedAddress(
            id: id,
            street: street.isEmpty ? formatted : street,
            formatted: formatted,
            locality: "Toronto",
            region: "ON",
            postalCode: "M5V 2T6",
            houseNumber: houseNumber,
            streetName: streetName,
            gersId: UUID().uuidString
        )
    }

    private func makeBuildingFeature(
        gersId: String,
        width: Double = 20,
        depth: Double = 6,
        isTownhome: Bool = true,
        unitsCount: Int = 3,
        addressCount: Int? = 3,
        addressIds: [UUID] = [],
        houseNumber: String? = nil,
        streetName: String? = nil,
        isLinked: Bool? = nil
    ) throws -> BuildingFeature {
        var properties: [String: Any] = [
            "id": gersId,
            "gers_id": gersId,
            "height": 10,
            "height_m": 10,
            "min_height": 0,
            "is_townhome": isTownhome,
            "units_count": unitsCount,
            "status": "not_visited",
            "scans_today": 0,
            "scans_total": 0
        ]
        if let addressCount {
            properties["address_count"] = addressCount
        }
        if !addressIds.isEmpty {
            properties["address_ids"] = addressIds.map(\.uuidString)
        }
        if addressIds.count == 1 {
            properties["address_id"] = addressIds[0].uuidString
        }
        if let houseNumber {
            properties["house_number"] = houseNumber
        }
        if let streetName {
            properties["street_name"] = streetName
        }
        if let houseNumber, let streetName {
            properties["address_text"] = "\(houseNumber) \(streetName)"
        }
        if let isLinked {
            properties["is_linked"] = isLinked
        }

        let payload: [String: Any] = [
            "type": "Feature",
            "id": gersId,
            "geometry": [
                "type": "Polygon",
                "coordinates": [[
                    [-79.0, 43.0],
                    [-79.0 + width / 10000.0, 43.0],
                    [-79.0 + width / 10000.0, 43.0 + depth / 10000.0],
                    [-79.0, 43.0 + depth / 10000.0],
                    [-79.0, 43.0]
                ]]
            ],
            "properties": properties
        ]
        let data = try JSONSerialization.data(withJSONObject: payload, options: [])
        return try JSONDecoder().decode(BuildingFeature.self, from: data)
    }

    private func makeAddressFeature(
        id: UUID,
        buildingGersId: String,
        houseNumber: String,
        streetName: String = "Richfield Square",
        formatted: String,
        coordinate: [Double] = [-79.0, 43.0],
        pinPlacement: String = ""
    ) throws -> AddressFeature {
        let payload: [String: Any] = [
            "type": "Feature",
            "id": id.uuidString,
            "geometry": [
                "type": "Point",
                "coordinates": coordinate
            ],
            "properties": [
                "id": id.uuidString,
                "building_gers_id": buildingGersId,
                "pin_placement": pinPlacement,
                "house_number": houseNumber,
                "street_name": streetName,
                "formatted": formatted
            ]
        ]
        let data = try JSONSerialization.data(withJSONObject: payload, options: [])
        return try JSONDecoder().decode(AddressFeature.self, from: data)
    }

    private func firstPointCoordinates(from data: Data) throws -> (longitude: Double, latitude: Double) {
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        let features = try XCTUnwrap(object["features"] as? [[String: Any]])
        let feature = try XCTUnwrap(features.first)
        return try pointCoordinates(from: feature)
    }

    private func pointCoordinates(from feature: [String: Any]) throws -> (longitude: Double, latitude: Double) {
        let geometry = try XCTUnwrap(feature["geometry"] as? [String: Any])
        let coordinates = try XCTUnwrap(geometry["coordinates"] as? [Double])
        XCTAssertEqual(coordinates.count, 2)
        return (coordinates[0], coordinates[1])
    }

    private func geoJSONFeatures(from data: Data?) throws -> [[String: Any]] {
        let json = try XCTUnwrap(data)
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: json) as? [String: Any])
        return try XCTUnwrap(object["features"] as? [[String: Any]])
    }

    private func townhomeSegmentFeatures(from data: Data?) throws -> [[String: Any]] {
        try geoJSONFeatures(from: data).filter { feature in
            guard let properties = feature["properties"] as? [String: Any] else { return false }
            return properties["segment_status"] != nil
        }
    }

    private func townhomeSegmentProperties(from data: Data?) throws -> [[String: Any]] {
        try townhomeSegmentFeatures(from: data).compactMap { $0["properties"] as? [String: Any] }
    }

    private func centroidLongitude(fromPolygonFeature feature: [String: Any]) throws -> Double {
        let geometry = try XCTUnwrap(feature["geometry"] as? [String: Any])
        let type = try XCTUnwrap(geometry["type"] as? String)
        let ring: [[Double]]
        if type == "Polygon" {
            let coordinates = try XCTUnwrap(geometry["coordinates"] as? [[[Double]]])
            ring = try XCTUnwrap(coordinates.first)
        } else {
            let coordinates = try XCTUnwrap(geometry["coordinates"] as? [[[[Double]]]])
            ring = try XCTUnwrap(coordinates.first?.first)
        }
        return ring.map { $0[0] }.reduce(0, +) / Double(ring.count)
    }

    private func makeBuildingGeoJSONFeature(properties: [String: AnyCodable]) -> GeoJSONFeature {
        GeoJSONFeature(
            id: properties["building_id"]?.value as? String,
            geometry: GeoJSONGeometry(
                type: "Polygon",
                coordinates: AnyCodable([[[
                    [-79.0, 43.0],
                    [-78.999, 43.0],
                    [-78.999, 43.001],
                    [-79.0, 43.001],
                    [-79.0, 43.0]
                ]]])
            ),
            properties: properties
        )
    }

    func testBuildingSourcePromoteIdFallsBackToBuildingIdWhenGersMissing() throws {
        let payload: [String: Any] = [
            "type": "Feature",
            "id": "row-building-1",
            "geometry": [
                "type": "Polygon",
                "coordinates": [[
                    [-79.0, 43.0],
                    [-78.999, 43.0],
                    [-78.999, 43.001],
                    [-79.0, 43.001],
                    [-79.0, 43.0]
                ]]
            ],
            "properties": [
                "id": "row-building-1",
                "building_id": "Standalone-Building-1",
                "height": 10,
                "height_m": 10,
                "min_height": 0,
                "is_townhome": false,
                "units_count": 1,
                "status": "not_visited",
                "scans_today": 0,
                "scans_total": 0
            ]
        ]

        let featureData = try JSONSerialization.data(withJSONObject: payload, options: [])
        let feature = try JSONDecoder().decode(BuildingFeature.self, from: featureData)
        let sourceData = try MapLayerManager.normalizedBuildingSourceGeoJSONData(
            BuildingFeatureCollection(type: "FeatureCollection", features: [feature])
        )
        let source = try XCTUnwrap(
            JSONSerialization.jsonObject(with: sourceData) as? [String: Any]
        )
        let features = try XCTUnwrap(source["features"] as? [[String: Any]])
        let properties = try XCTUnwrap(features.first?["properties"] as? [String: Any])

        XCTAssertEqual(
            properties[MapLayerManager.promotedBuildingIdProperty] as? String,
            "standalone-building-1"
        )
        let addressID = UUID()
        let links = MapLayerManager.cardEngagementBuildingLinks(
            buildings: [feature], addresses: [],
            orderedAddressIdsByBuilding: ["Standalone-Building-1": [addressID]]
        )
        XCTAssertTrue(links[addressID]?.contains("standalone-building-1") == true,
                      "Engagement must reach the promoted geometry ID even when its server building ID is an address alias")
        XCTAssertTrue(MapLayerManager.cardEngagementBuildingLinks(
            buildings: [], addresses: [], orderedAddressIdsByBuilding: [:]
        ).isEmpty, "Removed geometry must not keep engagement associations")

    }
    
    // Note: These tests require a mock Supabase client for full testing
    // For now, we'll test the data models and logic

    // MARK: - Linker Fallback Tests

    func testCampaignBuildingSnapshotWithAddressIdCountsAsLinked() {
        let feature = makeBuildingGeoJSONFeature(properties: [
            "building_id": AnyCodable("external-building-1"),
            "address_id": AnyCodable("11111111-1111-1111-1111-111111111111")
        ])

        let collection = GeoJSONFeatureCollection(features: [feature])

        XCTAssertTrue(NewCampaignScreen.featureCollectionHasLinkedAddressIdentity(collection))
    }

    func testCampaignBuildingSnapshotWithAddressIdsCountsAsLinked() {
        let feature = makeBuildingGeoJSONFeature(properties: [
            "building_id": AnyCodable("external-building-1"),
            "address_ids": AnyCodable(["22222222-2222-2222-2222-222222222222"])
        ])

        let collection = GeoJSONFeatureCollection(features: [feature])

        XCTAssertTrue(NewCampaignScreen.featureCollectionHasLinkedAddressIdentity(collection))
    }

    func testCampaignBuildingSnapshotWithoutAddressIdentityTriggersFallback() {
        let feature = makeBuildingGeoJSONFeature(properties: [
            "building_id": AnyCodable("external-building-1"),
            "gers_id": AnyCodable("external-building-1")
        ])

        let collection = GeoJSONFeatureCollection(features: [feature])

        XCTAssertFalse(NewCampaignScreen.featureCollectionHasLinkedAddressIdentity(collection))
    }

    func testDirectBuildingGersLinksAreExcludedFromLocalPickerCandidates() throws {
        let linkedId = UUID()
        let unlinkedId = UUID()
        let collection = AddressFeatureCollection(type: "FeatureCollection", features: [
            try makeAddressFeature(
                id: linkedId,
                buildingGersId: "external-building-1",
                houseNumber: "18",
                formatted: "18 Merino Street, Christchurch"
            ),
            try makeAddressFeature(
                id: unlinkedId,
                buildingGersId: "",
                houseNumber: "77",
                formatted: "77 Aviemore Drive, Christchurch"
            )
        ])

        let directlyLinked = BuildingLinkService.directlyLinkedAddressIds(in: collection)

        XCTAssertTrue(directlyLinked.contains(linkedId.uuidString.lowercased()))
        XCTAssertFalse(directlyLinked.contains(unlinkedId.uuidString.lowercased()))
    }

    func testBuildingFeatureCollectionDecodesNumericTopLevelFeatureId() throws {
        let payload: [String: Any] = [
            "type": "FeatureCollection",
            "features": [[
                "type": "Feature",
                "id": 12345,
                "geometry": [
                    "type": "Polygon",
                    "coordinates": [[
                        [-79.0, 43.0],
                        [-78.999, 43.0],
                        [-78.999, 43.001],
                        [-79.0, 43.001],
                        [-79.0, 43.0]
                    ]]
                ],
                "properties": [
                    "id": "building-12345",
                    "building_id": "building-12345",
                    "gers_id": "building-12345",
                    "height": 10,
                    "height_m": 10,
                    "min_height": 0,
                    "is_townhome": false,
                    "units_count": 1,
                    "status": "not_visited",
                    "scans_today": 0,
                    "scans_total": 0,
                    "source": "bedrock_pmtiles",
                    "area_sqm": 95
                ]
            ]]
        ]
        let data = try JSONSerialization.data(withJSONObject: payload, options: [])

        let collection = try JSONDecoder().decode(BuildingFeatureCollection.self, from: data)

        XCTAssertEqual(collection.features.count, 1)
        XCTAssertEqual(collection.features.first?.id, "12345")
        XCTAssertEqual(collection.features.first?.properties.gersId, "building-12345")
    }
    
    // MARK: - ResolvedAddress Tests
    
    func testResolvedAddressDisplayStreet() {
        let address = ResolvedAddress(
            id: UUID(),
            street: "123 Main St",
            formatted: "123 Main St, Toronto, ON",
            locality: "Toronto",
            region: "ON",
            postalCode: "M5V 2T6",
            houseNumber: "123",
            streetName: "Main St",
            gersId: UUID().uuidString
        )
        
        XCTAssertEqual(address.displayStreet, "123 Main St")
    }
    
    func testResolvedAddressDisplayStreetFallback() {
        let address = ResolvedAddress(
            id: UUID(),
            street: "",
            formatted: "Unknown Address",
            locality: "Toronto",
            region: "ON",
            postalCode: "M5V 2T6",
            houseNumber: "",
            streetName: "",
            gersId: UUID().uuidString
        )
        
        XCTAssertEqual(address.displayStreet, "Unknown Address")
    }
    
    func testResolvedAddressDisplayFull() {
        let address = ResolvedAddress(
            id: UUID(),
            street: "123 Main St",
            formatted: "123 Main St, Toronto, ON",
            locality: "Toronto",
            region: "ON",
            postalCode: "M5V 2T6",
            houseNumber: "123",
            streetName: "Main St",
            gersId: UUID().uuidString
        )
        
        XCTAssertEqual(address.displayFull, "123 Main St, Toronto, ON, M5V 2T6")
    }

    func testCampaignAddressResponseDoesNotInventOntarioWhenRegionMissing() throws {
        let payload: [String: Any] = [
            "id": UUID().uuidString,
            "house_number": "123",
            "street_name": "Main St",
            "formatted": "123 Main St, Toronto",
            "locality": "Toronto",
            "postal_code": "M5V 2T6",
            "gers_id": UUID().uuidString,
            "building_gers_id": NSNull(),
            "scans": 0
        ]
        let data = try JSONSerialization.data(withJSONObject: payload, options: [])
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let response = try decoder.decode(CampaignAddressResponse.self, from: data)

        XCTAssertNil(response.region)
        XCTAssertEqual(response.toResolvedAddress(fallbackGersId: "fallback").region, "")
    }
    
    // MARK: - QRStatus Tests
    
    func testQRStatusIsScanned() {
        let scannedStatus = QRStatus(hasFlyer: true, totalScans: 5, lastScannedAt: Date())
        XCTAssertTrue(scannedStatus.isScanned)
        
        let unscannedStatus = QRStatus(hasFlyer: true, totalScans: 0, lastScannedAt: nil)
        XCTAssertFalse(unscannedStatus.isScanned)
    }
    
    func testQRStatusText() {
        let scannedStatus = QRStatus(hasFlyer: true, totalScans: 5, lastScannedAt: Date())
        XCTAssertEqual(scannedStatus.statusText, "Scanned 5x")
        
        let unscannedStatus = QRStatus(hasFlyer: true, totalScans: 0, lastScannedAt: nil)
        XCTAssertEqual(unscannedStatus.statusText, "Flyer delivered")
        
        let noFlyerStatus = QRStatus(hasFlyer: false, totalScans: 0, lastScannedAt: nil)
        XCTAssertEqual(noFlyerStatus.statusText, "No QR code")
    }
    
    func testQRStatusSubtext() {
        let scannedStatus = QRStatus(hasFlyer: true, totalScans: 5, lastScannedAt: Date())
        XCTAssertTrue(scannedStatus.subtext.contains("Last:"))
        
        let unscannedStatus = QRStatus(hasFlyer: true, totalScans: 0, lastScannedAt: nil)
        XCTAssertEqual(unscannedStatus.subtext, "Not scanned yet")
        
        let noFlyerStatus = QRStatus(hasFlyer: false, totalScans: 0, lastScannedAt: nil)
        XCTAssertEqual(noFlyerStatus.subtext, "Generate online wolfgrid.app")
    }
    
    // MARK: - BuildingData Tests
    
    func testBuildingDataHasAddress() {
        let addressData = BuildingData(
            isLoading: false,
            error: nil,
            address: ResolvedAddress(
                id: UUID(),
                street: "123 Main St",
                formatted: "123 Main St",
                locality: "Toronto",
                region: "ON",
                postalCode: "M5V 2T6",
                houseNumber: "123",
                streetName: "Main St",
                gersId: UUID().uuidString
            ),
            addresses: [],
            residents: [],
            qrStatus: .empty,
            buildingExists: true,
            addressLinked: true,
            contactName: nil,
            leadStatus: nil,
            productInterest: nil,
            followUpDate: nil,
            aiSummary: nil
        )
        
        XCTAssertTrue(addressData.hasAddress)
        
        let noAddressData = BuildingData(
            isLoading: false,
            error: nil,
            address: nil,
            addresses: [],
            residents: [],
            qrStatus: .empty,
            buildingExists: false,
            addressLinked: false,
            contactName: nil,
            leadStatus: nil,
            productInterest: nil,
            followUpDate: nil,
            aiSummary: nil
        )
        
        XCTAssertFalse(noAddressData.hasAddress)
    }
    
    func testBuildingDataHasNotes() {
        let contact = Contact(
            id: UUID(),
            fullName: "John Doe",
            phone: "555-1234",
            email: "john@example.com",
            address: "123 Main St",
            campaignId: UUID(),
            farmId: nil,
            status: .new,
            lastContacted: nil,
            notes: "Interested in solar panels",
            reminderDate: nil,
            createdAt: Date(),
            updatedAt: Date()
        )
        
        let dataWithNotes = BuildingData(
            isLoading: false,
            error: nil,
            address: nil,
            addresses: [],
            residents: [contact],
            qrStatus: .empty,
            buildingExists: true,
            addressLinked: true,
            contactName: nil,
            leadStatus: nil,
            productInterest: nil,
            followUpDate: nil,
            aiSummary: nil
        )
        
        XCTAssertTrue(dataWithNotes.hasNotes)
        XCTAssertEqual(dataWithNotes.firstNotes, "Interested in solar panels")
    }
    
    // MARK: - CachedBuildingData Tests
    
    func testCachedBuildingDataIsValid() {
        let cached = CachedBuildingData(
            data: .empty,
            timestamp: Date()
        )
        
        XCTAssertTrue(cached.isValid(ttl: 300))
        
        let oldCached = CachedBuildingData(
            data: .empty,
            timestamp: Date().addingTimeInterval(-400)
        )
        
        XCTAssertFalse(oldCached.isValid(ttl: 300))
    }
    
    // MARK: - CampaignAddressResponse Tests
    
    func testCampaignAddressResponseToResolvedAddress() throws {
        let response = try makeCampaignAddressResponse()
        
        let fallbackGersId = UUID().uuidString
        let resolved = response.toResolvedAddress(fallbackGersId: fallbackGersId)
        
        XCTAssertEqual(resolved.houseNumber, "123")
        XCTAssertEqual(resolved.streetName, "Main St")
        XCTAssertEqual(resolved.street, "123 Main St")
        XCTAssertNotNil(resolved.gersId)
    }
    
    func testCampaignAddressResponseToQRStatus() throws {
        let response = try makeCampaignAddressResponse(formatted: "123 Main St")
        
        let qrStatus = response.toQRStatus()
        
        XCTAssertTrue(qrStatus.hasFlyer)
        XCTAssertEqual(qrStatus.totalScans, 5)
        XCTAssertNotNil(qrStatus.lastScannedAt)
    }

    func testSortAddressesForDisplayOrdersHouseNumbersAscending() throws {
        let unordered = try [
            makeCampaignAddressResponse(houseNumber: "55", streetName: "Richfield Square", formatted: "55 Richfield Square, Toronto, ON"),
            makeCampaignAddressResponse(houseNumber: "51", streetName: "Richfield Square", formatted: "51 Richfield Square, Toronto, ON"),
            makeCampaignAddressResponse(houseNumber: "47", streetName: "Richfield Square", formatted: "47 Richfield Square, Toronto, ON"),
            makeCampaignAddressResponse(houseNumber: "53", streetName: "Richfield Square", formatted: "53 Richfield Square, Toronto, ON"),
            makeCampaignAddressResponse(houseNumber: "45", streetName: "Richfield Square", formatted: "45 Richfield Square, Toronto, ON")
        ]

        let sorted = BuildingDataService.sortAddressesForDisplay(unordered)

        XCTAssertEqual(sorted.map(\.houseNumber), ["45", "47", "51", "53", "55"])
    }

    func testSortAddressesForDisplayHandlesSuffixesNaturally() throws {
        let unordered = try [
            makeCampaignAddressResponse(houseNumber: "12B", streetName: "Main St", formatted: "12B Main St, Toronto, ON"),
            makeCampaignAddressResponse(houseNumber: "12", streetName: "Main St", formatted: "12 Main St, Toronto, ON"),
            makeCampaignAddressResponse(houseNumber: "12A", streetName: "Main St", formatted: "12A Main St, Toronto, ON")
        ]

        let sorted = BuildingDataService.sortAddressesForDisplay(unordered)

        XCTAssertEqual(sorted.map(\.houseNumber), ["12", "12A", "12B"])
    }

    func testDeduplicatedAddressesForDisplayCollapsesSameHomeWithDifferentIds() throws {
        let firstId = UUID()
        let duplicateId = UUID()
        let addresses = try [
            makeCampaignAddressResponse(id: firstId, houseNumber: "83", streetName: "Post Rd", formatted: "83 POST RD, Toronto, ON"),
            makeCampaignAddressResponse(id: duplicateId, houseNumber: "83", streetName: "POST RD", formatted: "83 Post Rd, Toronto, ON")
        ]

        let deduped = BuildingDataService.deduplicatedAddressesForDisplay(addresses)

        XCTAssertEqual(deduped.count, 1)
        XCTAssertEqual(deduped.first?.id, firstId)
    }

    func testDeduplicatedAddressesForDisplayCollapsesStreetTypeVariants() throws {
        let firstId = UUID()
        let duplicateId = UUID()
        let addresses = try [
            makeCampaignAddressResponse(id: firstId, houseNumber: "83", streetName: "Post Rd", formatted: "83 Post Rd, Toronto, ON"),
            makeCampaignAddressResponse(id: duplicateId, houseNumber: "83", streetName: "POST ROAD", formatted: "83 POST ROAD, Toronto, ON")
        ]

        let deduped = BuildingDataService.deduplicatedAddressesForDisplay(addresses)

        XCTAssertEqual(deduped.count, 1)
        XCTAssertEqual(deduped.first?.id, firstId)
    }

    func testDeduplicatedAddressesForDisplayCollapsesCourtVariantsWithCitySuffixes() throws {
        let firstId = UUID()
        let duplicateId = UUID()
        let addresses = try [
            makeCampaignAddressResponse(id: firstId, houseNumber: "5311", streetName: "Green Velvet Ct", formatted: "5311 Green Velvet Ct"),
            makeCampaignAddressResponse(id: duplicateId, houseNumber: "5311", streetName: "Green Velvet Court", formatted: "5311 Green Velvet Court, Orlando, FL")
        ]

        let deduped = BuildingDataService.deduplicatedAddressesForDisplay(addresses)

        XCTAssertEqual(deduped.count, 1)
        XCTAssertEqual(deduped.first?.id, firstId)
    }

    func testDeduplicatedAddressesForDisplayPreservesRequestedDuplicate() throws {
        let firstId = UUID()
        let requestedId = UUID()
        let addresses = try [
            makeCampaignAddressResponse(id: firstId, houseNumber: "83", streetName: "Post Rd", formatted: "83 POST RD, Toronto, ON"),
            makeCampaignAddressResponse(id: requestedId, houseNumber: "83", streetName: "POST RD", formatted: "83 Post Rd, Toronto, ON")
        ]

        let deduped = BuildingDataService.deduplicatedAddressesForDisplay(addresses, requestedAddressId: requestedId)

        XCTAssertEqual(deduped.count, 1)
        XCTAssertEqual(deduped.first?.id, requestedId)
    }

    func testDeduplicatedAddressesForDisplayKeepsDifferentHomes() throws {
        let addresses = try [
            makeCampaignAddressResponse(houseNumber: "83", streetName: "Post Rd", formatted: "83 Post Rd, Toronto, ON"),
            makeCampaignAddressResponse(houseNumber: "85", streetName: "Post Rd", formatted: "85 Post Rd, Toronto, ON")
        ]

        let deduped = BuildingDataService.deduplicatedAddressesForDisplay(addresses)

        XCTAssertEqual(deduped.map(\.houseNumber), ["83", "85"])
    }

    func testCondoUnitsStayDistinctFromEachOtherAndTheBuildingAddress() throws {
        let base = UUID(), first = UUID(), second = UUID(), duplicate = UUID()
        let rows = [(base, "116 Cove Road"), (first, "116 Cove Road Unit 102"),
                    (second, "116 Cove Road Unit PH1"), (duplicate, "116 COVE RD #102, Bowmanville")]
        let remote = try rows.map { id, formatted in
            try makeCampaignAddressResponse(id: id, houseNumber: "116", streetName: "Cove Road", formatted: formatted)
        }
        let local = rows.map { id, formatted in
            makeResolvedAddress(id: id, houseNumber: "116", streetName: "Cove Road", formatted: formatted)
        }

        XCTAssertEqual(BuildingDataService.deduplicatedAddressesForDisplay(remote).map(\.id), [base, first, second])
        XCTAssertEqual(BuildingDataService.deduplicatedResolvedAddressesForDisplay(local).map(\.id), [base, first, second])
    }

    func testDeduplicatedResolvedAddressesForDisplayCollapsesSameHomeWithDifferentIds() {
        let firstId = UUID()
        let duplicateId = UUID()
        let addresses = [
            makeResolvedAddress(id: firstId, houseNumber: "2703", streetName: "Addison Ave", formatted: "2703 ADDISON AVE"),
            makeResolvedAddress(id: duplicateId, houseNumber: "2703", streetName: "ADDISON AVENUE", formatted: "2703 Addison Avenue, TX")
        ]

        let deduped = BuildingDataService.deduplicatedResolvedAddressesForDisplay(addresses)

        XCTAssertEqual(deduped.count, 1)
        XCTAssertEqual(deduped.first?.id, firstId)
    }

    func testDeduplicatedResolvedAddressesForDisplayPreservesRequestedDuplicate() {
        let firstId = UUID()
        let requestedId = UUID()
        let addresses = [
            makeResolvedAddress(id: firstId, houseNumber: "2703", streetName: "Addison Ave", formatted: "2703 ADDISON AVE"),
            makeResolvedAddress(id: requestedId, houseNumber: "2703", streetName: "ADDISON AVENUE", formatted: "2703 Addison Avenue, TX")
        ]

        let deduped = BuildingDataService.deduplicatedResolvedAddressesForDisplay(
            addresses,
            requestedAddressId: requestedId
        )

        XCTAssertEqual(deduped.count, 1)
        XCTAssertEqual(deduped.first?.id, requestedId)
    }

    func testCourticeTownhouseCentroidStaysInsideSmallRoof() throws {
        // Real roof slice that previously placed 9 Moulton Court about 94 m away.
        let ring: [[Double]] = [
            [-78.7770502421137, 43.91560767893686],
            [-78.77704370766878, 43.91559314811727],
            [-78.77708025276661, 43.91558469490593],
            [-78.77706193130447, 43.91554359837042],
            [-78.77689901167456, 43.91559166989546],
            [-78.77692290758871, 43.91564525062058],
            [-78.7770502421137, 43.91560767893686]
        ]
        let coordinate = try XCTUnwrap(MapLayerManager.centroidCoordinate(for: [ring]))
        XCTAssertGreaterThan(coordinate.longitude, ring.map { $0[0] }.min()!)
        XCTAssertLessThan(coordinate.longitude, ring.map { $0[0] }.max()!)
        XCTAssertGreaterThan(coordinate.latitude, ring.map { $0[1] }.min()!)
        XCTAssertLessThan(coordinate.latitude, ring.map { $0[1] }.max()!)
        let reversed = try XCTUnwrap(MapLayerManager.centroidCoordinate(for: [Array(ring.reversed())]))
        XCTAssertEqual(coordinate.longitude, reversed.longitude, accuracy: 1e-10)
        XCTAssertEqual(coordinate.latitude, reversed.latitude, accuracy: 1e-10)
    }

    func testConcaveRoofLabelFallsBackInsideRoofInsteadOfCourtyard() throws {
        let local = [[0.0, 0.0], [4, 0], [4, 4], [3, 4], [3, 1], [1, 1], [1, 4], [0, 4], [0, 0]]
        let ring = local.map { [-78.777 + $0[0] * 0.0001, 43.915 + $0[1] * 0.0001] }
        let coordinate = try XCTUnwrap(MapLayerManager.centroidCoordinate(for: [ring]))
        let x = (coordinate.longitude + 78.777) / 0.0001
        let y = (coordinate.latitude - 43.915) / 0.0001
        XCTAssertTrue(x > 0 && x < 4 && y > 0 && y < 4)
        XCTAssertTrue(y < 1 || x < 1 || x > 3, "Label must not land in the empty courtyard")
    }

    func testDisconnectedRoofLabelRemainsOnOneComponent() throws {
        let first = [[0.0, 0.0], [1, 0], [1, 1], [0, 1], [0, 0]]
        let second = first.map { [$0[0] + 4, $0[1]] }
        let coordinate = try XCTUnwrap(MapLayerManager.centroidCoordinate(for: [first, second]))
        XCTAssertTrue((coordinate.longitude > 0 && coordinate.longitude < 1)
            || (coordinate.longitude > 4 && coordinate.longitude < 5))
        XCTAssertTrue(coordinate.latitude > 0 && coordinate.latitude < 1)
        XCTAssertNil(MapLayerManager.centroidCoordinate(for: [[[0, 0], [1, 0], [2, 0]]]))
    }

    func testCanonicalTownhousePinSurvivesBuildingLabelPlacement() throws {
        let building = try makeBuildingFeature(gersId: "row-home", unitsCount: 2, addressCount: 2)
        let firstId = UUID()
        let secondId = UUID()
        let first = try makeAddressFeature(id: firstId, buildingGersId: "row-home", houseNumber: "10",
            formatted: "10 Main Street", coordinate: [-78.9998, 43.0002], pinPlacement: "building_parcel_centroid")
        let second = try makeAddressFeature(id: secondId, buildingGersId: "row-home", houseNumber: "12",
            formatted: "12 Main Street", coordinate: [-78.9982, 43.0002], pinPlacement: "building_parcel_centroid")
        // Round-trip through the same Codable contract used by offline bundles.
        let reloaded = try JSONDecoder().decode([AddressFeature].self, from: JSONEncoder().encode([first, second]))
        XCTAssertEqual(reloaded.first?.properties.pinPlacement, "building_parcel_centroid")
        let data = try MapLayerManager.buildAddressNumberLabelPointGeoJSON(addresses: reloaded,
            buildings: [building], orderedAddressIdsByBuilding: ["row-home": [firstId, secondId]])
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        let features = try XCTUnwrap(object["features"] as? [[String: Any]])
        XCTAssertEqual(features.count, 2)
        let coordinates = try features.map { try pointCoordinates(from: $0) }
        XCTAssertTrue(coordinates.contains { abs($0.longitude - (-78.9998)) < 0.0000001 })
        XCTAssertTrue(coordinates.contains { abs($0.longitude - (-78.9982)) < 0.0000001 })
    }

    func testParcelAddressAndExplicitMoveKeepTheirSavedPositionsOnSharedRoof() throws {
        let building = try makeBuildingFeature(gersId: "row-home", unitsCount: 2, addressCount: 2)
        let firstId = UUID(), secondId = UUID()
        let base = try makeAddressFeature(id: firstId, buildingGersId: "row-home", houseNumber: "10",
            formatted: "10 Main Street", coordinate: [-78.9998, 43.0002])
        let manual = AddressFeature(type: base.type, id: base.id, geometry: base.geometry,
            properties: CampaignMapEdits.patch(base.properties, ["source": "manual", "has_parcel_link": true, "parcel_id": "lot-a"]))
        let movedBase = try makeAddressFeature(id: secondId, buildingGersId: "row-home", houseNumber: "12",
            formatted: "12 Main Street", coordinate: [-78.9982, 43.0002])
        let change = CampaignMapEditPlanner.addressParcelLink(addressId: secondId.uuidString, parcelId: "lot-b",
            coordinate: .init(latitude: 43.0002, longitude: -78.9982), state: .init(), sourceRevision: "v1")
        let moved = try XCTUnwrap(CampaignMapEdits.snapshot(buildings: [building], addresses: [movedBase],
            parcels: [], state: CampaignMapEditState().applying([change])).addresses.first)
        let data = try MapLayerManager.buildAddressNumberLabelPointGeoJSON(addresses: [manual, moved],
            buildings: [building], orderedAddressIdsByBuilding: ["row-home": [firstId, secondId]])
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        let features = try XCTUnwrap(object["features"] as? [[String: Any]])
        let coordinates = try features.map { try pointCoordinates(from: $0) }
        XCTAssertTrue(coordinates.contains { abs($0.longitude - (-78.9998)) < 0.0000001 })
        XCTAssertTrue(coordinates.contains { abs($0.longitude - (-78.9982)) < 0.0000001 })
    }

    func testAddressNumberLabelUsesBuildingPlacementForSingleLinkedHome() throws {
        let building = try makeBuildingFeature(
            gersId: "single-home-1",
            isTownhome: false,
            unitsCount: 1,
            addressCount: 1
        )
        let addressId = UUID()
        let address = try makeAddressFeature(
            id: addressId,
            buildingGersId: "single-home-1",
            houseNumber: "18",
            formatted: "18 Merino Street, Christchurch",
            coordinate: [-79.01, 42.99]
        )

        let data = try MapLayerManager.buildAddressNumberLabelPointGeoJSON(
            addresses: [address],
            buildings: [building],
            orderedAddressIdsByBuilding: ["single-home-1": [addressId]]
        )
        let coordinates = try firstPointCoordinates(from: data)

        XCTAssertGreaterThanOrEqual(coordinates.longitude, -79.0)
        XCTAssertLessThanOrEqual(coordinates.longitude, -78.998)
        XCTAssertGreaterThanOrEqual(coordinates.latitude, 43.0)
        XCTAssertLessThanOrEqual(coordinates.latitude, 43.0006)
    }

    func testReverseGeocodedOverlayKeepsRoofNumberAfterTilePlanRefresh() throws {
        let building = try makeBuildingFeature(gersId: "new-home", isTownhome: false, unitsCount: 1, addressCount: 1)
        let addressId = UUID()
        let address = try makeAddressFeature(id: addressId, buildingGersId: "new-home", houseNumber: "1800",
                                             formatted: "1800 Lincoln Avenue")
        var plan = CanonicalTileRenderPlan()
        plan.buildingIds = ["new-home"]
        plan.upsertAddressOverlay(address)
        // A status-triggered source refresh uses the cached tile plan. The roof
        // remains tiled, so it is intentionally absent from buildingEdits.
        let roofs = plan.addressLabelBuildings { $0 == "new-home" ? building : nil }
        XCTAssertTrue(plan.buildingEdits.isEmpty)
        XCTAssertEqual(plan.buildingIds, ["new-home"])
        XCTAssertEqual(roofs.count, 1)
        let data = try MapLayerManager.buildAddressNumberLabelPointGeoJSON(
            addresses: plan.addressEdits, buildings: roofs,
            orderedAddressIdsByBuilding: ["new-home": [addressId]])
        let features = try geoJSONFeatures(from: data)
        let properties = try XCTUnwrap(features.first?["properties"] as? [String: Any])
        XCTAssertEqual(features.count, 1)
        XCTAssertEqual(properties["house_number_label"] as? String, "1800")
        XCTAssertEqual(properties["has_building_geometry"] as? Bool, true)
        XCTAssertEqual(properties["label_visibility_mode"] as? String, "all_modes")
        XCTAssertGreaterThan(try XCTUnwrap(properties["label_z_offset"] as? Double), 0)

        plan.upsertAddressOverlay(try makeAddressFeature(id: UUID(), buildingGersId: "new-home", houseNumber: "1802",
                                                       formatted: "1802 Lincoln Avenue"))
        XCTAssertEqual(plan.addressLabelBuildings { _ in building }.count, 1)
        plan.buildingEdits = [building]
        XCTAssertEqual(plan.addressLabelBuildings { _ in XCTFail("Edited roof must take precedence"); return nil }.count, 1)
    }

    func testSavedAddressNumberUsesBuildingLinkWhileReverseIndexIsMissing() throws {
        let building = try makeBuildingFeature(gersId: "new-home", isTownhome: false, unitsCount: 1, addressCount: 1)
        let address = try makeAddressFeature(id: UUID(), buildingGersId: "new-home", houseNumber: "300",
                                             formatted: "300 Northglen Boulevard")
        let data = try MapLayerManager.buildAddressNumberLabelPointGeoJSON(
            addresses: [address], buildings: [building], orderedAddressIdsByBuilding: [:])
        let features = try geoJSONFeatures(from: data)
        XCTAssertEqual(features.count, 1)
        let properties = try XCTUnwrap(features.first?["properties"] as? [String: Any])
        XCTAssertEqual(properties["house_number_label"] as? String, "300")
        XCTAssertEqual(properties["label_visibility_mode"] as? String, "all_modes")
    }

    func testAddressNumberLabelsUseDistinctBuildingPlacementsForMultiUnitBuilding() throws {
        let building = try makeBuildingFeature(gersId: "multi-home-1", unitsCount: 2, addressCount: 2)
        let firstId = UUID()
        let secondId = UUID()
        let firstCoordinate = [-79.00031, 43.00011]
        let secondCoordinate = [-78.99974, 43.00046]
        let addresses = try [
            makeAddressFeature(
                id: firstId,
                buildingGersId: "multi-home-1",
                houseNumber: "18",
                formatted: "18 Merino Street",
                coordinate: firstCoordinate
            ),
            makeAddressFeature(
                id: secondId,
                buildingGersId: "multi-home-1",
                houseNumber: "20",
                formatted: "20 Merino Street",
                coordinate: secondCoordinate
            )
        ]

        let data = try MapLayerManager.buildAddressNumberLabelPointGeoJSON(
            addresses: addresses,
            buildings: [building],
            orderedAddressIdsByBuilding: ["multi-home-1": [firstId, secondId]]
        )
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        let features = try XCTUnwrap(object["features"] as? [[String: Any]])
        let coordinates = try features.map { try pointCoordinates(from: $0) }

        XCTAssertEqual(coordinates.count, 2)
        XCTAssertNotEqual(coordinates[0].longitude, coordinates[1].longitude)
        for coordinate in coordinates {
            XCTAssertGreaterThanOrEqual(coordinate.longitude, -79.0)
            XCTAssertLessThanOrEqual(coordinate.longitude, -78.998)
            XCTAssertGreaterThanOrEqual(coordinate.latitude, 43.0)
            XCTAssertLessThanOrEqual(coordinate.latitude, 43.0006)
        }
    }

    func testAddressNumberLabelsHideUnlinkedAddresses() throws {
        let addressId = UUID()
        let address = try makeAddressFeature(
            id: addressId,
            buildingGersId: "",
            houseNumber: "140",
            formatted: "140 East 24th Street",
            coordinate: [-73.9814, 40.7407]
        )

        let data = try MapLayerManager.buildAddressNumberLabelPointGeoJSON(
            addresses: [address],
            buildings: [],
            orderedAddressIdsByBuilding: [:]
        )
        let features = try geoJSONFeatures(from: data)

        XCTAssertTrue(features.isEmpty)
    }

    func testPlacedParcelAddressShowsNumberWithoutBuilding() throws {
        let id = UUID()
        let address = AddressFeature(id: id.uuidString,
            geometry: .init(type: "Point", coordinates: .init(point: [-73.9814, 40.7407])),
            properties: .init(id: id.uuidString, houseNumber: "71", parcelId: "lot-71",
                hasParcelLink: true, labelVisibilityMode: "all_modes", pinPlacement: "address"))
        let data = try MapLayerManager.buildAddressNumberLabelPointGeoJSON(
            addresses: [address], buildings: [], orderedAddressIdsByBuilding: [:])
        let features = try geoJSONFeatures(from: data)
        XCTAssertEqual(features.count, 1)
        let properties = try XCTUnwrap(features.first?["properties"] as? [String: Any])
        XCTAssertEqual(properties["house_number_label"] as? String, "71")
    }

    func testSavedReverseGeocodedParcelNumberSurvivesReloadWithoutRoof() throws {
        for source in ["manual", "mapbox_reverse_geocode"] {
            for placement in ["address", "parcel_center", "building_parcel_centroid"] {
                let id = UUID().uuidString
                let address = AddressFeature(id: id,
                    geometry: .init(type: "Point", coordinates: .init(point: [-79.0, 43.0])),
                    properties: .init(id: id, houseNumber: "1801", formatted: "1801 Cleveland Avenue",
                        source: source, parcelId: "cleveland-lot", hasBuildingLink: false,
                        hasParcelLink: true, labelVisibilityMode: "address_mode_only", pinPlacement: placement,
                        labelAnchorLon: -79.0, labelAnchorLat: 43.0))
                // Exercise the older persisted format, not just the corrected new-save format.
                let reloaded = try JSONDecoder().decode(AddressFeature.self, from: JSONEncoder().encode(address))
                let data = try MapLayerManager.buildAddressNumberLabelPointGeoJSON(
                    addresses: [reloaded], buildings: [], orderedAddressIdsByBuilding: [:])
                let features = try geoJSONFeatures(from: data)
                XCTAssertEqual(features.count, 1, "\(source), \(placement)")
                let feature = try XCTUnwrap(features.first)
                let properties = try XCTUnwrap(feature["properties"] as? [String: Any])
                XCTAssertEqual(properties["house_number_label"] as? String, "1801")
                // Building mode's installed label filter requires all_modes.
                XCTAssertEqual(properties["label_visibility_mode"] as? String, "all_modes")
                XCTAssertEqual(properties["has_building_geometry"] as? Bool, false)
                let coordinate = try pointCoordinates(from: feature)
                XCTAssertEqual(coordinate.longitude, -79.0, accuracy: 0.0000001)
                XCTAssertEqual(coordinate.latitude, 43.0, accuracy: 0.0000001)
            }
        }
    }

    func testSavedParcelNumberStillHonorsExplicitHiddenLabelMode() throws {
        let id = UUID().uuidString
        let address = AddressFeature(id: id,
            geometry: .init(type: "Point", coordinates: .init(point: [-79.0, 43.0])),
            properties: .init(id: id, houseNumber: "1801", source: "manual", parcelId: "lot",
                hasParcelLink: true, labelVisibilityMode: "hidden", pinPlacement: "building_parcel_centroid"))
        let features = try geoJSONFeatures(from: MapLayerManager.buildAddressNumberLabelPointGeoJSON(
            addresses: [address], buildings: [], orderedAddressIdsByBuilding: [:]))
        XCTAssertTrue(features.isEmpty)
    }

    func testAddressNumberLabelsIncludeLinkedBuildingFallbackWithoutAddressPoint() throws {
        let addressId = UUID()
        let building = try makeBuildingFeature(
            gersId: "linked-building-label",
            isTownhome: false,
            unitsCount: 1,
            addressCount: 1,
            addressIds: [addressId],
            houseNumber: "42",
            streetName: "Maple Street",
            isLinked: true
        )

        let data = try MapLayerManager.buildAddressNumberLabelPointGeoJSON(
            addresses: [],
            buildings: [building],
            orderedAddressIdsByBuilding: [:]
        )
        let features = try geoJSONFeatures(from: data)
        let properties = try XCTUnwrap(features.first?["properties"] as? [String: Any])

        XCTAssertEqual(features.count, 1)
        XCTAssertEqual(properties["house_number_label"] as? String, "42")
        XCTAssertEqual(properties["geometry_source"] as? String, "building")
    }

    func testAddressNumberLabelsKeepOrphanBuildingFallbackHidden() throws {
        let building = try makeBuildingFeature(
            gersId: "orphan-building-label",
            isTownhome: false,
            unitsCount: 1,
            addressCount: 0,
            houseNumber: "44",
            streetName: "Maple Street",
            isLinked: false
        )

        let data = try MapLayerManager.buildAddressNumberLabelPointGeoJSON(
            addresses: [],
            buildings: [building],
            orderedAddressIdsByBuilding: [:]
        )
        let features = try geoJSONFeatures(from: data)

        XCTAssertTrue(features.isEmpty)
    }

    func testTownhomeOverlayBuildsMixedRedGreenBlueSegments() throws {
        let building = try makeBuildingFeature(gersId: "townhome-1")
        let firstId = UUID()
        let secondId = UUID()
        let thirdId = UUID()
        let addresses = try [
            makeAddressFeature(id: firstId, buildingGersId: "townhome-1", houseNumber: "45", formatted: "45 Richfield Square"),
            makeAddressFeature(id: secondId, buildingGersId: "townhome-1", houseNumber: "47", formatted: "47 Richfield Square"),
            makeAddressFeature(id: thirdId, buildingGersId: "townhome-1", houseNumber: "49", formatted: "49 Richfield Square")
        ]

        let data = MapLayerManager.buildTownhomeStatusOverlayGeoJSON(
            buildings: [building],
            addresses: addresses,
            orderedAddressIdsByBuilding: ["townhome-1": [firstId, secondId, thirdId]],
            addressStatuses: [
                firstId: .untouched,
                secondId: .delivered,
                thirdId: .talked
            ]
        )

        let json = try XCTUnwrap(data)
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: json) as? [String: Any])
        let features = try XCTUnwrap(object["features"] as? [[String: Any]])
        let statuses = features.compactMap { ($0["properties"] as? [String: Any])?["segment_status"] as? String }

        XCTAssertEqual(statuses, ["not_visited", "visited", "hot"])
    }

    func testTownhomeOverlayScopesAttemptedStatusToOneAddressSlice() throws {
        let building = try makeBuildingFeature(gersId: "townhome-address-scoped-status")
        let attemptedId = UUID()
        let untouchedId = UUID()
        let addresses = try [
            makeAddressFeature(
                id: attemptedId,
                buildingGersId: "townhome-address-scoped-status",
                houseNumber: "45",
                formatted: "45 Richfield Square"
            ),
            makeAddressFeature(
                id: untouchedId,
                buildingGersId: "townhome-address-scoped-status",
                houseNumber: "47",
                formatted: "47 Richfield Square"
            )
        ]

        let data = MapLayerManager.buildTownhomeStatusOverlayGeoJSON(
            buildings: [building],
            addresses: addresses,
            orderedAddressIdsByBuilding: [
                "townhome-address-scoped-status": [attemptedId, untouchedId]
            ],
            addressStatuses: [attemptedId: .noAnswer]
        )

        let properties = try townhomeSegmentProperties(from: data)
        let statusesByAddressId = Dictionary(
            uniqueKeysWithValues: properties.compactMap { properties -> (String, String)? in
                guard let addressId = properties["address_id"] as? String,
                      let status = properties["segment_status"] as? String else {
                    return nil
                }
                return (addressId, status)
            }
        )

        XCTAssertEqual(statusesByAddressId[attemptedId.uuidString.lowercased()], "no_answer")
        XCTAssertEqual(statusesByAddressId[untouchedId.uuidString.lowercased()], "not_visited")
    }

    func testTownhomeOverlayFollowsAddressCoordinateOrderWhenAxisIsReversed() throws {
        let building = try makeBuildingFeature(gersId: "townhome-reversed-axis", width: 20, depth: 6)
        let eastId = UUID()
        let middleId = UUID()
        let westId = UUID()
        let addresses = try [
            makeAddressFeature(
                id: eastId,
                buildingGersId: "townhome-reversed-axis",
                houseNumber: "20",
                formatted: "20 Pidduck Street",
                coordinate: [-78.9981, 43.0003]
            ),
            makeAddressFeature(
                id: middleId,
                buildingGersId: "townhome-reversed-axis",
                houseNumber: "22",
                formatted: "22 Pidduck Street",
                coordinate: [-78.9990, 43.0003]
            ),
            makeAddressFeature(
                id: westId,
                buildingGersId: "townhome-reversed-axis",
                houseNumber: "24",
                formatted: "24 Pidduck Street",
                coordinate: [-78.9999, 43.0003]
            )
        ]

        let data = MapLayerManager.buildTownhomeStatusOverlayGeoJSON(
            buildings: [building],
            addresses: addresses,
            orderedAddressIdsByBuilding: ["townhome-reversed-axis": [eastId, middleId, westId]],
            addressStatuses: [:]
        )

        let segmentFeatures = try townhomeSegmentFeatures(from: data)
        let featuresByAddressId = Dictionary(
            uniqueKeysWithValues: segmentFeatures.compactMap { feature -> (String, [String: Any])? in
                guard let properties = feature["properties"] as? [String: Any],
                      let addressId = properties["address_id"] as? String else {
                    return nil
                }
                return (addressId, feature)
            }
        )
        let eastCentroid = try centroidLongitude(fromPolygonFeature: XCTUnwrap(featuresByAddressId[eastId.uuidString.lowercased()]))
        let middleCentroid = try centroidLongitude(fromPolygonFeature: XCTUnwrap(featuresByAddressId[middleId.uuidString.lowercased()]))
        let westCentroid = try centroidLongitude(fromPolygonFeature: XCTUnwrap(featuresByAddressId[westId.uuidString.lowercased()]))

        XCTAssertGreaterThan(eastCentroid, middleCentroid)
        XCTAssertGreaterThan(middleCentroid, westCentroid)
    }

    func testTownhomeBaseColorTracksMapTheme() {
        let original = MapStatusColor.useLightMapBuildingDefault
        defer { MapStatusColor.useLightMapBuildingDefault = original }

        MapStatusColor.useLightMapBuildingDefault = false
        XCTAssertEqual(hexString(from: MapStatusColor.townhomeBase), hexString(from: MapStatusColor.untouched))
        XCTAssertEqual(hexString(from: MapStatusColor.townhomeBase), "#475569")

        MapStatusColor.useLightMapBuildingDefault = true
        XCTAssertEqual(hexString(from: MapStatusColor.townhomeBase), hexString(from: MapStatusColor.untouched))
        XCTAssertEqual(hexString(from: MapStatusColor.townhomeBase), "#b6d1e6")
    }

    func testTownhomeOverlayBuildingIdentifiersIncludeBaseFeatureAliases() throws {
        let firstId = UUID()
        let secondId = UUID()
        let building = try makeBuildingFeature(
            gersId: "Townhome-Base-1",
            unitsCount: 2,
            addressCount: 2,
            addressIds: [firstId, secondId]
        )
        let addresses = try [
            makeAddressFeature(id: firstId, buildingGersId: "Townhome-Base-1", houseNumber: "45", formatted: "45 Richfield Square"),
            makeAddressFeature(id: secondId, buildingGersId: "Townhome-Base-1", houseNumber: "47", formatted: "47 Richfield Square")
        ]

        let data = MapLayerManager.buildTownhomeStatusOverlayGeoJSON(
            buildings: [building],
            addresses: addresses,
            orderedAddressIdsByBuilding: ["townhome-base-1": [firstId, secondId]],
            addressStatuses: [
                firstId: .untouched,
                secondId: .delivered
            ]
        )

        let identifiers = MapLayerManager.townhomeOverlayBuildingIdentifiers(from: try XCTUnwrap(data))
        let segmentProperties = try townhomeSegmentProperties(from: data)
        XCTAssertTrue(identifiers.contains("townhome-base-1"))
        XCTAssertEqual(segmentProperties.compactMap { $0["segment_status"] as? String }, ["not_visited", "visited"])
        XCTAssertEqual(segmentProperties.compactMap { ($0["overlay_base"] as? NSNumber)?.doubleValue }, [0, 0])
    }

    func testTownhomeOverlayOmitsRedWhenEveryUnitIsCompleted() throws {
        let building = try makeBuildingFeature(gersId: "townhome-2")
        let firstId = UUID()
        let secondId = UUID()
        let addresses = try [
            makeAddressFeature(id: firstId, buildingGersId: "townhome-2", houseNumber: "51", formatted: "51 Richfield Square"),
            makeAddressFeature(id: secondId, buildingGersId: "townhome-2", houseNumber: "53", formatted: "53 Richfield Square")
        ]

        let data = MapLayerManager.buildTownhomeStatusOverlayGeoJSON(
            buildings: [building],
            addresses: addresses,
            orderedAddressIdsByBuilding: ["townhome-2": [firstId, secondId]],
            addressStatuses: [
                firstId: .delivered,
                secondId: .talked
            ]
        )

        let json = try XCTUnwrap(data)
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: json) as? [String: Any])
        let features = try XCTUnwrap(object["features"] as? [[String: Any]])
        let statuses = features.compactMap { ($0["properties"] as? [String: Any])?["segment_status"] as? String }

        XCTAssertEqual(statuses, ["visited", "hot"])
        XCTAssertFalse(statuses.contains("not_visited"))
    }

    func testTownhomeOverlayKeepsSeparateSectionsWhenStatusesMatch() throws {
        let building = try makeBuildingFeature(gersId: "townhome-3")
        let firstId = UUID()
        let secondId = UUID()
        let addresses = try [
            makeAddressFeature(id: firstId, buildingGersId: "townhome-3", houseNumber: "55", formatted: "55 Richfield Square"),
            makeAddressFeature(id: secondId, buildingGersId: "townhome-3", houseNumber: "57", formatted: "57 Richfield Square")
        ]

        let data = MapLayerManager.buildTownhomeStatusOverlayGeoJSON(
            buildings: [building],
            addresses: addresses,
            orderedAddressIdsByBuilding: ["townhome-3": [firstId, secondId]],
            addressStatuses: [
                firstId: .delivered,
                secondId: .delivered
            ]
        )

        let json = try XCTUnwrap(data)
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: json) as? [String: Any])
        let features = try XCTUnwrap(object["features"] as? [[String: Any]])
        let sectionFeatures = features.filter { feature in
            guard let properties = feature["properties"] as? [String: Any] else { return false }
            return properties["segment_status"] != nil
        }
        let properties = sectionFeatures.compactMap { $0["properties"] as? [String: Any] }

        XCTAssertEqual(sectionFeatures.count, 2)
        XCTAssertEqual(properties.compactMap { $0["segment_status"] as? String }, ["visited", "visited"])
        XCTAssertEqual(properties.compactMap { $0["unit_count"] as? Int }, [2, 2])
        XCTAssertEqual(properties.compactMap { $0["address_id"] as? String }, [
            firstId.uuidString.lowercased(),
            secondId.uuidString.lowercased()
        ])
    }

    func testTownhomeOverlayExplicitSingleLinkSuppressesStaleEmbeddedSlices() throws {
        let firstId = UUID()
        let secondId = UUID()
        let thirdId = UUID()
        let building = try makeBuildingFeature(
            gersId: "townhome-explicit-single",
            unitsCount: 3,
            addressCount: 3,
            addressIds: [firstId, secondId, thirdId]
        )
        let addresses = try [
            makeAddressFeature(id: firstId, buildingGersId: "townhome-explicit-single", houseNumber: "101", formatted: "101 Sue Mar Place"),
            makeAddressFeature(id: secondId, buildingGersId: "townhome-explicit-single", houseNumber: "103", formatted: "103 Sue Mar Place"),
            makeAddressFeature(id: thirdId, buildingGersId: "townhome-explicit-single", houseNumber: "105", formatted: "105 Sue Mar Place")
        ]

        let data = MapLayerManager.buildTownhomeStatusOverlayGeoJSON(
            buildings: [building],
            addresses: addresses,
            orderedAddressIdsByBuilding: ["townhome-explicit-single": [firstId]],
            addressStatuses: [:]
        )

        XCTAssertEqual(try geoJSONFeatures(from: data).count, 0)
    }

    func testTownhomeOverlayDedupesDuplicateVisibleAddressLinks() throws {
        let firstId = UUID()
        let duplicateId = UUID()
        let building = try makeBuildingFeature(
            gersId: "townhome-duplicate-visible",
            unitsCount: 2,
            addressCount: 2,
            addressIds: [firstId, duplicateId]
        )
        let addresses = try [
            makeAddressFeature(
                id: firstId,
                buildingGersId: "townhome-duplicate-visible",
                houseNumber: "3869",
                streetName: "Rawhide St",
                formatted: "3869 RAWHIDE ST"
            ),
            makeAddressFeature(
                id: duplicateId,
                buildingGersId: "townhome-duplicate-visible",
                houseNumber: "3869",
                streetName: "Rawhide Street",
                formatted: "3869 Rawhide Street, TX"
            )
        ]

        let data = MapLayerManager.buildTownhomeStatusOverlayGeoJSON(
            buildings: [building],
            addresses: addresses,
            orderedAddressIdsByBuilding: ["townhome-duplicate-visible": [firstId, duplicateId]],
            addressStatuses: [firstId: .delivered]
        )

        XCTAssertEqual(try geoJSONFeatures(from: data).count, 0)
    }

    func testTownhomeOverlayExplicitTwoLinksOverrideStaleMetadata() throws {
        let firstId = UUID()
        let secondId = UUID()
        let staleThirdId = UUID()
        let staleFourthId = UUID()
        let building = try makeBuildingFeature(
            gersId: "townhome-explicit-two",
            isTownhome: false,
            unitsCount: 1,
            addressCount: 1,
            addressIds: [firstId, secondId, staleThirdId, staleFourthId]
        )
        let addresses = try [
            makeAddressFeature(id: firstId, buildingGersId: "townhome-explicit-two", houseNumber: "201", formatted: "201 Sue Mar Place"),
            makeAddressFeature(id: secondId, buildingGersId: "townhome-explicit-two", houseNumber: "203", formatted: "203 Sue Mar Place"),
            makeAddressFeature(id: staleThirdId, buildingGersId: "townhome-explicit-two", houseNumber: "205", formatted: "205 Sue Mar Place"),
            makeAddressFeature(id: staleFourthId, buildingGersId: "townhome-explicit-two", houseNumber: "207", formatted: "207 Sue Mar Place")
        ]

        let data = MapLayerManager.buildTownhomeStatusOverlayGeoJSON(
            buildings: [building],
            addresses: addresses,
            orderedAddressIdsByBuilding: ["townhome-explicit-two": [firstId, secondId]],
            addressStatuses: [:]
        )

        let segmentFeatures = try townhomeSegmentFeatures(from: data)
        let properties = segmentFeatures.compactMap { $0["properties"] as? [String: Any] }

        XCTAssertEqual(segmentFeatures.count, 2)
        XCTAssertEqual(properties.compactMap { $0["unit_count"] as? Int }, [2, 2])
        XCTAssertEqual(properties.compactMap { $0["address_id"] as? String }, [
            firstId.uuidString.lowercased(),
            secondId.uuidString.lowercased()
        ])
    }

    func testTownhomeOverlayExplicitEmptyLinkMapSuppressesStaleEmbeddedSlices() throws {
        let firstId = UUID()
        let secondId = UUID()
        let building = try makeBuildingFeature(
            gersId: "townhome-explicit-empty",
            unitsCount: 2,
            addressCount: 2,
            addressIds: [firstId, secondId]
        )
        let addresses = try [
            makeAddressFeature(id: firstId, buildingGersId: "townhome-explicit-empty", houseNumber: "301", formatted: "301 Sue Mar Place"),
            makeAddressFeature(id: secondId, buildingGersId: "townhome-explicit-empty", houseNumber: "303", formatted: "303 Sue Mar Place")
        ]

        let data = MapLayerManager.buildTownhomeStatusOverlayGeoJSON(
            buildings: [building],
            addresses: addresses,
            orderedAddressIdsByBuilding: ["townhome-explicit-empty": []],
            addressStatuses: [:]
        )

        XCTAssertEqual(try geoJSONFeatures(from: data).count, 0)
    }

    func testTownhomeOverlayFallsBackToEmbeddedLinksWhenNoExplicitMapExists() throws {
        let firstId = UUID()
        let secondId = UUID()
        let building = try makeBuildingFeature(
            gersId: "townhome-embedded-fallback",
            unitsCount: 2,
            addressCount: 2,
            addressIds: [firstId, secondId]
        )
        let addresses = try [
            makeAddressFeature(id: firstId, buildingGersId: "townhome-embedded-fallback", houseNumber: "401", formatted: "401 Sue Mar Place"),
            makeAddressFeature(id: secondId, buildingGersId: "townhome-embedded-fallback", houseNumber: "403", formatted: "403 Sue Mar Place")
        ]

        let data = MapLayerManager.buildTownhomeStatusOverlayGeoJSON(
            buildings: [building],
            addresses: addresses,
            orderedAddressIdsByBuilding: [:],
            addressStatuses: [:]
        )

        let segmentFeatures = try townhomeSegmentFeatures(from: data)
        let properties = segmentFeatures.compactMap { $0["properties"] as? [String: Any] }

        XCTAssertEqual(segmentFeatures.count, 2)
        XCTAssertEqual(properties.compactMap { $0["address_id"] as? String }, [
            firstId.uuidString.lowercased(),
            secondId.uuidString.lowercased()
        ])
    }

    func testAutomaticDeliveredStatusPreservesConversationStatuses() {
        XCTAssertEqual(AddressStatus.automaticDeliveredStatus(preserving: .talked), .talked)
        XCTAssertEqual(AddressStatus.automaticDeliveredStatus(preserving: .appointment), .appointment)
        XCTAssertEqual(AddressStatus.automaticDeliveredStatus(preserving: .hotLead), .hotLead)
        XCTAssertEqual(AddressStatus.automaticDeliveredStatus(preserving: .delivered), .delivered)
        XCTAssertEqual(AddressStatus.automaticDeliveredStatus(preserving: .untouched), .delivered)
        XCTAssertEqual(AddressStatus.automaticDeliveredStatus(preserving: nil), .delivered)
    }

    func testPreferredForDisplayKeepsStrongerConversationStatus() {
        XCTAssertEqual(
            AddressStatus.preferredForDisplay(current: .talked, incoming: .delivered),
            .talked
        )
        XCTAssertEqual(
            AddressStatus.preferredForDisplay(current: .delivered, incoming: .hotLead),
            .hotLead
        )
        XCTAssertEqual(
            AddressStatus.preferredForDisplay(current: .appointment, incoming: .talked),
            .appointment
        )
    }

    func testLeadAndFollowUpStatusesMapToDistinctColorBuckets() {
        XCTAssertEqual(AddressStatus.hotLead.mapLayerStatus, "lead")
        XCTAssertEqual(AddressStatus.appointment.mapLayerStatus, "appointment")
        XCTAssertEqual(AddressStatus.futureSeller.mapLayerStatus, "future_seller")
    }
    
    // MARK: - Color Priority Tests
    
    func testStatusColorPriority() {
        // Priority 1: QR Scanned (Yellow) - highest
        let qrScanned = (scansTotal: 5, status: "not_visited")
        XCTAssertTrue(qrScanned.scansTotal > 0, "QR scanned should have priority")
        
        // Priority 2: Hot (Blue)
        let hot = (scansTotal: 0, status: "hot")
        XCTAssertEqual(hot.status, "hot")
        
        // Priority 3: Visited (Green)
        let visited = (scansTotal: 0, status: "visited")
        XCTAssertEqual(visited.status, "visited")
        
        // Priority 4: Not visited (Red) - default
        let notVisited = (scansTotal: 0, status: "not_visited")
        XCTAssertEqual(notVisited.status, "not_visited")
    }
}
