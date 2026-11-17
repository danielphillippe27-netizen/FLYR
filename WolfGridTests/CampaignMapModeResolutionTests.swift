import XCTest
@testable import WolfGrid

final class CampaignMapModeResolutionTests: XCTestCase {
    @MainActor
    func testManualPinsUseRoundGeometryAndPreserveStatus() throws {
        let manualID = UUID().uuidString.lowercased()
        let regularID = UUID().uuidString.lowercased()
        for status in ["no_answer", "talked", "hot_lead", "future_seller", "appointment"] {
            let input: [String: Any] = ["type": "FeatureCollection", "features": [
                ["type": "Feature", "id": manualID,
                 "geometry": ["type": "Point", "coordinates": [-79.38, 43.65]],
                 "properties": ["id": manualID, "source": "field_manual_pin", "status": status]],
                ["type": "Feature", "id": regularID,
                 "geometry": ["type": "Point", "coordinates": [-79.381, 43.65]],
                 "properties": ["id": regularID, "source": "campaign", "status": "untouched"]]
            ]]
            let result = try MapLayerManager.convertAddressPointsToCirclePolygons(
                JSONSerialization.data(withJSONObject: input))
            let json = try XCTUnwrap(JSONSerialization.jsonObject(with: result) as? [String: Any])
            let features = try XCTUnwrap(json["features"] as? [[String: Any]])
            let manual = try XCTUnwrap(features.first { $0["id"] as? String == manualID })
            let properties = try XCTUnwrap(manual["properties"] as? [String: Any])
            XCTAssertEqual((manual["geometry"] as? [String: Any])?["type"] as? String, "Polygon")
            XCTAssertEqual(properties["feature_type"] as? String, "manual_pin")
            XCTAssertEqual(properties["status"] as? String, status)
            XCTAssertEqual(properties["id"] as? String, manualID)
            let regular = try XCTUnwrap(features.first { $0["id"] as? String == regularID })
            XCTAssertEqual((regular["geometry"] as? [String: Any])?["type"] as? String, "Polygon")
            XCTAssertNil((regular["properties"] as? [String: Any])?["feature_type"])
        }
    }

    func testParcelOnlyCampaignUsesPropertyMapAndHonors2DChoice() {
        for activeSession in [false, true] {
            XCTAssertEqual(CampaignMapRendererDecision.resolve(
                dataResolved: true, hasRenderableBuildings: false, hasRenderableParcels: true,
                activeSession: activeSession, sessionUses2D: false,
                mapboxAvailable: true, googleAvailable: true
            ), .mapbox3D)
            XCTAssertEqual(CampaignMapRendererDecision.resolve(
                dataResolved: true, hasRenderableBuildings: false, hasRenderableParcels: true,
                activeSession: activeSession, sessionUses2D: false,
                mapboxAvailable: true, googleAvailable: true, preferred2D: true
            ), .google2D)
        }
        XCTAssertEqual(CampaignMapRendererDecision.resolve(
            dataResolved: true, hasRenderableBuildings: false, hasRenderableParcels: true,
            activeSession: false, sessionUses2D: false,
            mapboxAvailable: true, googleAvailable: true, standardMode: true
        ), .google2D)
    }

    @MainActor
    func testCampaignCanOpenBeforeLinkerCompletesButNeverAfterFailure() {
        XCTAssertTrue(NewCampaignScreen.isProvisionMapUsable(status: .pending, phase: .mapReady))
        XCTAssertTrue(NewCampaignScreen.isProvisionMapUsable(status: .pending, phase: .optimizing))
        XCTAssertTrue(NewCampaignScreen.isProvisionMapUsable(status: .ready, phase: nil))
        XCTAssertFalse(NewCampaignScreen.isProvisionMapUsable(status: .pending, phase: .addressesReady))
        XCTAssertFalse(NewCampaignScreen.isProvisionMapUsable(status: .failed, phase: .mapReady))
        XCTAssertFalse(NewCampaignScreen.isProvisionMapUsable(status: .ready, phase: .failed))
    }

