import XCTest
import MapboxMaps
@testable import WolfGrid

@MainActor
final class AddressLayerVisibilityTests: XCTestCase {
    private var emptyStyle: String {
        "{\"version\":8,\"name\":\"\(UUID().uuidString)\",\"sources\":{},\"layers\":[]}"
    }

    private func loadStyle(on map: MapView) async throws {
        let loaded = expectation(description: "Local Mapbox style loaded")
        var failure: Error?
        map.mapboxMap.loadStyle(emptyStyle) { error in
            failure = error
            loaded.fulfill()
        }
        await fulfillment(of: [loaded], timeout: 10)
        if let failure { throw failure }
    }

    private func assertVisibility(_ visible: Bool, on map: MapView,
                                  file: StaticString = #filePath, line: UInt = #line) {
        for id in [MapLayerManager.addressesLayerId, MapLayerManager.selectedAddressesLayerId] {
            XCTAssertTrue(map.mapboxMap.layerExists(withId: id), file: file, line: line)
            XCTAssertEqual(map.mapboxMap.layerProperty(for: id, property: "visibility").value as? String,
                           visible ? "visible" : "none", file: file, line: line)
        }
    }

    private func addresses(_ count: Int) throws -> Data {
        try JSONSerialization.data(withJSONObject: [
            "type": "FeatureCollection",
            "features": (0..<count).map { number in
                ["type": "Feature", "id": "address-\(number)",
                 "geometry": ["type": "Point", "coordinates": [-79.38 + Double(number) * 0.001, 43.65]],
                 "properties": ["id": "address-\(number)", "status": "untouched"]] as [String: Any]
            }
        ])
    }

    func testLegacyManualPinsUseRoundLayersAcrossModeChanges() async throws {
        let map = MapView(frame: CGRect(x: 0, y: 0, width: 300, height: 400),
                          mapInitOptions: MapInitOptions(styleURI: nil))
        try await loadStyle(on: map)
        let manager = MapLayerManager(mapView: map)
        manager.includeBuildingsLayer = false
        manager.setupAddressesLayer()
        manager.ensureManualPinLayers()
        for visible in [true, false, true] {
            manager.setAddressExtrusionVisibility(isVisible: visible)
            for id in [MapLayerManager.manualPinBaseLayerId, MapLayerManager.manualPinLayerId] {
                let layer = try map.mapboxMap.layer(withId: id, type: FillExtrusionLayer.self)
                XCTAssertEqual(layer.visibility, .constant(.none))
            }
        }
        for property in ["fill-extrusion-color", "fill-extrusion-height", "fill-extrusion-base"] {
            XCTAssertEqual(
                String(describing: map.mapboxMap.layerProperty(for: MapLayerManager.manualPinBaseLayerId, property: property).value),
                String(describing: map.mapboxMap.layerProperty(for: MapLayerManager.addressesLayerId, property: property).value))
        }
    }

    func testTiledParcelsStayBelowExistingTownhomesAfterInstallAndReload() async throws {
        let map = MapView(frame: CGRect(x: 0, y: 0, width: 300, height: 400),
                          mapInitOptions: MapInitOptions(styleURI: nil))
        try await loadStyle(on: map)
        let manager = MapLayerManager(mapView: map)
        manager.setupBuildingsLayer()
        manager.setupTownhomeStatusLayer()
        manager.setupParcelsLayer()
        let manifest = try JSONDecoder().decode(DiamondManifest.self, from: Data("""
        {"campaign_id":"parcel-order","diamond_mode":true,"geometry_provider":"pmtiles",
         "parcel_vector_tile_url_template":"https://canonical-tiles.wolfgrid.invalid/parcels/{z}/{x}/{y}.mvt",
         "parcel_source_layer":"parcels","supports_feature_state":true,
         "supports_differential_state_sync":false,"supports_rep_scope":false}
        """.utf8))
        let provider = VectorTileDiamondGeometryProvider()
        for _ in 0..<2 {
            try await provider.installGeometry(for: manifest.campaignId, manifest: manifest,
                on: map, territoryBoundary: nil)
            let ids = map.mapboxMap.allLayerIdentifiers.map(\.id)
            let building = try XCTUnwrap(ids.firstIndex(of: MapLayerManager.buildingsLayerId))
            let townhome = try XCTUnwrap(ids.firstIndex(of: MapLayerManager.townhomeOverlayLayerId))
            for parcel in [MapLayerManager.parcelsFillLayerId, MapLayerManager.parcelsLineLayerId,
                           VectorTileDiamondGeometryProvider.parcelFillLayerId,
                           VectorTileDiamondGeometryProvider.parcelLineLayerId] {
                let index = try XCTUnwrap(ids.firstIndex(of: parcel))
                XCTAssertLessThan(index, building)
                XCTAssertLessThan(index, townhome)
            }
        }
    }

