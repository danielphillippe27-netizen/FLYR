import XCTest
@testable import WolfGrid

@MainActor
final class TownhomeStatusRefreshTests: XCTestCase {
    func testCondoUnitsDoNotBecomeArtificialTownhomeSlices() throws {
        let ids = [UUID(), UUID()]
        let building = try makeBuildingFeature(gersId: "condo", addressIds: ids)
        let addresses = try ids.enumerated().map { index, id in
            try makeAddressFeature(id: id, buildingGersId: "condo", houseNumber: "106",
                formatted: "106 Caspian Square Unit \(101 + index)")
        }
        let data = try XCTUnwrap(MapLayerManager.buildTownhomeStatusOverlayGeoJSON(buildings: [building], addresses: addresses,
            orderedAddressIdsByBuilding: ["condo": ids], addressStatuses: [ids[0]: .talked]))
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual((object["features"] as? [[String: Any]])?.count, 0)
    }

    func testSingleKnownUnitClipsToItsParcelOnlyOnSharedRoof() throws {
        let home = UUID()
        let roof = try makeBuildingFeature(gersId: "row", width: 40, depth: 10,
            isTownhome: true, unitsCount: 1, addressCount: 1, addressIds: [home])
        let pin = try makeAddressFeature(id: home, buildingGersId: "row", houseNumber: "723",
            formatted: "723 Port Darlington Road", coordinate: [-78.9995, 43.0005])
        let parcel = ParcelFeature(id: "lot", geometry: .init(type: "Polygon", coordinates: .init(polygon: [[
            [-79,43],[-78.999,43],[-78.999,43.001],[-79,43.001],[-79,43]
        ]])), properties: .init(id: "lot", parcelId: "lot", externalId: nil, source: nil, areaSqm: nil, addressId: home.uuidString))
        let data = try XCTUnwrap(MapLayerManager.buildTownhomeStatusOverlayGeoJSON(buildings: [roof], addresses: [pin],
            orderedAddressIdsByBuilding: ["row": [home]], addressStatuses: [home: .talked], parcels: [parcel]))
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        let features = try XCTUnwrap(object["features"] as? [[String: Any]])
        XCTAssertEqual(features.count, 1)
        let geometry = try XCTUnwrap(features.first?["geometry"] as? [String: Any])
        let rings = try XCTUnwrap(geometry["coordinates"] as? [[[Double]]])
        XCTAssertLessThanOrEqual(try XCTUnwrap(rings.first?.map { $0[0] }.max()), -78.999 + 0.0000001)
        XCTAssertFalse(MapLayerManager.completeTownhomeOverlayBuildingIdentifiers(from: data).contains("row"))

        let detached = try makeBuildingFeature(gersId: "row", width: 40, depth: 10,
            isTownhome: false, unitsCount: 1, addressCount: 1, addressIds: [home])
        let detachedOverlay = try XCTUnwrap(MapLayerManager.buildTownhomeStatusOverlayGeoJSON(
            buildings: [detached], addresses: [pin], orderedAddressIdsByBuilding: ["row": [home]],
            addressStatuses: [home: .talked], parcels: [parcel]))
        let detachedCollection = try XCTUnwrap(JSONSerialization.jsonObject(with: detachedOverlay) as? [String: Any])
        XCTAssertTrue(try XCTUnwrap(detachedCollection["features"] as? [[String: Any]]).isEmpty)
    }

    func testViewportParcelCandidatesKeepOffscreenLinksAndExcludeUnrelatedGeometry() throws {
        let (buildings, addresses, links) = try fixture(count: 2, units: 2)
        let ids = try XCTUnwrap(links["townhome-0"])
        func parcel(_ id: String, _ x: Double, _ y: Double, address: UUID?) -> ParcelFeature {
            ParcelFeature(id: id, geometry: .init(type: "Polygon", coordinates: .init(polygon: [[
                [x,y],[x+0.001,y],[x+0.001,y+0.001],[x,y+0.001],[x,y]
            ]])), properties: .init(id: id, parcelId: id, externalId: nil, source: nil, areaSqm: nil,
                addressId: address?.uuidString))
        }
        let parcels = [parcel("near", -79, 43, address: ids[0]),
            parcel("linked-outside", 20, 20, address: ids[1]), parcel("unrelated", 60, 60, address: nil)]
        let context = MapLayerManager.TownhomePreparationContext(buildings: buildings, addresses: addresses, parcels: parcels, links: links)
        let candidates = context.parcelsForOverlay(buildings: [buildings[0]])
        XCTAssertEqual(Set(candidates.compactMap(\.id)), ["near", "linked-outside"])
        let scoped = MapLayerManager.buildTownhomeStatusOverlayGeoJSON(buildings: [buildings[0]], addresses: addresses,
            orderedAddressIdsByBuilding: links, addressStatuses: [:], parcels: candidates)
        let full = MapLayerManager.buildTownhomeStatusOverlayGeoJSON(buildings: [buildings[0]], addresses: addresses,
            orderedAddressIdsByBuilding: links, addressStatuses: [:], parcels: parcels)
        XCTAssertEqual(scoped, full)
    }