    func testStandardAlwaysUsesGoogleBeforeAndDuringSessions() {
        for dataResolved in [false, true] {
            for hasBuildings in [false, true] {
                for activeSession in [false, true] {
                    XCTAssertEqual(CampaignMapRendererDecision.resolve(
                        dataResolved: dataResolved,
                        hasRenderableBuildings: hasBuildings,
                        activeSession: activeSession,
                        sessionUses2D: false,
                        mapboxAvailable: true,
                        googleAvailable: true,
                        standardMode: true
                    ), .google2D)
                }
            }
        }
    }

    func testStandardWithoutGoogleDoesNotFallBackToMapbox() {
        XCTAssertNil(CampaignMapRendererDecision.resolve(
            dataResolved: false,
            hasRenderableBuildings: true,
            activeSession: true,
            sessionUses2D: false,
            mapboxAvailable: true,
            googleAvailable: false,
            standardMode: true
        ))
    }

    func testCampaignRendererWaitsForResolvedBuildingData() {
        XCTAssertNil(CampaignMapRendererDecision.resolve(
            dataResolved: false,
            hasRenderableBuildings: false,
            activeSession: false,
            sessionUses2D: false,
            mapboxAvailable: true,
            googleAvailable: true
        ))
    }

    func testCampaignRendererUsesBuildingAvailabilityOutsideSessions() {
        XCTAssertEqual(CampaignMapRendererDecision.resolve(
            dataResolved: true,
            hasRenderableBuildings: false,
            activeSession: false,
            sessionUses2D: false,
            mapboxAvailable: true,
            googleAvailable: true
        ), .google2D)
        XCTAssertEqual(CampaignMapRendererDecision.resolve(
            dataResolved: true,
            hasRenderableBuildings: true,
            activeSession: false,
            sessionUses2D: false,
            mapboxAvailable: true,
            googleAvailable: true
        ), .mapbox3D)
    }

    func testActiveSessionDefaultsTo3DAndHonors2DOverride() {
        XCTAssertEqual(CampaignMapRendererDecision.resolve(
            dataResolved: true,
            hasRenderableBuildings: false,
            activeSession: true,
            sessionUses2D: false,
            mapboxAvailable: true,
            googleAvailable: true
        ), .mapbox3D)
        XCTAssertEqual(CampaignMapRendererDecision.resolve(
            dataResolved: true,
            hasRenderableBuildings: true,
            activeSession: true,
            sessionUses2D: true,
            mapboxAvailable: true,
            googleAvailable: true
        ), .google2D)
    }

    func testStandardSessionCanExplicitlySwitchTo3DWithoutBuildings() {
        XCTAssertEqual(CampaignMapRendererDecision.resolve(
            dataResolved: false, hasRenderableBuildings: false,
            activeSession: true, sessionUses2D: false,
            mapboxAvailable: true, googleAvailable: true,
            standardMode: true, preferred2D: false
        ), .mapbox3D)
        XCTAssertEqual(CampaignMapRendererDecision.resolve(
            dataResolved: true, hasRenderableBuildings: true,
            activeSession: true, sessionUses2D: false,
            mapboxAvailable: true, googleAvailable: true,
            standardMode: true, preferred2D: true
        ), .google2D)
    }

    func testRendererPreferenceFallsBackWhenProviderIsUnavailable() {
        XCTAssertEqual(CampaignMapRendererDecision.resolve(
            dataResolved: true, hasRenderableBuildings: true,
            activeSession: true, sessionUses2D: false,
            mapboxAvailable: false, googleAvailable: true,
            standardMode: true, preferred2D: false
        ), .google2D)
        XCTAssertNil(CampaignMapRendererDecision.resolve(
            dataResolved: true, hasRenderableBuildings: true,
            activeSession: true, sessionUses2D: false,
            mapboxAvailable: false, googleAvailable: false,
            standardMode: true, preferred2D: true
        ))
    }