    func testTemporarySuggestionsReuseRegularPinAndNumberStyles() async throws {
        let map = MapView(frame: CGRect(x: 0, y: 0, width: 300, height: 400),
                          mapInitOptions: MapInitOptions(styleURI: nil))
        try await loadStyle(on: map)
        let manager = MapLayerManager(mapView: map)
        manager.includeBuildingsLayer = false
        manager.setupAddressesLayer()
        // Label setup belongs to the full map installer; seed its public style for this isolated test.
        if !map.mapboxMap.layerExists(withId: MapLayerManager.addressNumbersLayerId) {
            try map.mapboxMap.addSource(GeoJSONSource(id: "test-labels"))
            var label = SymbolLayer(id: MapLayerManager.addressNumbersLayerId, source: "test-labels")
            label.textSize = .constant(14)
            label.textColor = .constant(StyleColor(.white))
            label.textOpacity = .constant(0) // Regular numbers can be faded at zoom 16.
            try map.mapboxMap.addLayer(label)
        }
        try map.mapboxMap.addSource(GeoJSONSource(id: "temporary-pins"))
        try map.mapboxMap.addSource(GeoJSONSource(id: "temporary-labels"))
        try MapLayerManager.installTemporaryAddressLayers(on: map.mapboxMap,
            pinSource: "temporary-pins", labelSource: "temporary-labels",
            pinID: "farm-live-address-pins", labelID: "farm-live-address-numbers")
        for property in ["fill-extrusion-color", "fill-extrusion-height", "fill-extrusion-base"] {
            XCTAssertEqual(String(describing: map.mapboxMap.layerProperty(for: MapLayerManager.addressesLayerId, property: property).value),
                String(describing: map.mapboxMap.layerProperty(for: "farm-live-address-pins", property: property).value))
        }
        for property in ["text-size", "text-color", "text-offset", "text-pitch-alignment"] {
            XCTAssertEqual(String(describing: map.mapboxMap.layerProperty(for: MapLayerManager.addressNumbersLayerId, property: property).value),
                String(describing: map.mapboxMap.layerProperty(for: "farm-live-address-numbers", property: property).value))
        }
        MapTheme.hideBaseMapAddressNumberLayers(on: map.mapboxMap)
        XCTAssertEqual(map.mapboxMap.layerProperty(for: "farm-live-address-numbers", property: "text-opacity").value as? Double, 1)
        XCTAssertEqual(map.mapboxMap.layerProperty(for: "farm-live-address-numbers", property: "visibility").value as? String, "visible")
        manager.setAddressExtrusionVisibility(isVisible: false)
        XCTAssertEqual(map.mapboxMap.layerProperty(for: "farm-live-address-pins", property: "visibility").value as? String, "none")
        manager.setAddressExtrusionVisibility(isVisible: true)
        XCTAssertEqual(map.mapboxMap.layerProperty(for: "farm-live-address-pins", property: "visibility").value as? String, "visible")
        let regular = try MapLayerManager.convertAddressPointsToCirclePolygons(addresses(1), radiusMeters: 2, height: 5.5, segments: 12)
        let temporary = try MapLayerManager.temporaryAddressPinGeometry(addresses(1))
        XCTAssertEqual(try JSONSerialization.jsonObject(with: regular) as? NSDictionary,
                       try JSONSerialization.jsonObject(with: temporary) as? NSDictionary)
    }


    func testBaseMapCleanupPreservesCampaignTileNumberLayers() async throws {
        let map = MapView(frame: CGRect(x: 0, y: 0, width: 300, height: 400),
                          mapInitOptions: MapInitOptions(styleURI: nil))
        try await loadStyle(on: map)
        let mapbox = try XCTUnwrap(map.mapboxMap)
        try mapbox.addSource(GeoJSONSource(id: "label-test-source"))
        for id in ["basemap-house-number", "diamond-addresses-numbers", "diamond-buildings-address-numbers", "farm-live-address-numbers"] {
            try mapbox.addLayer(SymbolLayer(id: id, source: "label-test-source"))
        }
        MapTheme.hideBaseMapBuildingLayers(on: mapbox)
        MapTheme.hideBaseMapAddressNumberLayers(on: mapbox)
        XCTAssertEqual(mapbox.layerProperty(for: "basemap-house-number", property: "visibility").value as? String, "none")
        for id in ["diamond-addresses-numbers", "diamond-buildings-address-numbers", "farm-live-address-numbers"] {
            XCTAssertNotEqual(mapbox.layerProperty(for: id, property: "visibility").value as? String, "none")
        }
    }

    func testBuildingModeSurvivesLateAddressDataAndModeSwitches() async throws {
        let map = MapView(frame: CGRect(x: 0, y: 0, width: 300, height: 400),
                          mapInitOptions: MapInitOptions(styleURI: nil))
        try await loadStyle(on: map)
        let manager = MapLayerManager(mapView: map)
        manager.includeBuildingsLayer = false
        manager.includeAddressesLayer = true // Both families stay installed in the campaign map.
        manager.setAddressExtrusionVisibility(isVisible: false)
        manager.setupAddressesLayer()
        assertVisibility(false, on: map)
        manager.updateAddresses(try addresses(2))
        assertVisibility(false, on: map)

        manager.setAddressExtrusionVisibility(isVisible: true) // Pin mode (or mixed map editing).
        assertVisibility(true, on: map)
        manager.updateAddresses(try addresses(3))
        assertVisibility(true, on: map)

        manager.setAddressExtrusionVisibility(isVisible: false)
        manager.updateAddresses(try addresses(4))
        assertVisibility(false, on: map)
    }

    func testBuildingModeSurvivesStyleReload() async throws {
        let map = MapView(frame: CGRect(x: 0, y: 0, width: 300, height: 400),
                          mapInitOptions: MapInitOptions(styleURI: nil))
        try await loadStyle(on: map)
        let manager = MapLayerManager(mapView: map)
        manager.includeBuildingsLayer = false
        manager.includeAddressesLayer = true
        manager.setAddressExtrusionVisibility(isVisible: false)
        manager.setupAddressesLayer()
        manager.updateAddresses(try addresses(2))
        try await loadStyle(on: map)
        manager.setupAddressesLayer()
        assertVisibility(false, on: map)
        manager.updateAddresses(try addresses(3))
        assertVisibility(false, on: map)
    }
}