    func testViewportPreparationKeepsWholeIntersectingRowAndMatchesRebuildAfterReturning() async throws {
        let (original, addresses, links) = try fixture(count: 2, units: 3)
        var value = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(original[1])) as? [String: Any])
        value["geometry"] = ["type": "Polygon", "coordinates": [[[30.0,30.0],[30.002,30.0],[30.002,30.001],[30.0,30.001],[30.0,30.0]]]]
        let distant = try JSONDecoder().decode(BuildingFeature.self, from: JSONSerialization.data(withJSONObject: value))
        let buildings = [original[0], distant]
        // Only the roof edge intersects; its centroid and all saved address
        // points are outside this viewport. Every sibling unit must survive.
        let near = try XCTUnwrap(SessionMapBounds(west: -78.9981, south: 43, east: -78.998, north: 43.001))
        let far = try XCTUnwrap(SessionMapBounds(west: 30, south: 30, east: 30.002, north: 30.001))
        let changed = try XCTUnwrap(links["townhome-0"]?.first)
        let (first, second, returned) = await Task.detached {
            let context = MapLayerManager.TownhomePreparationContext(buildings: buildings, addresses: addresses, parcels: [], links: links)
            return (context.prepare(bounds: near, statuses: [:], rows: [:], currentUserId: nil, covered: []),
                context.prepare(bounds: far, statuses: [:], rows: [:], currentUserId: nil, covered: []),
                context.prepare(bounds: near, statuses: [changed: .talked], rows: [:], currentUserId: nil, covered: []))
        }.value
        XCTAssertEqual(first.source?.featureIdsByBuilding["townhome-0"]?.count, 3)
        XCTAssertNil(first.source?.featureIdsByBuilding["townhome-1"])
        XCTAssertEqual(second.source?.featureIdsByBuilding["townhome-1"]?.count, 3)
        XCTAssertNil(second.source?.featureIdsByBuilding["townhome-0"])
        XCTAssertEqual(returned.data, MapLayerManager.buildTownhomeStatusOverlayGeoJSON(buildings: [buildings[0]],
            addresses: addresses, orderedAddressIdsByBuilding: links, addressStatuses: [changed: .talked]))
        XCTAssertEqual(returned.cardLinks.count, addresses.count, "Visual eviction must retain all authoritative identity links")
    }

    func testPreparedSourceRetainsUnitIDsCompleteCoverageAndGeometry() async throws {
        let (buildings, addresses, links) = try fixture(units: 3)
        let result = await Task.detached {
            MapLayerManager.prepareTownhomeOverlay(buildings: buildings, addresses: addresses,
                links: links, statuses: [:], rows: [:], currentUserId: nil, covered: [], parcels: [])
        }.value
        let source = try XCTUnwrap(result.source)
        XCTAssertEqual(source.data, result.data)
        XCTAssertEqual(source.featureIdsByBuilding, MapLayerManager.townhomeOverlayFeatureIdsByBuildingIdentifier(from: result.data))
        XCTAssertEqual(source.completeBuildingIds, MapLayerManager.completeTownhomeOverlayBuildingIdentifiers(from: result.data))
        XCTAssertEqual(source.featureIdsByBuilding["townhome-0"], Set(addresses.compactMap { $0.properties.id?.lowercased() }))
        XCTAssertEqual(Set(source.addressIds), Set(addresses.compactMap { $0.properties.id.flatMap(UUID.init(uuidString:)) }))
        let root = try XCTUnwrap(JSONSerialization.jsonObject(with: result.data) as? [String: Any])
        XCTAssertEqual(source.featureCount, (root["features"] as? [Any])?.count)
    }

    func testIdentityOnlyCardLinksRespectExplicitReplacementAndEmptyUnlink() throws {
        let embedded = UUID(), featureLinked = UUID(), replacement = UUID()
        let roof = try makeBuildingFeature(gersId: "roof", width: 40, depth: 20, addressIds: [embedded])
        let address = try makeAddressFeature(id: featureLinked, buildingGersId: "roof", houseNumber: "4", formatted: "4 Main St")
        let fallback = MapLayerManager.cardEngagementBuildingLinks(buildings: [roof], addresses: [address], orderedAddressIdsByBuilding: [:])
        XCTAssertEqual(fallback[embedded], ["roof"])
        XCTAssertEqual(fallback[featureLinked], ["roof"])
        let explicit = MapLayerManager.cardEngagementBuildingLinks(buildings: [roof], addresses: [address], orderedAddressIdsByBuilding: [" ROOF ": [replacement]])
        XCTAssertEqual(explicit[replacement], ["roof"])
        XCTAssertNil(explicit[embedded])
        XCTAssertNil(explicit[featureLinked])
        XCTAssertTrue(MapLayerManager.cardEngagementBuildingLinks(buildings: [roof], addresses: [address], orderedAddressIdsByBuilding: ["roof": []]).isEmpty)
    }

    func testCardEngagementUsesCurrentTileLinkBeforeItsFootprintLoads() throws {
        let address = UUID()
        let oldRoof = try makeBuildingFeature(gersId: "old-roof", addressIds: [address])
        let links = MapLayerManager.cardEngagementBuildingLinks(
            buildings: [oldRoof], addresses: [], orderedAddressIdsByBuilding: [" Current-Roof ": [address]]
        )
        XCTAssertEqual(links[address], ["current-roof"])
    }

    func testBackgroundPreparationRetainsGeometryWhenNewerOutcomesArrive() async throws {
        let (buildings, addresses, links) = try fixture()
        let id = try XCTUnwrap(links.values.first?.first)
        let prepared = await Task.detached {
            MapLayerManager.prepareTownhomeOverlay(buildings: buildings, addresses: addresses,
                links: links, statuses: [id: .noAnswer], rows: [:], currentUserId: nil,
                covered: [], parcels: [])
        }.value
        // A new outcome can arrive while the worker owns its older snapshot.
        let updated = try XCTUnwrap(MapLayerManager.updatingTownhomeOverlayStatuses(
            in: prepared.data, addressStatuses: [id: .hotLead]))
        let expected = MapLayerManager.buildTownhomeStatusOverlayGeoJSON(buildings: buildings,
            addresses: addresses, orderedAddressIdsByBuilding: links, addressStatuses: [id: .hotLead])
        XCTAssertEqual(updated, expected)
        XCTAssertTrue(prepared.cardLinks[id]?.contains("townhome-0") == true)
    }

    func testParcelFreeTownhomeSelectionMatchesLabelsWithShuffledAddressLinks() throws {
        let ids = (0..<6).map { _ in UUID() }
        let roof = try makeBuildingFeature(gersId: "macey", width: 60, depth: 10,
            unitsCount: 6, addressCount: 6)
        let links = ["macey": [ids[4], ids[1], ids[5], ids[0], ids[3], ids[2]]]
        // Both canonical saved label positions and locally distributed labels
        // must sit inside the selected/status segment for their own address ID.
        for placement in ["address", ""] {
            let addresses = try ids.enumerated().map { index, id in
                try makeAddressFeature(id: id, buildingGersId: "macey",
                    houseNumber: "\((index + 1) * 2)", streetName: "Macey Court",
                    formatted: "\((index + 1) * 2) Macey Court",
                    coordinate: [-79.0 + (Double(index) + 0.5) * 0.001, 43.0005], pinPlacement: placement)
            }
            let overlay = try XCTUnwrap(MapLayerManager.buildTownhomeStatusOverlayGeoJSON(
                buildings: [roof], addresses: addresses, orderedAddressIdsByBuilding: links,
                addressStatuses: [ids[0]: .noAnswer]))
            let labels = try MapLayerManager.buildAddressNumberLabelPointGeoJSON(
                addresses: addresses, buildings: [roof], orderedAddressIdsByBuilding: links)
            let root = try XCTUnwrap(JSONSerialization.jsonObject(with: overlay) as? [String: Any])
            let features = try XCTUnwrap(root["features"] as? [[String: Any]])
            let labelRoot = try XCTUnwrap(JSONSerialization.jsonObject(with: labels) as? [String: Any])
            let labelFeatures = try XCTUnwrap(labelRoot["features"] as? [[String: Any]])
            XCTAssertEqual(labelFeatures.count, 6)
            for (index, id) in ids.enumerated() {
                let key = id.uuidString.lowercased()
                let segment = try XCTUnwrap(features.first {
                    ($0["properties"] as? [String: Any])?["address_id"] as? String == key
                })
                let geometryData = try JSONSerialization.data(withJSONObject: XCTUnwrap(segment["geometry"]))
                let geometry = try JSONDecoder().decode(MapFeatureGeoJSONGeometry.self, from: geometryData)
                let label = try XCTUnwrap(labelFeatures.first { ($0["id"] as? String)?.lowercased() == key })
                let labelGeometry = try XCTUnwrap(label["geometry"] as? [String: Any])
                let point = try XCTUnwrap(labelGeometry["coordinates"] as? [Double])
                XCTAssertTrue(CampaignMapEditPlanner.contains(geometry,
                    .init(latitude: point[1], longitude: point[0])), "Label \((index + 1) * 2) must stay on its selected section")
                XCTAssertTrue(CampaignMapEditPlanner.contains(geometry,
                    .init(latitude: 43.0005, longitude: -79.0 + (Double(index) + 0.5) * 0.001)))
            }
            let refreshed = try XCTUnwrap(MapLayerManager.updatingTownhomeOverlayStatuses(
                in: overlay, addressStatuses: [ids[0]: .hotLead]))
            let rebuilt = try XCTUnwrap(MapLayerManager.buildTownhomeStatusOverlayGeoJSON(
                buildings: [roof], addresses: addresses, orderedAddressIdsByBuilding: links,
                addressStatuses: [ids[0]: .hotLead]))
            XCTAssertEqual(refreshed, rebuilt)
        }
    }

    func testTargetedRowReplacementKeepsOtherBuildingsAndDoesNotDuplicateUnits() throws {
        func data(_ features: [[String: Any]]) throws -> Data {
            try JSONSerialization.data(withJSONObject: ["type": "FeatureCollection", "features": features])
        }
        let old = try data([
            ["id": "old-a", "properties": ["gers_id": "roof-a", "building_identifiers": ["alias-a"]]],
            ["id": "keep-b", "properties": ["gers_id": "roof-b"]]])
        let new = try data([["id": "new-a", "properties": ["gers_id": "roof-a"]]])
        let merged = try XCTUnwrap(MapLayerManager.replacingTownhomeRows(in: old, with: new, identifiers: ["ALIAS-A"]))
        let twice = try XCTUnwrap(MapLayerManager.replacingTownhomeRows(in: merged, with: new, identifiers: ["roof-a"]))
        let root = try XCTUnwrap(JSONSerialization.jsonObject(with: twice) as? [String: Any])
        let features = try XCTUnwrap(root["features"] as? [[String: Any]])
        XCTAssertEqual(features.compactMap { $0["id"] as? String }, ["keep-b", "new-a"])
        let empty = try data([])
        let removed = try XCTUnwrap(MapLayerManager.replacingTownhomeRows(in: twice, with: empty, identifiers: ["roof-a"]))
        let remaining = try XCTUnwrap(JSONSerialization.jsonObject(with: removed) as? [String: Any])
        XCTAssertEqual((remaining["features"] as? [[String: Any]])?.count, 1)
    }

    private func fixture(count: Int = 1, units: Int = 3) throws -> ([BuildingFeature], [AddressFeature], [String: [UUID]]) {
        var buildings: [BuildingFeature] = []
        var addresses: [AddressFeature] = []
        var links: [String: [UUID]] = [:]
        for index in 0..<count {
            let key = "townhome-\(index)"
            let ids = (0..<units).map { _ in UUID() }
            buildings.append(try makeBuildingFeature(gersId: key, isTownhome: units > 1, unitsCount: units, addressCount: units))
            links[key] = ids
            for (unit, id) in ids.enumerated() {
                addresses.append(try makeAddressFeature(id: id, buildingGersId: key,
                    houseNumber: "\(unit + 1)", formatted: "\(unit + 1) Test Street"))
            }
        }
        return (buildings, addresses, links)
    }

    func testTownhomeSegmentsFollowParcelsAndRejectIncompleteCoverage() throws {
        let first = UUID(), second = UUID()
        let footprint = [[[0.0, 0.0], [4.0, 0.0], [4.0, 2.0], [0.0, 2.0], [0.0, 0.0]]]
        func parcel(_ id: UUID, _ ring: [[Double]]) throws -> ParcelFeature {
            let value: [String: Any] = ["type": "Feature", "id": id.uuidString,
                "properties": ["address_id": id.uuidString],
                "geometry": ["type": "Polygon", "coordinates": [ring]]]
            return try JSONDecoder().decode(ParcelFeature.self, from: JSONSerialization.data(withJSONObject: value))
        }
        let left = try parcel(first, [[0,0], [1,0], [1,2], [0,2], [0,0]])
        let right = try parcel(second, [[1,0], [4,0], [4,2], [1,2], [1,0]])
        let result = try XCTUnwrap(MapLayerManager.parcelAlignedTownhomeSegments(
            buildingPolygons: footprint, addressIds: [first, second], parcels: [left, right]))
        let leftRing = try XCTUnwrap(result[first]?.first)
        XCTAssertEqual(leftRing.map { $0[0] }.max() ?? 0, 1, accuracy: 0.000001)
        XCTAssertNil(MapLayerManager.parcelAlignedTownhomeSegments(
            buildingPolygons: footprint, addressIds: [first, second], parcels: [left]))
        let irregularValue: [String: Any] = ["type": "Feature", "id": first.uuidString,
            "properties": ["address_id": first.uuidString],
            "geometry": ["type": "MultiPolygon", "coordinates": [[[[0,0], [1,0], [1,3], [0.5,2.5], [0,3], [0,0]]]]]]
        let irregular = try JSONDecoder().decode(ParcelFeature.self, from: JSONSerialization.data(withJSONObject: irregularValue))
        let irregularSegments = try XCTUnwrap(MapLayerManager.parcelAlignedTownhomeSegments(
            buildingPolygons: footprint, addressIds: [first, second], parcels: [irregular, right]))
        XCTAssertEqual(irregularSegments[first]?.count, 1, "The parcel should be one continuous surface")
        let gap = try parcel(second, [[2,0], [4,0], [4,2], [2,2], [2,0]])
        XCTAssertNil(MapLayerManager.parcelAlignedTownhomeSegments(
            buildingPolygons: footprint, addressIds: [first, second], parcels: [left, gap]))
        let outside = try parcel(second, [[5,0], [6,0], [6,2], [5,2], [5,0]])
        let partial = try XCTUnwrap(MapLayerManager.parcelAlignedTownhomeSegments(
            buildingPolygons: footprint, addressIds: [first, second], parcels: [left, outside],
            allowPartialSingleParcel: true))
        XCTAssertNotNil(partial[first])
        XCTAssertNil(partial[second])
    }

    func testOnlyCompleteTownhomeCoverageHidesParentBuilding() throws {
        let (buildings, addresses, links) = try fixture(units: 3)
        let data = try XCTUnwrap(MapLayerManager.buildTownhomeStatusOverlayGeoJSON(
            buildings: buildings, addresses: addresses, orderedAddressIdsByBuilding: links, addressStatuses: [:]))
        XCTAssertTrue(MapLayerManager.completeTownhomeOverlayBuildingIdentifiers(from: data).contains("townhome-0"))
        var collection = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        var features = try XCTUnwrap(collection["features"] as? [[String: Any]])
        let index = try XCTUnwrap(features.firstIndex { ($0["id"] as? String) == addresses[0].properties.id?.lowercased() })
        features.remove(at: index)
        collection["features"] = features
        let partial = try JSONSerialization.data(withJSONObject: collection)
        XCTAssertFalse(MapLayerManager.completeTownhomeOverlayBuildingIdentifiers(from: partial).contains("townhome-0"))
    }

    func testParcelPlacementUsesItsPortionOfSharedRoof() throws {
        let roof = try makeBuildingFeature(gersId: "shared", width: 40, depth: 20)
        let parcel = ParcelFeature(id: "left", geometry: .init(type: "Polygon", coordinates: .init(polygon: [[
            [-79.0, 43.0], [-78.999, 43.0], [-78.999, 43.002], [-79.0, 43.002], [-79.0, 43.0]
        ]])), properties: .init(id: "left", parcelId: "left", externalId: nil, source: nil, areaSqm: nil))
        let placement = try XCTUnwrap(MapLayerManager.parcelRoofPlacement(parcel: parcel, buildings: [roof]))
        XCTAssertEqual(placement.1.longitude, -78.9995, accuracy: 0.000001)
        XCTAssertEqual(placement.1.latitude, 43.001, accuracy: 0.000001)
        let another = try makeBuildingFeature(gersId: "overlap", width: 40, depth: 20)
        XCTAssertNil(MapLayerManager.parcelRoofPlacement(parcel: parcel, buildings: [roof, another]))
    }

    func testLinkedParcelDoesNotCreateASecondRoofForASingleHome() throws {
        let id = UUID()
        let lot = ParcelFeature(id: "lot", geometry: .init(type: "Polygon", coordinates: .init(polygon: [[
            [-79.0, 43.0], [-78.999, 43.0], [-78.999, 43.002], [-79.0, 43.002], [-79.0, 43.0]
        ]])), properties: .init(id: "lot", parcelId: "lot", externalId: nil, source: nil, areaSqm: nil,
                                addressId: id.uuidString))
        let address = try makeAddressFeature(id: id, buildingGersId: "roof", houseNumber: "1",
            streetName: "Main St", formatted: "1 Main St", coordinate: [-78.9995, 43.001])
        let roof = try makeBuildingFeature(gersId: "roof", width: 8, depth: 15,
            isTownhome: false, unitsCount: 1, addressCount: 1)
        let data = try XCTUnwrap(MapLayerManager.buildTownhomeStatusOverlayGeoJSON(
            buildings: [roof], addresses: [address], orderedAddressIdsByBuilding: ["roof": [id]],
            addressStatuses: [id: .talked], parcels: [lot]))
        let root = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual((root["features"] as? [[String: Any]])?.count, 0)
    }

    func testNewParcelAddressCreatesIndependentlyColoredTownhomeSegments() throws {
        let first = UUID(), second = UUID()
        let roof = try makeBuildingFeature(gersId: "shared", width: 40, depth: 20, unitsCount: 2, addressCount: 2)
        func parcel(_ id: String, _ left: Double, _ right: Double) -> ParcelFeature {
            ParcelFeature(id: id, geometry: .init(type: "Polygon", coordinates: .init(polygon: [[
                [left, 43.0], [right, 43.0], [right, 43.002], [left, 43.002], [left, 43.0]
            ]])), properties: .init(id: id, parcelId: id, externalId: nil, source: nil, areaSqm: nil))
        }
        func address(_ id: UUID, _ number: String, _ parcelId: String) -> AddressFeature {
            AddressFeature(id: id.uuidString, geometry: .init(type: "Point", coordinates: .init(point: [-79.0, 43.0])),
                properties: .init(id: id.uuidString, buildingGersId: "shared", houseNumber: number,
                    streetName: "Main St", formatted: "\(number) Main St", parcelId: parcelId, hasParcelLink: true))
        }
        let data = try XCTUnwrap(MapLayerManager.buildTownhomeStatusOverlayGeoJSON(
            buildings: [roof], addresses: [address(first, "1", "left"), address(second, "2", "right")],
            orderedAddressIdsByBuilding: ["shared": [first, second]], addressStatuses: [first: .talked],
            parcels: [parcel("left", -79.0, -78.999), parcel("right", -78.999, -78.996)]))
        let collection = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        let features = try XCTUnwrap(collection["features"] as? [[String: Any]])
        let units = features.filter { ($0["properties"] as? [String: Any])?["address_id"] != nil }
        XCTAssertEqual(units.count, 2)
        let firstUnit = try XCTUnwrap(units.first { ($0["properties"] as? [String: Any])?["address_id"] as? String == first.uuidString.lowercased() })
        let secondUnit = try XCTUnwrap(units.first { ($0["properties"] as? [String: Any])?["address_id"] as? String == second.uuidString.lowercased() })
        XCTAssertNotEqual((firstUnit["properties"] as? [String: Any])?["segment_status"] as? String,
                          (secondUnit["properties"] as? [String: Any])?["segment_status"] as? String)
        let geometry = try XCTUnwrap(firstUnit["geometry"] as? [String: Any])
        let rings = try XCTUnwrap(geometry["coordinates"] as? [[[Double]]])
        XCTAssertEqual(try XCTUnwrap(rings.first?.map { $0[0] }.max()), -78.999, accuracy: 0.000001)
    }

    func testExistingPinUsesContainingParcelEvenWhenNeighbourIsUnlinked() throws {
        let first = UUID(), second = UUID()
        let roof = try makeBuildingFeature(gersId: "shared", width: 40, depth: 20, unitsCount: 2, addressCount: 2)
        let parcel = ParcelFeature(id: "left", geometry: .init(type: "Polygon", coordinates: .init(polygon: [[
            [-79.0, 43.0], [-78.999, 43.0], [-78.999, 43.002], [-79.0, 43.002], [-79.0, 43.0]
        ]])), properties: .init(id: "left", parcelId: "left", externalId: nil, source: nil, areaSqm: nil))
        func address(_ id: UUID, _ x: Double, _ number: String) -> AddressFeature {
            AddressFeature(id: id.uuidString, geometry: .init(type: "Point", coordinates: .init(point: [x, 43.001])),
                properties: .init(id: id.uuidString, buildingGersId: "shared", houseNumber: number,
                    streetName: "Main St", formatted: "\(number) Main St"))
        }
        let data = try XCTUnwrap(MapLayerManager.buildTownhomeStatusOverlayGeoJSON(
            buildings: [roof], addresses: [address(first, -78.9995, "1"), address(second, -78.997, "2")],
            orderedAddressIdsByBuilding: ["shared": [first, second]], addressStatuses: [first: .talked], parcels: [parcel]))
        let collection = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        let features = try XCTUnwrap(collection["features"] as? [[String: Any]])
        let units = features.filter { ($0["properties"] as? [String: Any])?["address_id"] != nil }
        XCTAssertEqual(units.count, 1)
        XCTAssertEqual((units.first?["properties"] as? [String: Any])?["address_id"] as? String, first.uuidString.lowercased())
        let geometry = try XCTUnwrap(units.first?["geometry"] as? [String: Any])
        let rings = try XCTUnwrap(geometry["coordinates"] as? [[[Double]]])
        XCTAssertEqual(try XCTUnwrap(rings.first?.map { $0[0] }.max()), -78.999, accuracy: 0.000001)
        XCTAssertFalse(MapLayerManager.completeTownhomeOverlayBuildingIdentifiers(from: data).contains("shared"))
    }

    func testStatusRefreshMatchesFullRebuildForEveryStatusAndReset() throws {
        let (buildings, addresses, links) = try fixture()
        let ids = try XCTUnwrap(links.values.first)
        var cached = try XCTUnwrap(MapLayerManager.buildTownhomeStatusOverlayGeoJSON(
            buildings: buildings, addresses: addresses, orderedAddressIdsByBuilding: links, addressStatuses: [:]))
        for status: AddressStatus in [.talked, .noAnswer, .delivered, .appointment, .futureSeller, .hotLead, .doNotKnock, .untouched, .none] {
            let statuses: [UUID: AddressStatus] = [ids[0]: status, ids[1]: .noAnswer]
            cached = try XCTUnwrap(MapLayerManager.updatingTownhomeOverlayStatuses(in: cached, addressStatuses: statuses))
            let rebuilt = try XCTUnwrap(MapLayerManager.buildTownhomeStatusOverlayGeoJSON(
                buildings: buildings, addresses: addresses, orderedAddressIdsByBuilding: links, addressStatuses: statuses))
            XCTAssertEqual(cached, rebuilt, "State refresh must preserve all geometry and sibling units for \(status)")
            XCTAssertEqual(MapLayerManager.updatingTownhomeOverlayStatuses(in: cached, addressStatuses: statuses), cached)
        }
    }

    func testCoverageLockAndUnlockMatchFullRebuild() throws {
        let (buildings, addresses, links) = try fixture()
        let id = try XCTUnwrap(links.values.first?.first)
        var cached = try XCTUnwrap(MapLayerManager.buildTownhomeStatusOverlayGeoJSON(
            buildings: buildings, addresses: addresses, orderedAddressIdsByBuilding: links, addressStatuses: [id: .talked]))
        for covered: Set<UUID> in [[id], []] {
            cached = try XCTUnwrap(MapLayerManager.updatingTownhomeOverlayStatuses(in: cached,
                addressStatuses: [id: .talked], workspaceCoveredAddressIds: covered))
            XCTAssertEqual(cached, MapLayerManager.buildTownhomeStatusOverlayGeoJSON(
                buildings: buildings, addresses: addresses, orderedAddressIdsByBuilding: links,
                addressStatuses: [id: .talked], workspaceCoveredAddressIds: covered))
        }
    }

    func testTeammateCoverageColorsOnlyTheCoveredTownhome() throws {
        let (buildings, addresses, links) = try fixture()
        let ids = try XCTUnwrap(links.values.first)
        let data = try XCTUnwrap(MapLayerManager.buildTownhomeStatusOverlayGeoJSON(
            buildings: buildings, addresses: addresses, orderedAddressIdsByBuilding: links,
            addressStatuses: [:], workspaceCoveredAddressIds: [ids[0]]))
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        let features = try XCTUnwrap(object["features"] as? [[String: Any]])
        let properties = features.compactMap { $0["properties"] as? [String: Any] }
        let covered = try XCTUnwrap(properties.first { ($0["address_id"] as? String)?.lowercased() == ids[0].uuidString.lowercased() })
        let neighbour = try XCTUnwrap(properties.first { ($0["address_id"] as? String)?.lowercased() == ids[1].uuidString.lowercased() })
        XCTAssertEqual(covered["visit_owner"] as? String, "teammate")
        XCTAssertEqual(covered["segment_status"] as? String, "visited")
        XCTAssertNotEqual(neighbour["visit_owner"] as? String, "teammate")
        XCTAssertNotEqual(neighbour["segment_status"] as? String, "visited")
    }

    func testInvalidSnapshotRequiresFullRebuild() {
        XCTAssertNil(MapLayerManager.updatingTownhomeOverlayStatuses(in: Data("invalid".utf8), addressStatuses: [:]))
    }

    func testOwnershipChangesMatchFullRebuild() throws {
        let (buildings, addresses, links) = try fixture()
        let id = try XCTUnwrap(links.values.first?.first)
        let actor = UUID()
        let rowData = try JSONSerialization.data(withJSONObject: [
            "address_id": id.uuidString, "campaign_id": UUID().uuidString,
            "status": "delivered", "last_action_by": actor.uuidString, "updated_at": 0
        ])
        let row = try JSONDecoder().decode(AddressStatusRow.self, from: rowData)
        let cached = try XCTUnwrap(MapLayerManager.buildTownhomeStatusOverlayGeoJSON(
            buildings: buildings, addresses: addresses, orderedAddressIdsByBuilding: links, addressStatuses: [:]))
        for user in [actor, UUID()] {
            XCTAssertEqual(MapLayerManager.updatingTownhomeOverlayStatuses(in: cached,
                addressStatuses: [id: .delivered], addressStatusRows: [id: row], currentUserId: user),
                MapLayerManager.buildTownhomeStatusOverlayGeoJSON(buildings: buildings, addresses: addresses,
                    orderedAddressIdsByBuilding: links, addressStatuses: [id: .delivered],
                    addressStatusRows: [id: row], currentUserId: user))
        }
    }

    func testStatusRefreshUsesReplacementGeometryAndLinks() throws {
        let (buildings, addresses, links) = try fixture()
        let ids = try XCTUnwrap(links.values.first)
        let replacement = try makeBuildingFeature(gersId: "townhome-0", width: 35)
        let newLinks = ["townhome-0": Array(ids.prefix(2))]
        let original = MapLayerManager.buildTownhomeStatusOverlayGeoJSON(buildings: buildings,
            addresses: addresses, orderedAddressIdsByBuilding: links, addressStatuses: [:])
        let newGeometry = try XCTUnwrap(MapLayerManager.buildTownhomeStatusOverlayGeoJSON(buildings: [replacement],
            addresses: addresses, orderedAddressIdsByBuilding: newLinks, addressStatuses: [:]))
        XCTAssertNotEqual(original, newGeometry)
        XCTAssertEqual(MapLayerManager.updatingTownhomeOverlayStatuses(in: newGeometry, addressStatuses: [ids[0]: .talked]),
            MapLayerManager.buildTownhomeStatusOverlayGeoJSON(buildings: [replacement], addresses: addresses,
                orderedAddressIdsByBuilding: newLinks, addressStatuses: [ids[0]: .talked]))
    }

    func testWarmStatusRefreshBenchmark() throws {
        let (buildings, addresses, links) = try fixture(count: 150)
        let id = try XCTUnwrap(links.values.first?.first)
        let baseline = try XCTUnwrap(MapLayerManager.buildTownhomeStatusOverlayGeoJSON(
            buildings: buildings, addresses: addresses, orderedAddressIdsByBuilding: links, addressStatuses: [:]))
        var fullTimes: [Double] = []
        var statusTimes: [Double] = []
        for _ in 0..<3 {
            let fullStart = Date()
            let full = MapLayerManager.buildTownhomeStatusOverlayGeoJSON(buildings: buildings, addresses: addresses,
                orderedAddressIdsByBuilding: links, addressStatuses: [id: .talked])
            fullTimes.append(Date().timeIntervalSince(fullStart) * 1000)
            let statusStart = Date()
            let updated = MapLayerManager.updatingTownhomeOverlayStatuses(in: baseline, addressStatuses: [id: .talked])
            statusTimes.append(Date().timeIntervalSince(statusStart) * 1000)
            XCTAssertEqual(updated, full)
        }
        print("STATUS_BENCHMARK full_ms=\(fullTimes) status_ms=\(statusTimes)")
    }

    func testDetachedHomeStatusRefreshBenchmark() throws {
        let (buildings, addresses, links) = try fixture(count: 150, units: 1)
        let id = try XCTUnwrap(links.values.first?.first)
        let baseline = try XCTUnwrap(MapLayerManager.buildTownhomeStatusOverlayGeoJSON(
            buildings: buildings, addresses: addresses, orderedAddressIdsByBuilding: links, addressStatuses: [:]))
        var fullTimes: [Double] = []
        var statusTimes: [Double] = []
        for _ in 0..<3 {
            let fullStart = Date()
            let full = MapLayerManager.buildTownhomeStatusOverlayGeoJSON(buildings: buildings, addresses: addresses,
                orderedAddressIdsByBuilding: links, addressStatuses: [id: .talked])
            fullTimes.append(Date().timeIntervalSince(fullStart) * 1000)
            let statusStart = Date()
            let updated = MapLayerManager.updatingTownhomeOverlayStatuses(in: baseline, addressStatuses: [id: .talked])
            statusTimes.append(Date().timeIntervalSince(statusStart) * 1000)
            XCTAssertEqual(updated, full)
        }
        print("DETACHED_STATUS_BENCHMARK full_ms=\(fullTimes) status_ms=\(statusTimes)")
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


}