    @MainActor
    func testManualPinsKeepIdentityLocationAndStatusIn3DSource() throws {
        let id = UUID().uuidString
        for provenance in ["manual_pin", "field_manual_pin", "manual", "mapbox_reverse_geocode", "client_reverse_geocode"] {
            let input: [String: Any] = [
                "type": "FeatureCollection",
                "features": [[
                    "type": "Feature", "id": id,
                    "geometry": ["type": "Point", "coordinates": [-79.38, 43.65]],
                    "properties": ["id": id, "source": provenance, "status": "talked"]
                ]]
            ]
            let data = try JSONSerialization.data(withJSONObject: input)
            let result = try MapLayerManager.convertAddressPointsToCirclePolygons(data)
            let collection = try XCTUnwrap(JSONSerialization.jsonObject(with: result) as? [String: Any])
            let features = try XCTUnwrap(collection["features"] as? [[String: Any]])
            XCTAssertEqual(features.count, 1)
            let feature = try XCTUnwrap(features.first)
            XCTAssertEqual(feature["id"] as? String, id.lowercased())
            let geometry = try XCTUnwrap(feature["geometry"] as? [String: Any])
            XCTAssertEqual(geometry["type"] as? String, "Polygon")
            let ring = try XCTUnwrap((geometry["coordinates"] as? [[[Double]]])?.first)
            let vertices = ring.dropLast()
            XCTAssertEqual(vertices.map { $0[0] }.reduce(0, +) / Double(vertices.count), -79.38, accuracy: 0.000001)
            XCTAssertEqual(vertices.map { $0[1] }.reduce(0, +) / Double(vertices.count), 43.65, accuracy: 0.000001)
            let properties = try XCTUnwrap(feature["properties"] as? [String: Any])
            XCTAssertEqual(properties["status"] as? String, "talked")
            XCTAssertEqual(properties["source"] as? String, provenance)
        }
    }

    func testManualMarkerUsesStandardRoundHeight() {
        XCTAssertEqual(MapLayerManager.manualPinRenderedHeight, 5.5, accuracy: 0.0001)
    }

    @MainActor
    func testManualPinNumberSitsAtCapHeightAtThePinCoordinate() throws {
        let id = UUID().uuidString
        let payload: [String: Any] = [
            "type": "Feature", "id": id,
            "geometry": ["type": "Point", "coordinates": [-79.38, 43.65]],
            "properties": [
                "id": id, "source": "field_manual_pin", "feature_type": "manual_pin",
                "house_number": "128", "formatted": "128 Main Street",
                "label_anchor_lon": -79.4, "label_anchor_lat": 43.7,
                "label_visibility_mode": "address_mode_only"
            ]
        ]
        let address = try JSONDecoder().decode(AddressFeature.self, from: JSONSerialization.data(withJSONObject: payload))
        let data = try MapLayerManager.buildAddressNumberLabelPointGeoJSON(
            addresses: [address], buildings: [], orderedAddressIdsByBuilding: [:]
        )
        let collection = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        let features = try XCTUnwrap(collection["features"] as? [[String: Any]])
        let feature = try XCTUnwrap(features.first)
        let properties = try XCTUnwrap(feature["properties"] as? [String: Any])
        XCTAssertEqual(properties["house_number_label"] as? String, "128")
        XCTAssertEqual(try XCTUnwrap(properties["label_z_offset"] as? Double), 5.54, accuracy: 0.0001)
        let geometry = try XCTUnwrap(feature["geometry"] as? [String: Any])
        XCTAssertEqual(geometry["coordinates"] as? [Double], [-79.38, 43.65])
    }

    @MainActor
    func testParcelLinkedManualAddressKeepsRoundMarker() throws {
        for parcel in [["has_parcel_link": true], ["parcel_id": "parcel-1"], ["campaign_parcel_id": "parcel-1"]] as [[String: Any]] {
            var properties: [String: Any] = ["id": UUID().uuidString, "source": "manual", "house_number": "44", "label_visibility_mode": "address_mode_only"]
            properties.merge(parcel) { _, new in new }
            let feature: [String: Any] = ["type": "Feature", "properties": properties,
                "geometry": ["type": "Point", "coordinates": [-79.38, 43.65]]]
            let decoded = try JSONDecoder().decode(AddressFeature.self, from: JSONSerialization.data(withJSONObject: feature))
            XCTAssertFalse(MapLayerManager.isManualPinAddressFeature(decoded))
            let input = try JSONSerialization.data(withJSONObject: ["type": "FeatureCollection", "features": [feature]])
            let output = try MapLayerManager.convertAddressPointsToCirclePolygons(input)
            let collection = try XCTUnwrap(JSONSerialization.jsonObject(with: output) as? [String: Any])
            let result = try XCTUnwrap((collection["features"] as? [[String: Any]])?.first)
            XCTAssertEqual((result["geometry"] as? [String: Any])?["type"] as? String, "Polygon")
        }
    }

    @MainActor
    func testSatellitePinFilterExcludesPreloadedAddressesAndKeepsManualPins() throws {
        func feature(source: String, type: String? = nil, label: String = "128 Main Street") throws -> AddressFeature {
            let id = UUID().uuidString
            var properties: [String: Any] = ["id": id, "source": source, "formatted": label, "label_visibility_mode": "address_mode_only"]
            if let type { properties["feature_type"] = type }
            let payload: [String: Any] = ["type": "Feature", "id": id, "properties": properties,
                "geometry": ["type": "Point", "coordinates": [-79.38, 43.65]]]
            return try JSONDecoder().decode(AddressFeature.self, from: JSONSerialization.data(withJSONObject: payload))
        }
        for source in ["overture", "google", "mapbox", "import"] {
            XCTAssertFalse(MapLayerManager.isManualPinAddressFeature(try feature(source: source)))
        }
        for source in ["manual_pin", "field_manual_pin", "manual"] {
            XCTAssertTrue(MapLayerManager.isManualPinAddressFeature(try feature(source: source)))
        }
        XCTAssertTrue(MapLayerManager.isManualPinAddressFeature(try feature(source: "google", type: "field_manual_pin")))
        XCTAssertTrue(MapLayerManager.isManualPinAddressFeature(try feature(source: "", label: "Pinned Home 43.65000, -79.38000")))
    }

    @MainActor
    func testManualPinAndNumberClearHighestOverlappingRoof() throws {
        let id = UUID().uuidString
        let addressJSON: [String: Any] = ["type": "Feature", "id": id,
            "geometry": ["type": "Point", "coordinates": [-79.38, 43.65]],
            "properties": ["id": id, "source": "field_manual_pin", "house_number": "128", "formatted": "128 Main Street"]]
        let address = try JSONDecoder().decode(AddressFeature.self, from: JSONSerialization.data(withJSONObject: addressJSON))
        func building(height: Double, longitude: Double = -79.38) throws -> BuildingFeature {
            let buildingID = UUID().uuidString
            let json: [String: Any] = ["type": "Feature", "id": buildingID,
                "properties": ["id": buildingID, "gers_id": buildingID, "height": height, "height_m": height,
                    "address_ids": [UUID().uuidString]],
                "geometry": ["type": "Polygon", "coordinates": [[
                    [longitude-0.0001,43.6499], [longitude+0.0001,43.6499],
                    [longitude+0.0001,43.6501], [longitude-0.0001,43.6501], [longitude-0.0001,43.6499]
                ]]]]
            return try JSONDecoder().decode(BuildingFeature.self, from: JSONSerialization.data(withJSONObject: json))
        }
        func properties(_ data: Data) throws -> [String: Any] {
            let json = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
            let features = try XCTUnwrap(json["features"] as? [[String: Any]])
            let feature = try XCTUnwrap(features.first { ($0["id"] as? String)?.lowercased() == id.lowercased() })
            return try XCTUnwrap(feature["properties"] as? [String: Any])
        }
        // The 100 m input is clamped to the same 14 m reference used by rendering.
        // Unrelated explicit address IDs must not prevent geometric roof clearance.
        let roofs = try [building(height: 10), building(height: 100)]
        let allRoofs = roofs + [try building(height: 14, longitude: -79.38012), try building(height: 100, longitude: -79.4)]
        let relevantRoofs = MapLayerManager.buildingsRelevantToAddressMarkers(addresses: [address], buildings: allRoofs, orderedAddressIdsByBuilding: [:])
        XCTAssertEqual(relevantRoofs.count, 3)
        XCTAssertEqual(try MapLayerManager.smartAddressMarkerPointCollection(addresses: [address], buildings: relevantRoofs, orderedAddressIdsByBuilding: [:]),
                       try MapLayerManager.smartAddressMarkerPointCollection(addresses: [address], buildings: allRoofs, orderedAddressIdsByBuilding: [:]))
        let marker = try properties(MapLayerManager.smartAddressMarkerPointCollection(
            addresses: [address], buildings: roofs, orderedAddressIdsByBuilding: [:]))
        let label = try properties(MapLayerManager.buildAddressNumberLabelPointGeoJSON(
            addresses: [address], buildings: roofs, orderedAddressIdsByBuilding: [:]))
        let rendered = try properties(MapLayerManager.convertAddressPointsToCirclePolygons(
            MapLayerManager.smartAddressMarkerPointCollection(addresses: [address], buildings: roofs,
                orderedAddressIdsByBuilding: [:])))
        XCTAssertEqual(try XCTUnwrap(rendered["height"] as? Double), 9.05, accuracy: 0.0001)
        XCTAssertEqual(try XCTUnwrap(rendered["min_height"] as? Double), 3.55, accuracy: 0.0001)
        let translation = try XCTUnwrap(marker["manual_pin_translation"] as? [Double])
        XCTAssertEqual(translation[0], 0)
        XCTAssertEqual(translation[1], 0)
        XCTAssertEqual(translation[2] + MapLayerManager.manualPinRenderedHeight, 8.4 + 0.65, accuracy: 0.0001)
        XCTAssertEqual(try XCTUnwrap(label["label_z_offset"] as? Double), 8.4 + 0.65 + 0.04, accuracy: 0.0001)
        let roofEdge = try properties(MapLayerManager.smartAddressMarkerPointCollection(
            addresses: [address], buildings: [building(height: 14, longitude: -79.38012)], orderedAddressIdsByBuilding: [:]))
        let edgeTranslation = try XCTUnwrap(roofEdge["manual_pin_translation"] as? [Double])
        XCTAssertEqual(edgeTranslation[2] + MapLayerManager.manualPinRenderedHeight, 8.4 + 0.65, accuracy: 0.0001)
        let outside = try properties(MapLayerManager.smartAddressMarkerPointCollection(
            addresses: [address], buildings: [building(height: 100, longitude: -79.4)], orderedAddressIdsByBuilding: [:]))
        XCTAssertEqual(outside["manual_pin_translation"] as? [Double], [0, 0, 0])
    }

    @MainActor
    func testRoofClearanceHandlesMissingAndInvalidHeights() {
        for height: Double? in [nil, .nan, .infinity, -1, 0] {
            XCTAssertEqual(MapLayerManager.manualPinBaseElevation(roofHeight: height), 0)
        }
    }

    func testExplicitMapModeWins() {
        XCTAssertEqual(
            CampaignMapMode.resolved(
                explicit: .hybrid,
                hasParcels: false,
                buildingLinkConfidence: 12
            ),
            .hybrid
        )
    }

    func testMissingConfigurationFallsBackToHybrid() {
        XCTAssertEqual(
            CampaignMapMode.resolved(
                explicit: nil,
                hasParcels: nil,
                buildingLinkConfidence: nil
            ),
            .hybrid
        )
    }

    func testNoParcelsAndLowConfidenceStillUsesHybrid() {
        XCTAssertEqual(
            CampaignMapMode.resolved(
                explicit: nil,
                hasParcels: false,
                buildingLinkConfidence: 45
            ),
            .hybrid
        )
    }

    func testParcelsWithModerateConfidenceUsesHybrid() {
        XCTAssertEqual(
            CampaignMapMode.resolved(
                explicit: nil,
                hasParcels: true,
                buildingLinkConfidence: 72
            ),
            .hybrid
        )
    }

    func testPresentationResolutionUsesHybrid() {
        XCTAssertEqual(
            CampaignMapMode.resolvedForPresentation(
                explicit: .hybrid,
                hasParcels: false,
                buildingLinkConfidence: 0,
                provisionPhase: .mapReady
            ),
            .hybrid
        )
    }

    func testCampaignPresentationMapModeUsesHybrid() {
        let campaign = CampaignV2(
            name: "Test Campaign",
            type: .flyer,
            addressSource: .map,
            provisionPhase: .optimized,
            hasParcels: false,
            buildingLinkConfidence: 45,
            mapMode: .hybrid
        )

        XCTAssertEqual(campaign.presentationMapMode, .hybrid)
    }
}
