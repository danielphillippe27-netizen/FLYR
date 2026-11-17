import Foundation
@_spi(Experimental) import MapboxMaps
import UIKit
import CoreLocation

// MARK: - Status Colors

/// Shared campaign status palette. Mirrors the web map status config.
enum MapStatusColor {
    static let untouchedLight = UIColor(hex: "#b6d1e6")!  // Pale blue-grey with a visible cool tint (unvisited on light maps)
    static let untouchedDark = UIColor(hex: "#475569")!   // Dark Slate (unvisited on dark maps)
    static var useLightMapBuildingDefault = false
    static var untouched: UIColor {
        useLightMapBuildingDefault ? untouchedLight : untouchedDark
    }
    static var townhomeBase: UIColor {
        untouched
    }
    static let flyerUntouched = UIColor(hex: "#ef4444")!  // Red (flyer unvisited)
    static let touched = UIColor(hex: "#22c55e")!         // Green (visited)
    static let conversations = UIColor(hex: "#22c55e")!   // Green (talked)
    static let lead = UIColor(hex: "#2563eb")!            // Blue (lead)
    static let hotLead = UIColor(hex: "#facc15")!         // Gold (appointment / follow-up)
    static let qrScanned = UIColor(hex: "#8b5cf6")!       // Purple (QR scan)
    static let noOneHome = UIColor(hex: "#f87171")!       // Coral / muted red
    static var doNotKnock: UIColor {
        useLightMapBuildingDefault ? .white : .black
    }
    static let pendingVisited = UIColor(hex: "#f59e0b")!  // Amber
    static let teammateTouched = UIColor(hex: "#166534")! // Dark green
    static let orphan = UIColor(hex: "#9ca3af")!          // Gray

    static let roadPrimary = UIColor(hex: "#64748b")!     // Slate
    static let roadSecondary = UIColor(hex: "#94a3b8")!   // Light Slate
    static let addressMarker = UIColor(hex: "#8b5cf6")!   // Purple
    static let selectedHomeLightMap = UIColor(hex: "#475569")! // Dark Slate
    static let selectedHomeDarkMap = UIColor(hex: "#94a3b8")!  // Light Slate
    static var selectedHome: UIColor {
        useLightMapBuildingDefault ? selectedHomeLightMap : selectedHomeDarkMap
    }
    static var selectedHomeGlow: UIColor {
        useLightMapBuildingDefault ? UIColor(hex: "#334155")! : UIColor(hex: "#cbd5e1")!
    }
}

// MARK: - Map Layer Manager

/// Manages Mapbox layers for buildings, addresses, and roads
/// Mirrors WolfGrid web's MapBuildingsLayer.tsx functionality
@MainActor
final class MapLayerManager {
    
    // MARK: - Layer IDs
    
    static let buildingsSourceId = "buildings-source"
    static let buildingsLayerId = "buildings-extrusion"
    static let buildingsLeadGlowLayerId = "buildings-lead-glow"
    static let buildingsSelectedGlowLayerId = "buildings-selected-glow"
    static let promotedBuildingIdProperty = "promoted_building_id"
    static let townhomeOverlaySourceId = "townhome-status-source"
    static let townhomeOverlayLayerId = "townhome-status-extrusion"
    static let townhomeOutlineLayerId = "townhome-status-outlines"
    static let townhomeSliceOutlineLayerId = "townhome-status-slice-outlines"
    static let townhomeDividerLayerId = "townhome-status-dividers"
    static let townhomeDividerStripLayerId = "townhome-status-divider-strips"
    static let townhomeLeadGlowLayerId = "townhome-status-lead-glow"
    
    /// Web-aligned IDs (campaign-address-points, campaign-address-points-extrusion)
    static let addressesSourceId = "campaign-address-points"
    static let addressesLayerId = "campaign-address-points-extrusion"
    static let selectedAddressesLayerId = "campaign-address-points-selected-extrusion"
    static let addressesLeadGlowLayerId = "campaign-address-points-lead-glow"
    static let manualPinBaseLayerId = "campaign-manual-pins-base-layer"
    static let manualPinLayerId = "campaign-manual-pins-layer"
    static let addressNumbersSourceId = "campaign-address-numbers"
    static let addressHouseIconLayerId = "campaign-address-house-icons-layer"
    static let addressNumbersLayerId = "campaign-address-numbers-layer"
    static let addressLabelHitboxLayerId = "campaign-address-label-hitboxes-layer"
    static let manualAddressPreviewSourceId = "manual-address-preview-source"
    static let manualAddressPreviewLayerId = "manual-address-preview-extrusion"
    static let teammatePresenceSourceId = "campaign-teammate-presence-source"
    static let teammatePresenceCircleLayerId = "campaign-teammate-presence-circles"
    static let teammatePresenceLabelLayerId = "campaign-teammate-presence-labels"
    static let teammatePresenceNameLayerId = "campaign-teammate-presence-names"
    
    static let roadsSourceId = "roads-source"
    static let roadsLayerId = "roads-line"

    static let parcelsSourceId = "campaign-parcels-source"
    static let parcelsFillLayerId = "campaign-parcels-fill"
    static let parcelsLineLayerId = "campaign-parcels-line"
    static let parcelsOverviewMinZoom: Double = 0.0
    static let parcelsOverviewMaxZoom: Double = 24.0
    private static let addressModeMinimumZoom: Double = 0.0
    private static let addressModeMaximumZoom: Double = 24.0
    
    // MARK: - Address markers zoom (3D cylinders + house number labels)
    
    /// Shared layer min zoom for 3D address markers.
    private static let addressMarkersLayerMinZoom: Double = 10.0
    /// Campaign opening can fit the full territory near zoom 11. Keep campaign
    /// footprints visible there so they do not appear to vanish after first paint.
    private static let buildingLayerMinZoom: Double = 10.0
    /// House numbers are only readable at close range; keep them out of overview zooms.
    private static let addressNumbersLayerMinZoom = PropertyAddressLabelPolicy.minimumZoom
    private static let addressHouseIconImageId = "campaign-address-house-emblem"
    // Legacy manual-pin identity remains useful for editing and placement, but
    // every address now uses the standard round marker dimensions.
    static let manualPinRenderedHeight: Double = addressMarkerExtrusionHeight

    /// Minimum rendered building height, reduced by 35% from the previous 8 m floor.
    nonisolated static let defaultBuildingExtrusionHeight: Double = 5.2
    static let maximumBuildingExtrusionHeight: Double = 14.0
    private nonisolated static let buildingExtrusionHeightScale: Double = 0.6
    private static let selectedBuildingHeightScale: Double = 1.0
    private nonisolated static let townhomeOverlayHeightLift: Double = 0.08
    private nonisolated static let townhomeOverlayPlateThickness: Double = 0.045
    private nonisolated static let townhomeDividerLineLift: Double = 0.04
    private static let townhomeOverlayMinimumUnitCount = 2
    private static let addressMarkerExtrusionHeight: Double = 5.5
    private static let addressNumberRoofClearance: Double = 1.35
    static let manualPinRoofClearance: Double = 0.65

    static func manualPinBaseElevation(roofHeight: Double?) -> Double {
        guard let roofHeight, roofHeight.isFinite, roofHeight > 0 else { return 0 }
        return max(0, roofHeight + manualPinRoofClearance - manualPinRenderedHeight)
    }
    private static let interactionBuildingExtrusionHeight: Double = 1.25
    private static let interactionAddressExtrusionHeight: Double = 1.0

    private static var addressMarkerExtrusionHeightExpression: Exp {
        Exp(.max) {
            Exp(.toNumber) {
                Exp(.coalesce) {
                    Exp(.featureState) { "height_m" }
                    Exp(.get) { "height_m" }
                    Exp(.featureState) { "height" }
                    Exp(.get) { "height" }
                    Self.addressMarkerExtrusionHeight
                }
            }
            Self.addressMarkerExtrusionHeight
        }
    }

    private static var addressMarkerExtrusionBaseExpression: Exp {
        Exp(.max) {
            Exp(.toNumber) {
                Exp(.coalesce) {
                    Exp(.featureState) { "min_height" }
                    Exp(.get) { "min_height" }
                    0
                }
            }
            0
        }
    }

    static var buildingExtrusionHeightExpression: Exp {
        Exp(.product) {
            Exp(.min) {
                Exp(.max) {
                    Exp(.toNumber) {
                        Exp(.coalesce) {
                            Exp(.get) { "render_height" }
                            Exp(.get) { "height_m" }
                            Exp(.get) { "height" }
                            Exp(.get) { "min_height" }
                            Self.defaultBuildingExtrusionHeight
                        }
                    }
                    Self.defaultBuildingExtrusionHeight
                }
                Self.maximumBuildingExtrusionHeight
            }
            Self.buildingExtrusionHeightScale
        }
    }

    static var buildingExtrusionMinHeightExpression: Exp {
        Exp(.product) {
            Exp(.max) {
                Exp(.toNumber) {
                    Exp(.coalesce) {
                        Exp(.get) { "min_height" }
                        0.0
                    }
                }
                0.0
            }
            Self.buildingExtrusionHeightScale
        }
    }

    static var buildingExtrusionBaseExpression: Exp {
        Exp(.switchCase) {
            Exp(.lt) {
                Self.buildingExtrusionMinHeightExpression
                Self.buildingExtrusionHeightExpression
            }
            Self.buildingExtrusionMinHeightExpression
            0.0
        }
    }

    private static var isSelectedExpression: Exp {
        Exp(.eq) {
            Exp(.coalesce) {
                Exp(.featureState) { "selected" }
                false
            }
            true
        }
    }

    private static var isSelectedHighlightVisibleExpression: Exp {
        Exp(.all) {
            Self.isSelectedExpression
            Exp(.neq) {
                Exp(.coalesce) {
                    Exp(.featureState) { "suppress_selected_highlight" }
                    false
                }
                true
            }
        }
    }

    private static var visitOwnerExpression: Exp {
        Exp(.coalesce) {
            Exp(.featureState) { "visit_owner" }
            Exp(.get) { "visit_owner" }
            ""
        }
    }

    private static var isTeammateOwnedExpression: Exp {
        Exp(.eq) {
            Self.visitOwnerExpression
            "teammate"
        }
    }

    private static var layerStatusExpression: Exp {
        Exp(.coalesce) {
            Exp(.featureState) { "status" }
            Exp(.get) { "status" }
            Exp(.get) { "address_status" }
            Exp(.get) { "building_status" }
            Exp(.get) { "home_status" }
            "not_visited"
        }
    }

    private static var cardEngagedExpression: Exp {
        Exp(.coalesce) { Exp(.featureState) { "card_engaged" }; Exp(.get) { "card_engaged" }; false }
    }
    private static var digitallyEngagedExpression: Exp {
        Exp(.any) { Self.cardEngagedExpression; Exp(.gt) { Self.scansTotalExpression; 0 } }
    }
    private static var scansTotalExpression: Exp {
        Exp(.coalesce) {
            Exp(.featureState) { "scans_total" }
            Exp(.get) { "scans_total" }
            0
        }
    }

    static var hasTownhomeOverlayExpression: Exp {
        Exp(.eq) {
            Exp(.coalesce) {
                Exp(.featureState) { "has_townhome_overlay" }
                Exp(.get) { "has_townhome_overlay" }
                false
            }
            true
        }
    }

    private static var isSelectedUnvisitedExpression: Exp {
        return Exp(.all) {
            Exp(.not) { Self.cardEngagedExpression }
            Self.isSelectedExpression
            Exp(.lte) {
                Self.scansTotalExpression
                0
            }
            Exp(.match) {
                Self.layerStatusExpression
                ["none", "not_visited", "unvisited", "untouched", "flyer_unvisited"]
                true
                false
            }
        }
    }

    private static var isActiveStatusExpression: Exp {
        Exp(.match) {
            Self.layerStatusExpression
            ["visited", "delivered", "talked", "hot", "conversation", "lead", "future_seller", "hot_lead", "appointment", "follow_up", "no_answer", "do_not_knock", "not_interested", "flyer_unvisited"]
            true
            false
        }
    }

    private static var manualPinFilterExpression: Exp {
        Exp(.all) {
            Exp(.eq) {
                Exp(.geometryType)
                "Polygon"
            }
            Self.manualPinMarkerExpression
        }
    }

    private static var manualPinMarkerExpression: Exp {
        Exp(.any) {
            Exp(.match) {
                Exp(.coalesce) {
                    Exp(.get) { "feature_type" }
                    Exp(.get) { "source" }
                    Exp(.get) { "address_provenance" }
                    ""
                }
                ["manual_pin", "field_manual_pin"]
                true
                false
            }
            Exp(.all) {
                Exp(.eq) {
                    Exp(.coalesce) {
                        Exp(.get) { "source" }
                        ""
                    }
                    "manual"
                }
                // Parcel-linked addresses use the same round marker as live suggestions.
                Exp(.neq) {
                    Exp(.coalesce) { Exp(.get) { "has_parcel_link" }; false }
                    true
                }
                Exp(.eq) { Exp(.coalesce) { Exp(.get) { "parcel_id" }; "" }; "" }
                Exp(.eq) { Exp(.coalesce) { Exp(.get) { "campaign_parcel_id" }; "" }; "" }
                Exp(.neq) {
                    Exp(.coalesce) {
                        Exp(.get) { "has_building_link" }
                        false
                    }
                    true
                }
                Exp(.eq) {
                    Exp(.coalesce) {
                        Exp(.get) { "building_gers_id" }
                        ""
                    }
                    ""
                }
                Exp(.eq) {
                    Exp(.coalesce) {
                        Exp(.get) { "linked_building_id" }
                        ""
                    }
                    ""
                }
                Exp(.eq) {
                    Exp(.coalesce) {
                        Exp(.get) { "public_building_id" }
                        ""
                    }
                    ""
                }
                Exp(.eq) {
                    Exp(.coalesce) {
                        Exp(.get) { "canonical_building_id" }
                        ""
                    }
                    ""
                }
                Exp(.eq) {
                    Exp(.coalesce) {
                        Exp(.get) { "label_visibility_mode" }
                        ""
                    }
                    "address_mode_only"
                }
            }
        }
    }

    private static func isManualPinMarkerProperties(_ properties: [String: Any]) -> Bool {
        let markerValues = [
            properties["feature_type"],
            properties["source"],
            properties["address_provenance"]
        ]
        if markerValues.contains(where: { value in
            guard let raw = value as? String else { return false }
            let normalized = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            return normalized == "manual_pin" || normalized == "field_manual_pin"
        }) {
            return true
        }
        let source = (properties["source"] as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        let hasBuildingLink = properties["has_building_link"] as? Bool
        let buildingIds = [
            properties["building_gers_id"],
            properties["linked_building_id"],
            properties["public_building_id"],
            properties["canonical_building_id"]
        ]
        let hasBuildingIdentifier = buildingIds.contains { value in
            guard let raw = value as? String else { return false }
            return !raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
        let labelMode = (properties["label_visibility_mode"] as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        let hasParcelLink = properties["has_parcel_link"] as? Bool == true ||
            [properties["parcel_id"], properties["campaign_parcel_id"]].contains { value in
                guard let id = value as? String else { return false }
                return !id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            }
        if source == "manual" &&
            !hasParcelLink &&
            hasBuildingLink != true &&
            !hasBuildingIdentifier &&
            labelMode == "address_mode_only" {
            return true
        }

        let formatted = (properties["formatted"] as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
            .replacingOccurrences(of: "_", with: " ")
        return formatted == "pinned home" || formatted?.hasPrefix("pinned home ") == true
    }

    nonisolated static func isManualPinAddressFeature(_ feature: AddressFeature) -> Bool {
        if [
            feature.properties.featureType,
            feature.properties.source
        ]
        .contains(where: { value in
            guard let raw = value else { return false }
            let normalized = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            return normalized == "manual_pin" || normalized == "field_manual_pin"
        }) {
            return true
        }
        let source = feature.properties.source?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        let labelMode = feature.properties.labelVisibilityMode?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        if source == "manual" &&
            feature.properties.hasParcelLink != true &&
            feature.properties.parcelId?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty != false &&
            feature.properties.campaignParcelId?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty != false &&
            feature.properties.hasBuildingLink != true &&
            feature.properties.buildingGersId?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty != false &&
            feature.properties.linkedBuildingId?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty != false &&
            labelMode == "address_mode_only" {
            return true
        }

        let formatted = feature.properties.formatted?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
            .replacingOccurrences(of: "_", with: " ")
        return formatted == "pinned home" || formatted?.hasPrefix("pinned home ") == true
    }

    private static var isSelectedUnvisitedSegmentExpression: Exp {
        return Exp(.all) {
            Self.isSelectedExpression
            Exp(.match) {
                Exp(.coalesce) {
                    Exp(.get) { "segment_status" }
                    "not_visited"
                }
                ["none", "not_visited", "unvisited", "untouched", "flyer_unvisited"]
                true
                false
            }
        }
    }

    static var selectedBuildingExtrusionHeightExpression: Exp {
        Exp(.switchCase) {
            Self.isSelectedHighlightVisibleExpression
            Exp(.product) {
                Self.buildingExtrusionHeightExpression
                Self.selectedBuildingHeightScale
            }
            Self.buildingExtrusionHeightExpression
        }
    }

    static var buildingFillColorExpression: Exp {
        Exp(.switchCase) {
            // Unit overlays own their status; uncovered roof remains neutral.
            Self.hasTownhomeOverlayExpression
            MapStatusColor.townhomeBase
            Exp(.eq) { Self.layerStatusExpression; "do_not_knock" }
            MapStatusColor.doNotKnock
            Self.isTeammateOwnedExpression
            MapStatusColor.teammateTouched

            Exp(.all) {
                Self.isSelectedUnvisitedExpression
                Self.isSelectedHighlightVisibleExpression
            }
            MapStatusColor.selectedHome

            Self.digitallyEngagedExpression
            MapStatusColor.qrScanned

            Exp(.eq) {
                Self.layerStatusExpression
                "hot"
            }
            MapStatusColor.conversations

            Exp(.eq) {
                Self.layerStatusExpression
                "lead"
            }
            MapStatusColor.lead

            Exp(.eq) {
                Self.layerStatusExpression
                "appointment"
            }
            MapStatusColor.hotLead

            Exp(.eq) {
                Self.layerStatusExpression
                "hot_lead"
            }
            MapStatusColor.lead

            Exp(.eq) {
                Self.layerStatusExpression
                "future_seller"
            }
            MapStatusColor.hotLead

            Exp(.eq) {
                Self.layerStatusExpression
                "follow_up"
            }
            MapStatusColor.hotLead

            Exp(.eq) {
                Self.layerStatusExpression
                "flyer_unvisited"
            }
            MapStatusColor.flyerUntouched

            Exp(.eq) {
                Self.layerStatusExpression
                "do_not_knock"
            }
            MapStatusColor.doNotKnock

            Exp(.eq) {
                Self.layerStatusExpression
                "no_answer"
            }
            MapStatusColor.noOneHome

            Exp(.eq) {
                Self.layerStatusExpression
                "pending_visited"
            }
            MapStatusColor.pendingVisited

            Exp(.eq) {
                Self.layerStatusExpression
                "visited"
            }
            Exp(.switchCase) {
                Exp(.eq) {
                    Exp(.coalesce) {
                        Exp(.featureState) { "visit_owner" }
                        Exp(.get) { "visit_owner" }
                        ""
                    }
                    "teammate"
                }
                MapStatusColor.teammateTouched
                MapStatusColor.touched
            }

            Self.hasTownhomeOverlayExpression
            MapStatusColor.townhomeBase

            MapStatusColor.untouched
        }
    }

    private static var townhomeOverlayExtrusionHeightExpression: Exp {
        Exp(.max) {
            Exp(.toNumber) {
                Exp(.coalesce) {
                    Exp(.get) { "overlay_height" }
                    Exp(.get) { "height_m" }
                    Exp(.get) { "height" }
                    Self.defaultBuildingExtrusionHeight + Self.townhomeOverlayHeightLift
                }
            }
            Self.defaultBuildingExtrusionHeight + Self.townhomeOverlayHeightLift
        }
    }

    private static var townhomeOverlayExtrusionBaseExpression: Exp {
        Exp(.coalesce) {
            Exp(.get) { "overlay_base" }
            Self.buildingExtrusionBaseExpression
        }
    }

    private static var townhomeOverlayLineZOffsetExpression: Exp {
        Exp(.coalesce) {
            Exp(.get) { "overlay_height" }
            Exp(.get) { "height_m" }
            Exp(.get) { "height" }
            Self.defaultBuildingExtrusionHeight + Self.townhomeOverlayHeightLift
        }
    }

    private static var townhomeSegmentColorExpression: Exp {
        Exp(.switchCase) {
            Exp(.eq) {
                Exp(.get) { "visit_owner" }
                "teammate"
            }
            MapStatusColor.teammateTouched

            Exp(.eq) {
                Exp(.get) { "segment_status" }
                "do_not_knock"
            }
            MapStatusColor.doNotKnock

            Self.cardEngagedExpression
            MapStatusColor.qrScanned

            Self.isSelectedUnvisitedSegmentExpression
            MapStatusColor.selectedHome

            Exp(.eq) {
                Exp(.get) { "segment_status" }
                "hot"
            }
            MapStatusColor.conversations

            Exp(.eq) {
                Exp(.get) { "segment_status" }
                "lead"
            }
            MapStatusColor.lead

            Exp(.eq) {
                Exp(.get) { "segment_status" }
                "appointment"
            }
            MapStatusColor.hotLead

            Exp(.eq) {
                Exp(.get) { "segment_status" }
                "hot_lead"
            }
            MapStatusColor.lead

            Exp(.eq) {
                Exp(.get) { "segment_status" }
                "future_seller"
            }
            MapStatusColor.hotLead

            Exp(.eq) {
                Exp(.get) { "segment_status" }
                "follow_up"
            }
            MapStatusColor.hotLead

            Exp(.eq) {
                Exp(.get) { "segment_status" }
                "flyer_unvisited"
            }
            MapStatusColor.flyerUntouched

            Exp(.eq) {
                Exp(.get) { "segment_status" }
                "no_answer"
            }
            MapStatusColor.noOneHome

            Exp(.eq) {
                Exp(.get) { "segment_status" }
                "visited"
            }
            Exp(.switchCase) {
                Exp(.eq) {
                    Exp(.get) { "visit_owner" }
                    "teammate"
                }
                MapStatusColor.teammateTouched
                MapStatusColor.touched
            }

            MapStatusColor.untouched
        }
    }

    private static var buildingLinkOpacityExpression: Exp {
        Exp(.switchCase) {
            Self.isSelectedExpression
            1.0

            Exp(.eq) {
                Exp(.coalesce) {
                    Exp(.featureState) { "is_linked" }
                    Exp(.get) { "is_linked" }
                    false
                }
                true
            }
            1.0

            Exp(.eq) {
                Exp(.coalesce) {
                    Exp(.get) { "feature_status" }
                    ""
                }
                "matched"
            }
            1.0

            Exp(.gt) {
                Exp(.toNumber) {
                    Exp(.coalesce) {
                        Exp(.get) { "address_count" }
                        0
                    }
                }
                0
            }
            1.0

            0.5
        }
    }

    /// Opacity vs camera zoom for address circles.
    private static var addressMarkersZoomOpacityExpression: Exp {
        Exp(.interpolate) {
            Exp(.linear)
            Exp(.zoom)
            10.0
            0.75
            11.0
            0.85
            12.8
            0.92
            13.5
            0.92
            14.2
            1.0
        }
    }

    private static var parcelOverviewFillOpacityExpression: Exp {
        Exp(.interpolate) {
            Exp(.linear)
            Exp(.zoom)
            0.0
            Exp(.switchCase) {
                Self.isSelectedExpression
                0.42
                0.035
            }
            12.0
            Exp(.switchCase) {
                Self.isSelectedExpression
                0.42
                0.045
            }
            14.0
            Exp(.switchCase) {
                Self.isSelectedExpression
                0.42
                0.06
            }
            15.2
            Exp(.switchCase) {
                Self.isSelectedExpression
                0.42
                0.10
            }
            16.2
            Exp(.switchCase) {
                Self.isSelectedExpression
                0.42
                Self.isActiveStatusExpression
                0.22
                0.16
            }
            18.0
            Exp(.switchCase) {
                Self.isSelectedExpression
                0.42
                Self.isActiveStatusExpression
                0.16
                0.11
            }
            24.0
            Exp(.switchCase) {
                Self.isSelectedExpression
                0.42
                Self.isActiveStatusExpression
                0.10
                0.07
            }
        }
    }

    private static var parcelOverviewLineOpacityExpression: Exp {
        Exp(.interpolate) {
            Exp(.linear)
            Exp(.zoom)
            0.0
            Exp(.switchCase) {
                Self.isSelectedExpression
                1.0
                0.36
            }
            12.0
            Exp(.switchCase) {
                Self.isSelectedExpression
                1.0
                0.42
            }
            14.0
            Exp(.switchCase) {
                Self.isSelectedExpression
                1.0
                0.46
            }
            15.2
            Exp(.switchCase) {
                Self.isSelectedExpression
                1.0
                0.48
            }
            16.2
            Exp(.switchCase) {
                Self.isSelectedExpression
                1.0
                Self.isActiveStatusExpression
                1.0
                0.78
            }
            18.0
            Exp(.switchCase) {
                Self.isSelectedExpression
                1.0
                Self.isActiveStatusExpression
                0.90
                0.62
            }
            24.0
            Exp(.switchCase) {
                Self.isSelectedExpression
                1.0
                Self.isActiveStatusExpression
                0.75
                0.50
            }
        }
    }

    private static var parcelOverviewLineWidthExpression: Exp {
        Exp(.interpolate) {
            Exp(.linear)
            Exp(.zoom)
            0.0
            Exp(.switchCase) {
                Self.isSelectedExpression
                1.4
                0.42
            }
            12.0
            Exp(.switchCase) {
                Self.isSelectedExpression
                1.65
                0.36
            }
            13.5
            Exp(.switchCase) {
                Self.isSelectedExpression
                1.82
                0.38
            }
            15.0
            Exp(.switchCase) {
                Self.isSelectedExpression
                1.95
                0.45
            }
            16.2
            Exp(.switchCase) {
                Self.isSelectedExpression
                2.04
                0.85
            }
            20.0
            Exp(.switchCase) {
                Self.isSelectedExpression
                2.8
                1.05
            }
            24.0
            Exp(.switchCase) {
                Self.isSelectedExpression
                3.2
                1.15
            }
        }
    }

    private static var addressModeParcelLineWidthExpression: Exp {
        Exp(.interpolate) {
            Exp(.linear)
            Exp(.zoom)
            0.0
            Exp(.switchCase) {
                Self.isSelectedExpression
                1.5
                0.35
            }
            13.2
            Exp(.switchCase) {
                Self.isSelectedExpression
                1.86
                0.35
            }
            15.0
            Exp(.switchCase) {
                Self.isSelectedExpression
                2.0
                0.55
            }
            16.2
            Exp(.switchCase) {
                Self.isSelectedExpression
                2.22
                0.85
            }
            20.0
            Exp(.switchCase) {
                Self.isSelectedExpression
                2.9
                1.15
            }
            24.0
            Exp(.switchCase) {
                Self.isSelectedExpression
                3.3
                1.3
            }
        }
    }

    private static var addressModeParcelFillOpacityExpression: Exp {
        Exp(.switchCase) {
            Self.isSelectedExpression
            0.48
            0.14
        }
    }

    private static var addressModeParcelLineOpacityExpression: Exp {
        Exp(.switchCase) {
            Self.isSelectedExpression
            1.0
            0.72
        }
    }

    private static var diamondParcelOverviewFillOpacityExpression: Exp {
        Exp(.interpolate) {
            Exp(.linear)
            Exp(.zoom)
            10.0
            Exp(.switchCase) {
                Self.isSelectedExpression
                0.42
                0.12
            }
            14.0
            Exp(.switchCase) {
                Self.isSelectedExpression
                0.42
                0.06
            }
            15.2
            Exp(.switchCase) {
                Self.isSelectedExpression
                0.42
                0.10
            }
            17.4
            Exp(.switchCase) {
                Self.isSelectedExpression
                0.42
                Self.isActiveStatusExpression
                0.18
                0.12
            }
            20.0
            Exp(.switchCase) {
                Self.isSelectedExpression
                0.42
                Self.isActiveStatusExpression
                0.14
                0.08
            }
        }
    }

    private static var diamondParcelLineOpacityExpression: Exp {
        Exp(.interpolate) {
            Exp(.linear)
            Exp(.zoom)
            10.0
            Exp(.switchCase) {
                Self.isSelectedExpression
                1.0
                0.62
            }
            14.0
            Exp(.switchCase) {
                Self.isSelectedExpression
                1.0
                0.22
            }
            15.2
            Exp(.switchCase) {
                Self.isSelectedExpression
                1.0
                0.48
            }
            17.4
            Exp(.switchCase) {
                Self.isSelectedExpression
                1.0
                Self.isActiveStatusExpression
                0.9
                0.62
            }
            20.0
            Exp(.switchCase) {
                Self.isSelectedExpression
                1.0
                Self.isActiveStatusExpression
                0.82
                0.5
            }
        }
    }

    private static var parcelLinkedAddressColorExpression: Exp {
        Exp(.switchCase) {
            Exp(.eq) { Self.layerStatusExpression; "do_not_knock" }
            MapStatusColor.doNotKnock
            Self.isTeammateOwnedExpression
            MapStatusColor.teammateTouched

            Self.isSelectedUnvisitedExpression
            MapStatusColor.selectedHome

            Self.digitallyEngagedExpression
            MapStatusColor.qrScanned

            Exp(.match) {
                Self.layerStatusExpression
                ["hot", "talked", "conversation"]
                MapStatusColor.conversations
                ["lead", "hot_lead"]
                MapStatusColor.lead
                ["appointment", "future_seller", "follow_up"]
                MapStatusColor.hotLead
                "flyer_unvisited"
                MapStatusColor.flyerUntouched
                "do_not_knock"
                MapStatusColor.doNotKnock
                "pending_visited"
                MapStatusColor.pendingVisited
                "no_answer"
                MapStatusColor.noOneHome
                "delivered"
                Exp(.switchCase) {
                    Exp(.eq) {
                        Exp(.coalesce) {
                            Exp(.featureState) { "visit_owner" }
                            Exp(.get) { "visit_owner" }
                            ""
                        }
                        "teammate"
                    }
                    MapStatusColor.teammateTouched
                    MapStatusColor.touched
                }
                "visited"
                Exp(.switchCase) {
                    Exp(.eq) {
                        Exp(.coalesce) {
                            Exp(.featureState) { "visit_owner" }
                            Exp(.get) { "visit_owner" }
                            ""
                        }
                        "teammate"
                    }
                    MapStatusColor.teammateTouched
                    MapStatusColor.touched
                }
                MapStatusColor.untouched
            }
        }
    }
    
    /// Opacity vs camera zoom for house number labels.
    private static var addressNumbersZoomOpacityExpression: Exp {
        PropertyAddressLabelPolicy.zoomOpacity
    }

    /// Opacity vs camera zoom for the compact house emblems. They bridge the gap before
    /// the larger address circles and house numbers become useful.
    private static var addressHouseIconsZoomOpacityExpression: Exp {
        Exp(.interpolate) {
            Exp(.linear)
            Exp(.zoom)
            11.8
            0.0
            12.3
            0.9
            14.6
            0.9
            15.3
            0.0
        }
    }

    private static var selectedAddressOpacityExpression: Exp {
        return Exp(.interpolate) {
            Exp(.linear)
            Exp(.zoom)
            11.8
            0.0
            12.2
            Exp(.switchCase) { Self.isSelectedExpression; 0.08; 0.0 }
            12.8
            Exp(.switchCase) { Self.isSelectedExpression; 0.12; 0.0 }
            13.5
            Exp(.switchCase) { Self.isSelectedExpression; 0.16; 0.0 }
            14.2
            Exp(.switchCase) { Self.isSelectedExpression; 0.18; 0.0 }
        }
    }

    private static func leadGlowOpacityExpression(statusKey: String = "status") -> Exp {
        Exp(.switchCase) {
            Exp(.match) {
                Exp(.coalesce) {
                    Exp(.featureState) { statusKey }
                    Exp(.get) { statusKey }
                    "none"
                }
                ["appointment", "future_seller", "follow_up", "hot_lead"]
                true
                false
            }
            0.82

            0.0
        }
    }
    
    // MARK: - Properties
    
    // Source existence crosses the renderer bridge. Share those answers within
    // one synchronous batch; never retain them across a source/style change.
    private var featureStateSourceSnapshot: [String: Bool]?

    func withFeatureStateBatch<T>(_ work: () throws -> T) rethrows -> T {
        if featureStateSourceSnapshot != nil { return try work() }
        featureStateSourceSnapshot = [:]
        defer { featureStateSourceSnapshot = nil }
        return try work()
    }

    private func featureStateSourceExists(_ id: String, on map: MapboxMap) -> Bool {
        if let exists = featureStateSourceSnapshot?[id] { return exists }
        let exists = map.sourceExists(withId: id)
        if featureStateSourceSnapshot != nil { featureStateSourceSnapshot?[id] = exists }
        return exists
    }

    private var farmCycleStyleScope: FarmCycleStyleScope?
    private var farmOriginalPaint: [String: Any] = [:]
    private var farmAppliedPaint: [String: Any] = [:]

    func setFarmCycleStyle(campaignId: String, cycle: Int?, flyer: Bool) {
        let next = cycle.map { FarmCycleStyleScope(id: campaignId.lowercased() + "|" + String($0), defaultStatus: flyer ? "flyer_unvisited" : "not_visited") }
        if farmCycleStyleScope != next {
            farmCycleStyleScope = next
            if next == nil {
                // Cycle outcomes were written only to farm_* renderer keys.
                // Drop their cache entries so all-cycle hydration can write again.
                for id in Array(buildingFeatureStateCache.keys) where buildingFeatureStateCache[id]?["farm_cycle"] != nil {
                    buildingFeatureStateCache[id] = buildingFeatureStateCache[id]?.filter {
                        !$0.key.hasPrefix("farm_") && !FarmCycleStyleScope.stateKeys.contains($0.key)
                    }
                }
                for id in Array(addressFeatureStateCache.keys) where addressFeatureStateCache[id]?["farm_cycle"] != nil {
                    addressFeatureStateCache[id] = addressFeatureStateCache[id]?.filter {
                        !$0.key.hasPrefix("farm_") && !FarmCycleStyleScope.stateKeys.contains($0.key)
                    }
                }
            }
        }
        applyFarmCycleStyle()
    }

    private func applyFarmCycleStyle() {
        guard let mapView, farmCycleStyleScope != nil || !farmOriginalPaint.isEmpty else { return }
        guard let map = mapView.mapboxMap else { return }
        let sources: Set<String> = [Self.buildingsSourceId, Self.addressesSourceId, Self.parcelsSourceId,
            VectorTileDiamondGeometryProvider.buildingSourceId, VectorTileDiamondGeometryProvider.addressSourceId,
            VectorTileDiamondGeometryProvider.parcelSourceId]
        var changed = 0
        for layer in map.allLayerIdentifiers {
            do {
                let properties = try map.layerProperties(for: layer.id)
                guard let source = properties["source"] as? String, sources.contains(source),
                      let paint = properties["paint"] as? [String: Any] else { continue }
                var candidates = paint
                if let filter = properties["filter"] { candidates["filter"] = filter }
                for (property, current) in candidates {
                    let key = layer.id + "|" + property
                    // A theme or layer reinstall can replace an expression. Preserve
                    // that fresh original, not a previously scoped expression.
                    if let applied = farmAppliedPaint[key], NSDictionary(dictionary: ["v": current]).isEqual(to: ["v": applied]) {
                        // Original already retained.
                    } else {
                        farmOriginalPaint[key] = current
                    }
                    let original = farmOriginalPaint[key] ?? current
                    let next = farmCycleStyleScope?.expression(original) ?? original
                    if !NSDictionary(dictionary: ["v": current]).isEqual(to: ["v": next]) {
                        try map.setLayerProperty(for: layer.id, property: property, value: next)
                        changed += 1
                    }
                    farmAppliedPaint[key] = next
                }
            } catch {
                print("❌ [FarmCycleStyle] layer=\(layer.id) error=\(error)")
            }
        }
        if farmCycleStyleScope == nil {
            farmOriginalPaint.removeAll()
            farmAppliedPaint.removeAll()
        }
        if changed > 0 {
            print("🧪 [MAP_DEBUG] farm_cycle_style cycle=\(farmCycleStyleScope?.id ?? "all") properties=\(changed) featureResetWrites=0")
        }
    }

    private weak var mapView: MapView?
    private let featuresService = MapFeaturesService.shared
    private let diamondGeometryProvider = VectorTileDiamondGeometryProvider()
    private var installedDiamondManifest: DiamondManifest?
    private var activeDiamondGeometrySignature: String?
    private var pendingDiamondGeometrySignature: String?
    private var failedDiamondGeometrySignatures: Set<String> = []
    private var desiredDiamondBuildingVisibility = true
    private var desiredDiamondAddressVisibility = true
    private var desiredDiamondAddressNumberVisibility: Bool?
    private var desiredDiamondParcelVisibility: Bool?
    private var desiredAddressModeZoomVisibility = false
    private var lastAppliedDiamondBuildingVisibility: Bool?
    private var lastAppliedDiamondAddressVisibility: Bool?
    private var lastAppliedDiamondAddressNumberVisibility: Bool?
    private var lastAppliedDiamondParcelVisibility: Bool?
    private var diamondTerritoryBoundary: GeoJSONObject?
    private var diamondTerritoryBoundarySignature = "none"
    private var cachedTownhomeOverlayData: Data?
    private var cachedTownhomeStatusInputSignature: Int?
    private var townhomeOverlayAddressIds: [UUID] = []
    private var cachedTownhomeGeometrySignature: Int?
    private var cachedTownhomeContext: TownhomePreparationContext?
    private var cachedTownhomeBounds: SessionMapBounds?
    private var townhomeViewportTask: Task<Void, Never>?
    private var townhomeViewportRequestID: UUID?
    private var latestTownhomeStatuses: [UUID: AddressStatus] = [:]
    private var latestTownhomeRows: [UUID: AddressStatusRow] = [:]
    private var latestTownhomeUser: UUID?
    private var latestTownhomeCovered: Set<UUID> = []
    private var cardEngagementRows: [BusinessCardEngagement] = []
    private var cardBuildingIdentifiersByAddress: [UUID: Set<String>] = [:]
    private var buildingFeatureStateCache: [String: [String: Any]] = [:]
    private var addressFeatureStateCache: [String: [String: Any]] = [:]
    private var parcelIdsByAddressId: [String: [String]] = [:]
    private var parcelSelectionCache: Set<String> = []
    private var currentAddressIDsByParcel: [String: Set<UUID>]?

    func updateParcelAddressLinks(_ links: [String: [String]]) {
        guard currentAddressIDsByParcel == nil || parcelIdsByAddressId != links else { return }
        currentAddressIDsByParcel = Self.parcelTapAddressIndex(links)
        // The first relationship snapshot has no old parcel state to reset or
        // saved address state to replay. Keep the tap index, but avoid building
        // whole-farm change and ownership sets during initial map opening.
        if parcelIdsByAddressId.isEmpty && parcelSelectionCache.isEmpty && addressFeatureStateCache.isEmpty {
            parcelIdsByAddressId = links
            return
        }
        let affected = Self.changedParcelLinkIDs(previous: parcelIdsByAddressId, next: links)
        let requiringReset = Self.parcelLinkIDsRequiringReset(previous: parcelIdsByAddressId, next: links,
                                                            selected: parcelSelectionCache)
        parcelIdsByAddressId = links
        guard let mapView else { return }
        // Build ownership once. Scanning every home's links for each affected
        // parcel made a large farm's first source update quadratic.
        let ownedParcels = Set(links.values.joined())
        var cleared: [String: Any] = ["status": "not_visited", "scans_total": 0, "qr_scanned": false,
                                    "visit_owner": "", "selected": false]
        if let scope = farmCycleStyleScope { cleared = scope.stamp(cleared) }
        for id in requiringReset {
            if !ownedParcels.contains(id) { parcelSelectionCache.remove(id) }
            cleared["selected"] = parcelSelectionCache.contains(id)
            applyParcelFeatureState(featureId: id, state: cleared, mapView: mapView)
            applyParcelFeatureState(featureId: "parcel:" + id, state: cleared, mapView: mapView)
        }
        // Relationship changes do not reset the vector sources. Replay only the
        // affected parcels, including all remaining owners of a shared parcel.
        for (addressId, parcels) in links {
            guard let state = addressFeatureStateCache[addressId] else { continue }
            for parcelId in parcels where affected.contains(parcelId) {
                applyParcelFeatureState(featureId: parcelId, state: state, mapView: mapView)
                applyParcelFeatureState(featureId: "parcel:" + parcelId, state: state, mapView: mapView)
            }
        }
    }

    /// Tile properties stay immutable after a correction. Taps must use the
    /// same effective relationship index as parcel selection and colouring.
    static func parcelTapAddressIndex(_ links: [String: [String]]) -> [String: Set<UUID>] {
        var result: [String: Set<UUID>] = [:]
        for (address, parcels) in links {
            guard let id = UUID(uuidString: address) else { continue }
            for parcel in parcels {
                result[normalizedParcelTapID(parcel), default: []].insert(id)
            }
        }
        return result
    }

    private static func normalizedParcelTapID(_ id: String) -> String {
        let key = id.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return key.hasPrefix("parcel:") ? String(key.dropFirst(7)) : key
    }

    /// Fresh parcels already have the style's default state. Only previously
    /// owned/selected parcels can contain stale state that needs clearing.
    static func parcelLinkIDsRequiringReset(previous: [String: [String]], next: [String: [String]],
                                           selected: Set<String>) -> Set<String> {
        changedParcelLinkIDs(previous: previous, next: next)
            .intersection(Set(previous.values.joined()).union(selected))
    }

    static func changedParcelLinkIDs(previous: [String: [String]], next: [String: [String]]) -> Set<String> {
        var affected = Set<String>()
        for address in Set(previous.keys).union(next.keys) where Set(previous[address] ?? []) != Set(next[address] ?? []) {
            affected.formUnion(previous[address] ?? [])
            affected.formUnion(next[address] ?? [])
        }
        return affected
    }

    func linkManualPinToParcel(addressId: UUID, parcelIds: [String]) {
        let addressKey = addressId.uuidString.lowercased()
        let ids = Array(Set(parcelIds.map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
            .filter { !$0.isEmpty })).sorted()
        var links = parcelIdsByAddressId
        links[addressKey] = ids.isEmpty ? nil : ids
        updateParcelAddressLinks(links)
    }

    func restorePlacedAddressState(addressId: UUID, defaultStatus: String) {
        let key = addressId.uuidString.lowercased()
        if let state = addressFeatureStateCache[key], let mapView {
            applyAddressFeatureState(featureId: key, state: state, mapView: mapView, logSuccess: false)
        } else { updateAddressState(addressId: key, status: defaultStatus, scansTotal: 0) }
    }

    func updatePlacedBuildingLink(identifier: String, addressIDs: [UUID]) {
        let key = identifier.lowercased()
        var state = buildingFeatureStateCache[key] ?? [:]
        state["is_linked"] = !addressIDs.isEmpty
        if let id = addressIDs.first, let address = addressFeatureStateCache[id.uuidString.lowercased()] {
            for field in ["status", "scans_total", "qr_scanned", "visit_owner"] { state[field] = address[field] }
        } else if addressIDs.isEmpty {
            state["status"] = "not_visited"; state["scans_total"] = 0
            state["qr_scanned"] = false; state["visit_owner"] = ""
        }
        if let scope = farmCycleStyleScope { state = scope.stamp(state) }
        buildingFeatureStateCache[key] = state
        if let mapView { applyBuildingFeatureState(featureId: key, state: state, mapView: mapView, logSuccess: false) }
    }

    private var townhomeOverlayFeatureIdsByBuildingIdentifier: [String: Set<String>] = [:]
    private var selectedTownhomeAddressByBuilding: [String: String] = [:]
    private var townhomeOverlayBaseStateBuildingIdentifiers: Set<String> = []
    
    /// When false, 3D building extrusion layer is not added (campaign map shows flat map + addresses/roads only).
    var includeBuildingsLayer: Bool = true

    /// Legacy default visibility; address layers stay installed for mode switching.
    var includeAddressesLayer: Bool = true

    // Keep the selected display mode through source refreshes and style reloads.
    // Installation flags cannot represent visibility: both layer families are installed.
    private var desiredAddressExtrusionVisibility: Bool?
    private var addressExtrusionsVisible: Bool {
        desiredAddressExtrusionVisibility ?? includeAddressesLayer
    }

    func setAddressExtrusionVisibility(isVisible: Bool) {
        desiredAddressExtrusionVisibility = isVisible
        applyAddressExtrusionVisibilityIfNeeded()
    }

    /// When false, campaign roads are still loaded into the source but we skip the visual overlay so
    /// the base map's native road styling stays unchanged.
    var showRoadOverlay: Bool = true

    var onDiamondGeometryInstallFailed: ((String, String) -> Void)?

    // Status filters
    var showQrScanned = true
    var showConversations = true
    var showTouched = true
    var showUntouched = true
    var showOrphans = true
    private var lastBuildingsSourceSignature: Int?
    private var lastBuildingsInputSignature: Int?
    private var lastTownhomeOverlaySignature: Int?
#if DEBUG
    private var lastTownhomeOverlayRenderedUnitCounts: [String: Int] = [:]
#endif
    private var lastAddressesSourceSignature: Int?
    private var lastRoadsSourceSignature: Int?
    private var lastParcelsSourceSignature: Int?
    private var lastParcelsInputSignature: Int?
    private var cachedAddressPointSignature: Int?
    private var cachedAddressPolygonData: Data?
    private var lastAddressNumbersSourceSignature: Int?
    private var lastAddressNumbersVisible: Bool?
    private var lastTeammatePresenceSignature: Int?
    private var teammateWolfRenderers: [UUID: WolfyMapPrototypeRenderer] = [:]
    private var isInteractionQualityModeActive = false
    
    // MARK: - Init
    
    init(mapView: MapView) {
        self.mapView = mapView
    }
    
    // MARK: - Setup All Layers
    
    /// Set up all map layers (buildings if enabled, addresses, roads)
    func setupLayers() {
        defer { applyFarmCycleStyle() }
        coverageOriginalColors.removeAll()
        resetSourceSignaturesForStyleReload()

        if includeBuildingsLayer {
            setupBuildingsLayer()
            setupTownhomeStatusLayer()
        }
        setupRoadsLayer()
        setupParcelsLayer()
        setupAddressesLayer()
        setupManualPinLayer()
        setupAddressNumbersLayer()
        setupAddressLabelHitboxLayer()
        setupManualAddressPreviewLayer()
        setupTeammatePresenceLayer()
        setupLighting()
        setCoverageMode(coverageModeEnabled)
    }

    private func resetSourceSignaturesForStyleReload() {
        lastBuildingsSourceSignature = nil
        lastBuildingsInputSignature = nil
        lastTownhomeOverlaySignature = nil
        cachedTownhomeGeometrySignature = nil
        cancelTownhomeViewportPreparation()
        cachedTownhomeContext = nil
        cachedTownhomeBounds = nil
        cachedTownhomeOverlayData = nil
        cachedTownhomeStatusInputSignature = nil
        townhomeOverlayAddressIds = []
#if DEBUG
        lastTownhomeOverlayRenderedUnitCounts = [:]
#endif
        lastAddressesSourceSignature = nil
        lastRoadsSourceSignature = nil
        lastParcelsSourceSignature = nil
        lastParcelsInputSignature = nil
        lastAddressNumbersSourceSignature = nil
        lastAddressNumbersVisible = nil
        lastTeammatePresenceSignature = nil
        // A Mapbox style reload drops custom vector-tile sources/layers even if the manifest did not change.
        installedDiamondManifest = nil
        activeDiamondGeometrySignature = nil
        lastAppliedDiamondBuildingVisibility = nil
        lastAppliedDiamondAddressVisibility = nil
        lastAppliedDiamondAddressNumberVisibility = nil
        lastAppliedDiamondParcelVisibility = nil
    }
    
    // MARK: - Buildings Layer (Fill Extrusion)
    
    /// Set up the 3D buildings fill-extrusion layer
    func setupBuildingsLayer() {
        guard let mapView = mapView else { return }
        
        // Add empty GeoJSON source
        var source = GeoJSONSource(id: Self.buildingsSourceId)
        source.data = .featureCollection(FeatureCollection(features: []))
        
        // Enable promoteId for setFeatureState (real-time updates). Campaign
        // bundles can identify footprints by public id, row id, or GERS id; the
        // source update normalizes those aliases into this property.
        source.promoteId2 = .constant(Self.promotedBuildingIdProperty)
        
        do {
            try mapView.mapboxMap.addSource(source)
            print("✅ [MapLayer] Added buildings source")
        } catch {
            print("❌ [MapLayer] Error adding buildings source: \(error)")
            return
        }
        
        // Create fill-extrusion layer
        var layer = FillExtrusionLayer(id: Self.buildingsLayerId, source: Self.buildingsSourceId)
        
        layer.fillExtrusionColor = .expression(Self.buildingFillColorExpression)
        
        layer.fillExtrusionHeight = .expression(Self.selectedBuildingExtrusionHeightExpression)
        layer.fillExtrusionColorTransition = StyleTransition(duration: 0.18, delay: 0)
        layer.fillExtrusionHeightTransition = StyleTransition(duration: 0.18, delay: 0)
        
        // Base at ground level
        layer.fillExtrusionBase = .expression(Self.buildingExtrusionBaseExpression)
        
        // Mapbox iOS rejects data expressions on fill-extrusion-opacity. Keep
        // opacity constant and let the color expression carry status/selection.
        layer.fillExtrusionOpacity = .constant(1.0)
        
        MapTheme.configureExtrusionDepth(&layer)
        
        layer.minZoom = Self.buildingLayerMinZoom
        
        // Only polygons (defense in depth: avoid FillBucket LineString errors)
        layer.filter = Exp(.match) {
            Exp(.geometryType)
            "Polygon"
            true
            "MultiPolygon"
            true
            false
        }
        
        do {
            try mapView.mapboxMap.addLayer(layer)
            print("✅ [MapLayer] Added buildings fill-extrusion layer")
        } catch {
            print("❌ [MapLayer] Error adding buildings layer: \(error)")
        }

        var selectedGlowLayer = LineLayer(id: Self.buildingsSelectedGlowLayerId, source: Self.buildingsSourceId)
        selectedGlowLayer.lineColor = .constant(StyleColor(MapStatusColor.selectedHomeGlow))
        selectedGlowLayer.lineWidth = .expression(
            Exp(.interpolate) {
                Exp(.linear)
                Exp(.zoom)
                12
                1.2
                16
                3.0
                20
                5.0
            }
        )
        selectedGlowLayer.lineBlur = .constant(4.0)
        // Selection is shown by recoloring the extrusion; keep footprint outlines silent.
        selectedGlowLayer.lineOpacity = .constant(0.0)
        selectedGlowLayer.lineOpacityTransition = StyleTransition(duration: 0.2, delay: 0)
        selectedGlowLayer.minZoom = Self.buildingLayerMinZoom
        selectedGlowLayer.filter = layer.filter

        do {
            try mapView.mapboxMap.addLayer(selectedGlowLayer, layerPosition: .above(Self.buildingsLayerId))
            print("✅ [MapLayer] Added selected building glow layer")
        } catch {
            print("❌ [MapLayer] Error adding selected building glow layer: \(error)")
        }

        // Lead status is communicated by the building fill color itself. Avoid a separate
        // always-on line layer so highlighted homes stay clean unless selected.
    }

    /// Set up a townhouse-only overlay layer that can render mixed per-unit statuses
    /// on top of a single building footprint.
    func setupTownhomeStatusLayer() {
        guard let mapView = mapView else { return }

        var source = GeoJSONSource(id: Self.townhomeOverlaySourceId)
        source.data = .featureCollection(FeatureCollection(features: []))

        do {
            try mapView.mapboxMap.addSource(source)
        } catch {
            print("❌ [MapLayer] Error adding townhouse overlay source: \(error)")
            return
        }

        var layer = FillExtrusionLayer(id: Self.townhomeOverlayLayerId, source: Self.townhomeOverlaySourceId)
        layer.fillExtrusionColor = .expression(Self.townhomeSegmentColorExpression)
        layer.fillExtrusionHeight = .expression(Self.townhomeOverlayExtrusionHeightExpression)
        layer.fillExtrusionBase = .expression(Self.townhomeOverlayExtrusionBaseExpression)
        // Townhome segments must render as their actual status color. A translucent
        // plate blends red/coral statuses into the green building underneath.
        layer.fillExtrusionOpacity = .constant(1.0)
        // Keep shared townhouse edges nearly square so neighboring status
        // segments do not reveal gaps, while still softening the outer silhouette.
        MapTheme.configureExtrusionDepth(&layer, edgeRadius: 0.12)
        layer.minZoom = Self.buildingLayerMinZoom
        layer.filter = Self.townhomeOverlayFilter(
            showConversations: true,
            showTouched: true,
            showUntouched: true
        )

        do {
            try mapView.mapboxMap.addLayer(layer)
            print("✅ [MapLayer] Added townhouse overlay layer")
        } catch {
            print("❌ [MapLayer] Error adding townhouse overlay layer: \(error)")
            return
        }

        var sliceOutlineLayer = LineLayer(id: Self.townhomeSliceOutlineLayerId, source: Self.townhomeOverlaySourceId)
        sliceOutlineLayer.lineColor = .constant(StyleColor(UIColor.black))
        sliceOutlineLayer.lineWidth = .expression(
            Exp(.interpolate) {
                Exp(.linear)
                Exp(.zoom)
                12
                1.8
                16
                2.8
                20
                4.0
            }
        )
        sliceOutlineLayer.lineOpacity = .constant(0.0)
        sliceOutlineLayer.lineEmissiveStrength = .constant(1.0)
        sliceOutlineLayer.lineElevationReference = .constant(.ground)
        sliceOutlineLayer.lineZOffset = .expression(Self.townhomeOverlayLineZOffsetExpression)
        sliceOutlineLayer.lineJoin = .constant(.round)
        sliceOutlineLayer.lineCap = .constant(.round)
        sliceOutlineLayer.minZoom = Self.buildingLayerMinZoom
        sliceOutlineLayer.filter = Self.townhomeOverlayFilter(
            showConversations: true,
            showTouched: true,
            showUntouched: true
        )

        do {
            try mapView.mapboxMap.addLayer(sliceOutlineLayer, layerPosition: .above(Self.townhomeOverlayLayerId))
            print("✅ [MapLayer] Added townhouse slice outline layer")
        } catch {
            print("❌ [MapLayer] Error adding townhouse slice outline layer: \(error)")
        }

        var dividerStripLayer = FillExtrusionLayer(id: Self.townhomeDividerStripLayerId, source: Self.townhomeOverlaySourceId)
        dividerStripLayer.fillExtrusionColor = .constant(StyleColor(UIColor.black))
        dividerStripLayer.fillExtrusionHeight = .expression(Self.townhomeOverlayExtrusionHeightExpression)
        dividerStripLayer.fillExtrusionBase = .expression(Self.townhomeOverlayExtrusionBaseExpression)
        dividerStripLayer.fillExtrusionOpacity = .constant(0.0)
        dividerStripLayer.fillExtrusionVerticalGradient = .constant(false)
        dividerStripLayer.minZoom = Self.buildingLayerMinZoom
        dividerStripLayer.filter = Self.townhomeDividerStripFilter()

        do {
            try mapView.mapboxMap.addLayer(dividerStripLayer, layerPosition: .above(Self.townhomeOverlayLayerId))
            print("✅ [MapLayer] Added townhouse divider strip layer")
        } catch {
            print("❌ [MapLayer] Error adding townhouse divider strip layer: \(error)")
        }

        var dividerLayer = LineLayer(id: Self.townhomeDividerLayerId, source: Self.townhomeOverlaySourceId)
        dividerLayer.lineColor = .constant(StyleColor(UIColor(white: 0.02, alpha: 1.0)))
        dividerLayer.lineWidth = .expression(
            Exp(.interpolate) {
                Exp(.linear)
                Exp(.zoom)
                12
                1.0
                16
                1.6
                20
                2.2
            }
        )
        dividerLayer.lineBlur = .constant(0.25)
        dividerLayer.lineOpacity = .constant(0.0)
        dividerLayer.lineEmissiveStrength = .constant(0.35)
        dividerLayer.lineElevationReference = .constant(.ground)
        dividerLayer.lineZOffset = .expression(Self.townhomeOverlayLineZOffsetExpression)
        dividerLayer.lineJoin = .constant(.round)
        dividerLayer.lineCap = .constant(.butt)
        dividerLayer.minZoom = Self.buildingLayerMinZoom
        dividerLayer.filter = Self.townhomeDividerFilter()

        do {
            try mapView.mapboxMap.addLayer(dividerLayer, layerPosition: .above(Self.townhomeDividerStripLayerId))
            print("✅ [MapLayer] Added townhouse divider layer")
        } catch {
            print("❌ [MapLayer] Error adding townhouse divider layer: \(error)")
        }
    }
    
    // MARK: - Roads Layer (Line)
    
    /// Set up the roads line layer
    func setupRoadsLayer() {
        guard let mapView = mapView else { return }
        
        // Add empty GeoJSON source
        var source = GeoJSONSource(id: Self.roadsSourceId)
        source.data = .featureCollection(FeatureCollection(features: []))
        
        do {
            try mapView.mapboxMap.addSource(source)
            print("✅ [MapLayer] Added roads source")
        } catch {
            print("❌ [MapLayer] Error adding roads source: \(error)")
            return
        }
        
        guard showRoadOverlay else {
            print("ℹ️ [MapLayer] Road overlay hidden; campaign roads remain loaded in source only")
            return
        }

        // Create line layer
        var layer = LineLayer(id: Self.roadsLayerId, source: Self.roadsSourceId)
        
        // Road color based on class
        layer.lineColor = .expression(
            Exp(.match) {
                Exp(.get) { "class" }
                // Primary roads
                ["primary", "secondary", "tertiary"]
                MapStatusColor.roadPrimary
                // Default
                MapStatusColor.roadSecondary
            }
        )
        
        // Road width based on class
        layer.lineWidth = .expression(
            Exp(.match) {
                Exp(.get) { "class" }
                ["primary"]
                4.0
                ["secondary"]
                3.0
                ["tertiary"]
                2.5
                // Default
                2.0
            }
        )
        
        layer.lineCap = .constant(.round)
        layer.lineJoin = .constant(.round)
        layer.minZoom = 12
        
        do {
            if includeBuildingsLayer {
                try mapView.mapboxMap.addLayer(layer, layerPosition: .below(Self.buildingsLayerId))
            } else {
                try mapView.mapboxMap.addLayer(layer)
            }
            print("✅ [MapLayer] Added roads line layer")
        } catch {
            print("❌ [MapLayer] Error adding roads layer: \(error)")
        }
    }

    // MARK: - Parcels Layer (GeoJSON Fill)

    func setupParcelsLayer() {
        guard let mapView = mapView else { return }

        var source = GeoJSONSource(id: Self.parcelsSourceId)
        source.data = .featureCollection(FeatureCollection(features: []))
        source.promoteId2 = .constant("parcel_id")

        do {
            try mapView.mapboxMap.addSource(source)
            print("✅ [MapLayer] Added parcels source")
        } catch {
            print("❌ [MapLayer] Error adding parcels source: \(error)")
            return
        }

        var fillLayer = FillLayer(id: Self.parcelsFillLayerId, source: Self.parcelsSourceId)
        fillLayer.fillColor = .expression(Self.parcelLinkedAddressColorExpression)
        fillLayer.fillOpacity = .expression(Self.parcelOverviewFillOpacityExpression)
        fillLayer.fillAntialias = .constant(false)
        fillLayer.minZoom = Self.parcelsOverviewMinZoom
        fillLayer.maxZoom = Self.parcelsOverviewMaxZoom
        fillLayer.filter = Exp(.match) {
            Exp(.geometryType)
            "Polygon"
            true
            "MultiPolygon"
            true
            false
        }

        do {
            let layerIds = Set(mapView.mapboxMap.allLayerIdentifiers.map(\.id))
            if layerIds.contains(Self.buildingsLayerId) {
                try mapView.mapboxMap.addLayer(fillLayer, layerPosition: .below(Self.buildingsLayerId))
            } else if layerIds.contains(Self.addressesLayerId) {
                try mapView.mapboxMap.addLayer(fillLayer, layerPosition: .below(Self.addressesLayerId))
            } else {
                try mapView.mapboxMap.addLayer(fillLayer)
            }
            print("✅ [MapLayer] Added parcels fill layer")
        } catch {
            print("❌ [MapLayer] Error adding parcels fill layer: \(error)")
        }

        var lineLayer = LineLayer(id: Self.parcelsLineLayerId, source: Self.parcelsSourceId)
        lineLayer.lineColor = .expression(Self.parcelLinkedAddressColorExpression)
        lineLayer.lineOpacity = .expression(Self.parcelOverviewLineOpacityExpression)
        lineLayer.lineWidth = .expression(
            Self.parcelOverviewLineWidthExpression
        )
        lineLayer.minZoom = Self.parcelsOverviewMinZoom
        lineLayer.maxZoom = Self.parcelsOverviewMaxZoom
        lineLayer.filter = fillLayer.filter

        do {
            let layerIds = Set(mapView.mapboxMap.allLayerIdentifiers.map(\.id))
            if layerIds.contains(Self.parcelsFillLayerId) {
                try mapView.mapboxMap.addLayer(lineLayer, layerPosition: .above(Self.parcelsFillLayerId))
            } else {
                try mapView.mapboxMap.addLayer(lineLayer)
            }
            print("✅ [MapLayer] Added parcels outline layer")
        } catch {
            print("❌ [MapLayer] Error adding parcels outline layer: \(error)")
        }
    }

    // MARK: - Addresses Layer (3D Circle Extrusions)
    
    /// Set up the addresses layer as 3D circle polygons (web-aligned layer IDs preserved for compatibility).
    func setupAddressesLayer() {
        guard let mapView = mapView else { return }
        
        // Add empty GeoJSON source (promoteId so we can use setFeatureState for status colors)
        addressOverlayFeatureIDs.removeAll()
        var source = GeoJSONSource(id: Self.addressesSourceId)
        source.data = .featureCollection(FeatureCollection(features: []))
        source.promoteId2 = .constant("id")
        
        do {
            try mapView.mapboxMap.addSource(source)
            print("✅ [MapLayer] Added addresses source (\(Self.addressesSourceId))")
        } catch {
            print("❌ [MapLayer] Error adding addresses source: \(error)")
            return
        }
        
        // Always add the layer so it exists for visibility toggling (includeAddressesLayer is only for default visibility;
        // if we skip adding when false, the layer can be missing if updateLayerVisibility ran before style loaded).
        
        // Create fill-extrusion layer for address points; color by feature-state (status / scans_total)
        // Support both normalized layer status (hot, visited, not_visited) and raw API status (talked, no_answer, etc.)
        // Selection is a subtle overlay, not the base fill, so state changes remain visible while selected.
        var layer = FillExtrusionLayer(id: Self.addressesLayerId, source: Self.addressesSourceId)
        layer.fillExtrusionColor = .expression(
            Exp(.switchCase) {
                Exp(.eq) { Exp(.coalesce) { Exp(.featureState) { "edit_selected" }; false }; true }
                UIColor.white
                Exp(.eq) { Self.layerStatusExpression; "do_not_knock" }
                MapStatusColor.doNotKnock
                Self.isTeammateOwnedExpression
                MapStatusColor.teammateTouched

                Self.digitallyEngagedExpression
                MapStatusColor.qrScanned
                // Blue: conversation / talked (normalized "hot" or raw)
                Exp(.eq) {
                    Exp(.coalesce) {
                        Exp(.featureState) { "status" }
                        Exp(.get) { "status" }
                        "not_visited"
                    }
                    "hot"
                }
                MapStatusColor.conversations
                Exp(.eq) {
                    Exp(.coalesce) {
                        Exp(.featureState) { "status" }
                        Exp(.get) { "status" }
                        "not_visited"
                    }
                    "lead"
                }
                MapStatusColor.lead
                Exp(.eq) {
                    Exp(.coalesce) {
                        Exp(.featureState) { "status" }
                        Exp(.get) { "status" }
                        "not_visited"
                    }
                    "talked"
                }
                MapStatusColor.conversations
                Exp(.eq) {
                    Exp(.coalesce) {
                        Exp(.featureState) { "status" }
                        Exp(.get) { "status" }
                        "not_visited"
                    }
                    "appointment"
                }
                MapStatusColor.hotLead
                Exp(.eq) {
                    Exp(.coalesce) {
                        Exp(.featureState) { "status" }
                        Exp(.get) { "status" }
                        "not_visited"
                    }
                    "hot_lead"
                }
                MapStatusColor.lead
                // Do not knock: gray (distinct from visited green)
                Exp(.eq) {
                    Exp(.coalesce) {
                        Exp(.featureState) { "status" }
                        Exp(.get) { "status" }
                        "not_visited"
                    }
                    "flyer_unvisited"
                }
                MapStatusColor.flyerUntouched
                Exp(.eq) {
                    Exp(.coalesce) {
                        Exp(.featureState) { "status" }
                        Exp(.get) { "status" }
                        "not_visited"
                    }
                    "do_not_knock"
                }
                MapStatusColor.doNotKnock
                Exp(.eq) {
                    Exp(.coalesce) {
                        Exp(.featureState) { "status" }
                        Exp(.get) { "status" }
                        "not_visited"
                    }
                    "pending_visited"
                }
                MapStatusColor.pendingVisited
                // Green: touched / visited / delivered
                Exp(.eq) {
                    Exp(.coalesce) {
                        Exp(.featureState) { "status" }
                        Exp(.get) { "status" }
                        "not_visited"
                    }
                    "visited"
                }
                Exp(.switchCase) {
                    Exp(.eq) {
                        Exp(.coalesce) {
                            Exp(.featureState) { "visit_owner" }
                            Exp(.get) { "visit_owner" }
                            ""
                        }
                        "teammate"
                    }
                    MapStatusColor.teammateTouched
                    MapStatusColor.touched
                }
                Exp(.eq) {
                    Exp(.coalesce) {
                        Exp(.featureState) { "status" }
                        Exp(.get) { "status" }
                        "not_visited"
                    }
                    "no_answer"
                }
                MapStatusColor.noOneHome
                Exp(.eq) {
                    Exp(.coalesce) {
                        Exp(.featureState) { "status" }
                        Exp(.get) { "status" }
                        "not_visited"
                    }
                    "delivered"
                }
                Exp(.switchCase) {
                    Exp(.eq) {
                        Exp(.coalesce) {
                            Exp(.featureState) { "visit_owner" }
                            Exp(.get) { "visit_owner" }
                            ""
                        }
                        "teammate"
                    }
                    MapStatusColor.teammateTouched
                    MapStatusColor.touched
                }
                Exp(.eq) {
                    Exp(.coalesce) {
                        Exp(.featureState) { "status" }
                        Exp(.get) { "status" }
                        "not_visited"
                    }
                    "future_seller"
                }
                MapStatusColor.hotLead
                Exp(.eq) {
                    Exp(.coalesce) {
                        Exp(.featureState) { "status" }
                        Exp(.get) { "status" }
                        "not_visited"
                    }
                    "follow_up"
                }
                MapStatusColor.hotLead
                MapStatusColor.untouched
            }
        )
        layer.visibility = .constant(addressExtrusionsVisible ? .visible : .none)
        layer.fillExtrusionOpacity = .expression(Self.addressMarkersZoomOpacityExpression)
        layer.fillExtrusionHeight = .expression(Self.addressMarkerExtrusionHeightExpression)
        layer.fillExtrusionBase = .expression(Self.addressMarkerExtrusionBaseExpression)
        layer.fillExtrusionColorTransition = StyleTransition(duration: 0.18, delay: 0)
        layer.fillExtrusionHeightTransition = StyleTransition(duration: 0.18, delay: 0)
        MapTheme.configureExtrusionDepth(
            &layer,
            emissiveStrength: 0.08,
            edgeRadius: 0.2,
            roundedRoof: true
        )
        layer.minZoom = Self.addressMarkersLayerMinZoom
        layer.filter = Exp(.match) {
            Exp(.geometryType)
            "Polygon"
            true
            "MultiPolygon"
            true
            false
        }
        
        do {
            if includeBuildingsLayer {
                let layerIds = Set(mapView.mapboxMap.allLayerIdentifiers.map(\.id))
                if layerIds.contains(Self.townhomeOverlayLayerId) {
                    try mapView.mapboxMap.addLayer(layer, layerPosition: .above(Self.townhomeOverlayLayerId))
                } else {
                    try mapView.mapboxMap.addLayer(layer, layerPosition: .above(Self.buildingsLayerId))
                }
            } else {
                try mapView.mapboxMap.addLayer(layer)
            }
            print("✅ [MapLayer] Added addresses extrusion layer (\(Self.addressesLayerId))")
        } catch {
            print("❌ [MapLayer] Error adding addresses layer: \(error)")
        }

        var selectedLayer = FillExtrusionLayer(id: Self.selectedAddressesLayerId, source: Self.addressesSourceId)
        selectedLayer.visibility = .constant(addressExtrusionsVisible ? .visible : .none)
        selectedLayer.fillExtrusionColor = .expression(
            Exp(.switchCase) {
                Exp(.eq) { Exp(.coalesce) { Exp(.featureState) { "edit_selected" }; false }; true }
                UIColor.white
                Self.isSelectedUnvisitedExpression
                MapStatusColor.selectedHome
                UIColor.clear
            }
        )
        selectedLayer.fillExtrusionOpacity = .constant(1.0)
        selectedLayer.fillExtrusionHeight = .expression(Self.addressMarkerExtrusionHeightExpression)
        selectedLayer.fillExtrusionBase = .expression(Self.addressMarkerExtrusionBaseExpression)
        selectedLayer.fillExtrusionColorTransition = StyleTransition(duration: 0.18, delay: 0)
        selectedLayer.fillExtrusionHeightTransition = StyleTransition(duration: 0.18, delay: 0)
        MapTheme.configureExtrusionDepth(
            &selectedLayer,
            emissiveStrength: 0.16,
            edgeRadius: 0.2,
            roundedRoof: true
        )
        selectedLayer.minZoom = Self.addressMarkersLayerMinZoom
        selectedLayer.filter = Exp(.match) {
            Exp(.geometryType)
            "Polygon"
            true
            "MultiPolygon"
            true
            false
        }

        do {
            let layerIds = Set(mapView.mapboxMap.allLayerIdentifiers.map(\.id))
            if layerIds.contains(Self.addressesLayerId) {
                try mapView.mapboxMap.addLayer(selectedLayer, layerPosition: .above(Self.addressesLayerId))
            } else if layerIds.contains(Self.townhomeOverlayLayerId) {
                try mapView.mapboxMap.addLayer(selectedLayer, layerPosition: .above(Self.townhomeOverlayLayerId))
            } else if layerIds.contains(Self.buildingsLayerId) {
                try mapView.mapboxMap.addLayer(selectedLayer, layerPosition: .above(Self.buildingsLayerId))
            } else {
                try mapView.mapboxMap.addLayer(selectedLayer)
            }
            print("✅ [MapLayer] Added selected address overlay layer (\(Self.selectedAddressesLayerId))")
        } catch {
            print("❌ [MapLayer] Error adding selected address overlay layer: \(error)")
        }

        // Keep address markers extrusion-only for lead/follow-up states; no ground outline.
    }

    func ensureManualPinLayers() {
        setupManualPinLayer()
    }

    private func setupManualPinLayer() {
        guard let map = mapView?.mapboxMap else { return }
        // The main address source already includes dropped homes. Keep these
        // compatibility layers hidden to prevent duplicate pins in either mode.
        // never register the retired GLB pushpin models.
        for (id, template) in [
            (Self.manualPinBaseLayerId, Self.addressesLayerId),
            (Self.manualPinLayerId, Self.selectedAddressesLayerId)
        ] {
            guard !map.layerExists(withId: id) else { continue }
            do {
                var layer = try map.layer(withId: template, type: FillExtrusionLayer.self)
                layer.id = id
                layer.filter = Self.manualPinFilterExpression
                layer.visibility = .constant(.none)
                try map.addLayer(layer)
            } catch {
                print("❌ [MapLayer] Error adding round manual address layer: \(error)")
            }
        }
    }

    /// Use explicit cap elevation in address mode and preserve rooftop placement otherwise.
    private static func addressNumberElevationExpression(isAddressMode: Bool) -> Exp {
        Exp(.switchCase) {
            Self.manualPinMarkerExpression
            Exp(.coalesce) {
                Exp(.get) { "label_z_offset" }
                Self.addressNumberRoofClearance
            }
            isAddressMode
            // Cylinder labels need the full cap height above ground. Rooftop
            // auto-elevation does not reliably lift labels over address cylinders.
            Self.addressMarkerExtrusionHeight + 0.05
            Self.addressNumberRoofClearance
        }
    }

    /// Ephemeral suggestions share the real address marker geometry and installed label style.
    static func temporaryAddressPinGeometry(_ data: Data) throws -> Data {
        try convertAddressPointsToCirclePolygons(data, radiusMeters: 2.0,
            height: addressMarkerExtrusionHeight, segments: 12)
    }

    static func installTemporaryAddressLayers(on map: MapboxMap, pinSource: String,
        labelSource: String, pinID: String, labelID: String) throws {
        if !map.layerExists(withId: pinID) {
            var pins = try map.layer(withId: addressesLayerId, type: FillExtrusionLayer.self)
            pins.id = pinID; pins.source = pinSource; pins.sourceLayer = nil
            pins.minZoom = FarmLiveAddressSuggestions.minimumZoom
            try map.addLayer(pins)
        }
        if map.layerExists(withId: pinID),
           let regular = try? map.layer(withId: addressesLayerId, type: FillExtrusionLayer.self) {
            try map.updateLayer(withId: pinID, type: FillExtrusionLayer.self) { $0.visibility = regular.visibility }
        }
        if !map.layerExists(withId: labelID) {
            var labels = try map.layer(withId: addressNumbersLayerId, type: SymbolLayer.self)
            labels.id = labelID; labels.source = labelSource; labels.sourceLayer = nil
            labels.visibility = .constant(.visible)
            labels.minZoom = FarmLiveAddressSuggestions.minimumZoom
            // The regular label fade starts at zero at zoom 16. Suggestions
            // must be legible as soon as their street-level lookup is enabled.
            labels.textOpacity = .constant(1)
            labels.filter = addressNumberLabelFilter(isAddressMode: true)
            try map.addLayer(labels)
        }
    }

    private func setupAddressNumbersLayer() {
        guard let mapView = mapView else { return }

        numberOverlayFeatureIDs.removeAll()
        var source = GeoJSONSource(id: Self.addressNumbersSourceId)
        source.data = .featureCollection(FeatureCollection(features: []))
        source.promoteId2 = .constant("id")

        do {
            try mapView.mapboxMap.addSource(source)
        } catch {
            print("❌ [MapLayer] Error adding address numbers source: \(error)")
            return
        }

        var layer = SymbolLayer(id: Self.addressNumbersLayerId, source: Self.addressNumbersSourceId)
        layer.textField = .expression(Exp(.get) { "house_number_label" })
        layer.textSize = .expression(
            Exp(.interpolate) {
                Exp(.linear)
                Exp(.zoom)
                17
                11.5
                20
                15
            }
        )
        layer.textColor = .constant(StyleColor(.white))
        layer.textHaloColor = .constant(StyleColor(UIColor.black.withAlphaComponent(0.65)))
        layer.textHaloWidth = .constant(0.75)
        layer.textHaloBlur = .constant(1.5)
        layer.textAnchor = .constant(.center)
        layer.textJustify = .constant(.center)
        layer.textOffset = .expression(
            Exp(.switchCase) {
                Self.manualPinMarkerExpression
                Exp(.literal) { [0.0, 0.0] }
                Exp(.literal) { [0.0, -0.35] }
            }
        )
        layer.textPitchAlignment = .constant(.viewport)
        layer.textRotationAlignment = .constant(.viewport)
        layer.textVariableAnchor = .constant([.center])
        layer.symbolPlacement = .constant(.point)
        layer.symbolSortKey = .expression(
            Exp(.coalesce) {
                Exp(.get) { "label_priority" }
                100
            }
        )
        layer.symbolSpacing = .constant(32)
        // Cull colliding numbers; zooming in reveals the rest of a dense row.
        layer.symbolAvoidEdges = .constant(false)
        layer.symbolZOrder = .constant(.auto)
        layer.symbolZElevate = .constant(true)
        layer.symbolElevationReference = .constant(.ground)
        layer.symbolZOffset = .expression(
            Self.addressNumberElevationExpression(isAddressMode: false)
        )
        layer.textAllowOverlap = .constant(false)
        layer.textIgnorePlacement = .constant(false)
        layer.textPadding = .constant(2)
        layer.textOptional = .constant(false)
        layer.textOcclusionOpacity = .constant(1.0)
        layer.textOpacity = .expression(Self.addressNumbersZoomOpacityExpression)
        layer.minZoom = Self.addressNumbersLayerMinZoom
        layer.visibility = .constant(.none)
        layer.filter = Self.addressNumberLabelFilter(isAddressMode: false)

        do {
            let layerIds = Set(mapView.mapboxMap.allLayerIdentifiers.map(\.id))
            if layerIds.contains(Self.manualAddressPreviewLayerId) {
                try mapView.mapboxMap.addLayer(layer, layerPosition: .above(Self.manualAddressPreviewLayerId))
            } else if layerIds.contains(Self.selectedAddressesLayerId) {
                try mapView.mapboxMap.addLayer(layer, layerPosition: .above(Self.selectedAddressesLayerId))
            } else if layerIds.contains(Self.townhomeOverlayLayerId) {
                try mapView.mapboxMap.addLayer(layer, layerPosition: .above(Self.townhomeOverlayLayerId))
            } else if layerIds.contains(Self.buildingsLayerId) {
                try mapView.mapboxMap.addLayer(layer, layerPosition: .above(Self.buildingsLayerId))
            } else {
                try mapView.mapboxMap.addLayer(layer)
            }
            print("✅ [MapLayer] Added address numbers symbol layer (\(Self.addressNumbersLayerId))")
        } catch {
            print("❌ [MapLayer] Error adding address numbers layer: \(error)")
        }
    }

    private static func addressNumberLabelFilter(isAddressMode: Bool) -> Exp {
        Exp(.all) {
            Exp(.eq) {
                Exp(.geometryType)
                "Point"
            }
            Exp(.neq) {
                Exp(.coalesce) {
                    Exp(.get) { "house_number_label" }
                    ""
                }
                ""
            }
            Exp(.any) {
                Self.manualPinMarkerExpression
                Exp(.eq) {
                    Exp(.coalesce) {
                        Exp(.get) { "label_visibility_mode" }
                        "all_modes"
                    }
                    "all_modes"
                }
                Exp(.all) {
                    isAddressMode
                    Exp(.eq) {
                        Exp(.coalesce) {
                            Exp(.get) { "label_visibility_mode" }
                            "all_modes"
                        }
                        "address_mode_only"
                    }
                }
            }
        }
    }

    private func setupAddressHouseIconLayer() {
        guard let mapView = mapView else { return }

        do {
            try mapView.mapboxMap.addImage(Self.makeAddressHouseIconImage(), id: Self.addressHouseIconImageId)
        } catch {
            print("⚠️ [MapLayer] Address house emblem image already installed or failed to install: \(error)")
        }

        var layer = SymbolLayer(id: Self.addressHouseIconLayerId, source: Self.addressNumbersSourceId)
        layer.iconImage = .constant(.name(Self.addressHouseIconImageId))
        layer.iconSize = .expression(
            Exp(.interpolate) {
                Exp(.linear)
                Exp(.zoom)
                12.0
                0.78
                15.0
                1.0
            }
        )
        layer.iconOpacity = .expression(Self.addressHouseIconsZoomOpacityExpression)
        layer.iconAllowOverlap = .constant(false)
        layer.iconIgnorePlacement = .constant(false)
        layer.iconOptional = .constant(false)
        layer.iconPitchAlignment = .constant(.viewport)
        layer.iconRotationAlignment = .constant(.viewport)
        layer.symbolPlacement = .constant(.point)
        layer.symbolSpacing = .constant(42)
        layer.symbolAvoidEdges = .constant(true)
        layer.symbolSortKey = .expression(
            Exp(.coalesce) {
                Exp(.get) { "label_priority" }
                100
            }
        )
        layer.minZoom = 11.8
        layer.maxZoom = 15.4
        layer.visibility = .constant(.visible)
        layer.filter = Exp(.all) {
            Exp(.eq) {
                Exp(.geometryType)
                "Point"
            }
            Exp(.neq) {
                Exp(.coalesce) {
                    Exp(.get) { "house_number_label" }
                    ""
                }
                ""
            }
            Exp(.eq) {
                Exp(.coalesce) {
                    Exp(.get) { "label_visibility_mode" }
                    "all_modes"
                }
                "all_modes"
            }
        }

        do {
            let layerIds = Set(mapView.mapboxMap.allLayerIdentifiers.map(\.id))
            if layerIds.contains(Self.selectedAddressesLayerId) {
                try mapView.mapboxMap.addLayer(layer, layerPosition: .above(Self.selectedAddressesLayerId))
            } else if layerIds.contains(Self.townhomeOverlayLayerId) {
                try mapView.mapboxMap.addLayer(layer, layerPosition: .above(Self.townhomeOverlayLayerId))
            } else if layerIds.contains(Self.buildingsLayerId) {
                try mapView.mapboxMap.addLayer(layer, layerPosition: .above(Self.buildingsLayerId))
            } else {
                try mapView.mapboxMap.addLayer(layer)
            }
            print("✅ [MapLayer] Added address house emblem layer (\(Self.addressHouseIconLayerId))")
        } catch {
            print("❌ [MapLayer] Error adding address house emblem layer: \(error)")
        }
    }

    private func setupAddressLabelHitboxLayer() {
        guard let mapView = mapView else { return }

        var layer = CircleLayer(id: Self.addressLabelHitboxLayerId, source: Self.addressNumbersSourceId)
        layer.circleRadius = .expression(
            Exp(.interpolate) {
                Exp(.linear)
                Exp(.zoom)
                16
                14
                18
                18
                20
                24
            }
        )
        layer.circleColor = .constant(StyleColor(.white))
        layer.circleOpacity = .constant(0.01)
        layer.circleStrokeOpacity = .constant(0)
        layer.minZoom = Self.addressNumbersLayerMinZoom
        layer.visibility = .constant(.none)
        layer.filter = Self.addressNumberLabelFilter(isAddressMode: false)

        do {
            if mapView.mapboxMap.layerExists(withId: Self.addressNumbersLayerId) {
                try mapView.mapboxMap.addLayer(layer, layerPosition: .below(Self.addressNumbersLayerId))
            } else if mapView.mapboxMap.layerExists(withId: Self.selectedAddressesLayerId) {
                try mapView.mapboxMap.addLayer(layer, layerPosition: .above(Self.selectedAddressesLayerId))
            } else {
                try mapView.mapboxMap.addLayer(layer)
            }
            print("✅ [MapLayer] Added address label hitbox layer (\(Self.addressLabelHitboxLayerId))")
        } catch {
            print("❌ [MapLayer] Error adding address label hitbox layer: \(error)")
        }
    }

    private static func makeAddressHouseIconImage() -> UIImage {
        let canvasSize = CGSize(width: 30, height: 30)
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = UIScreen.main.scale
        let renderer = UIGraphicsImageRenderer(size: canvasSize, format: format)

        return renderer.image { context in
            let rect = CGRect(origin: .zero, size: canvasSize).insetBy(dx: 2, dy: 2)
            let cgContext = context.cgContext
            cgContext.setShadow(
                offset: CGSize(width: 0, height: 1.5),
                blur: 4,
                color: UIColor.black.withAlphaComponent(0.28).cgColor
            )

            UIColor.white.setFill()
            UIBezierPath(ovalIn: rect).fill()

            cgContext.setShadow(offset: .zero, blur: 0, color: UIColor.clear.cgColor)
            MapStatusColor.addressMarker.setFill()
            UIBezierPath(ovalIn: rect.insetBy(dx: 3, dy: 3)).fill()

            let configuration = UIImage.SymbolConfiguration(pointSize: 14, weight: .bold)
            let symbolRect = CGRect(x: 8, y: 8, width: 14, height: 14)
            UIImage(systemName: "house.fill", withConfiguration: configuration)?
                .withTintColor(.white, renderingMode: .alwaysOriginal)
                .draw(in: symbolRect)
        }
    }

    func setupManualAddressPreviewLayer() {
        guard let mapView = mapView else { return }

        var source = GeoJSONSource(id: Self.manualAddressPreviewSourceId)
        source.data = .featureCollection(FeatureCollection(features: []))

        do {
            try mapView.mapboxMap.addSource(source)
        } catch {
            print("❌ [MapLayer] Error adding manual address preview source: \(error)")
            return
        }

        var layer = FillLayer(id: Self.manualAddressPreviewLayerId, source: Self.manualAddressPreviewSourceId)
        layer.fillColor = .constant(StyleColor(UIColor(hex: "#f59e0b")!))
        layer.fillOpacity = .constant(0.92)
        layer.fillAntialias = .constant(true)
        layer.filter = Exp(.match) {
            Exp(.geometryType)
            "Polygon"
            true
            "MultiPolygon"
            true
            false
        }

        let layerIds = Set(mapView.mapboxMap.allLayerIdentifiers.map(\.id))

        do {
            if layerIds.contains(Self.buildingsLayerId) {
                try mapView.mapboxMap.addLayer(layer, layerPosition: .above(Self.buildingsLayerId))
            } else if layerIds.contains(Self.addressesLayerId) {
                try mapView.mapboxMap.addLayer(layer, layerPosition: .above(Self.addressesLayerId))
            } else {
                try mapView.mapboxMap.addLayer(layer)
            }
        } catch {
            print("❌ [MapLayer] Error adding manual address preview layer: \(error)")
        }
    }

    func setupTeammatePresenceLayer() {
        guard let mapView = mapView else { return }

        var source = GeoJSONSource(id: Self.teammatePresenceSourceId)
        source.data = .featureCollection(FeatureCollection(features: []))

        do {
            try mapView.mapboxMap.addSource(source)
        } catch {
            print("❌ [MapLayer] Error adding teammate presence source: \(error)")
            return
        }

        var circles = CircleLayer(id: Self.teammatePresenceCircleLayerId, source: Self.teammatePresenceSourceId)
        circles.circleColor = .expression(
            Exp(.switchCase) {
                Exp(.eq) {
                    Exp(.get) { "presence_status" }
                    "paused"
                }
                UIColor(hex: "#f59e0b") ?? .systemOrange

                Exp(.eq) {
                    Exp(.get) { "freshness" }
                    "stale"
                }
                UIColor(hex: "#6b7280") ?? .systemGray

                UIColor(hex: "#14b8a6") ?? .systemTeal
            }
        )
        circles.circleOpacity = .expression(
            Exp(.coalesce) {
                Exp(.get) { "opacity" }
                1.0
            }
        )
        circles.circleStrokeColor = .constant(StyleColor(.white))
        circles.circleStrokeOpacity = .expression(
            Exp(.coalesce) {
                Exp(.get) { "opacity" }
                1.0
            }
        )
        circles.circleStrokeWidth = .constant(1.5)
        circles.circleRadius = .expression(
            Exp(.switchCase) {
                Exp(.eq) {
                    Exp(.get) { "freshness" }
                    "stale"
                }
                11
                13
            }
        )

        var labels = SymbolLayer(id: Self.teammatePresenceLabelLayerId, source: Self.teammatePresenceSourceId)
        labels.textField = .expression(Exp(.get) { "initials" })
        labels.textColor = .constant(StyleColor(.white))
        labels.textSize = .constant(11)
        labels.textAllowOverlap = .constant(true)
        labels.textIgnorePlacement = .constant(true)
        labels.textOpacity = .expression(
            Exp(.coalesce) {
                Exp(.get) { "opacity" }
                1.0
            }
        )

        var names = SymbolLayer(id: Self.teammatePresenceNameLayerId, source: Self.teammatePresenceSourceId)
        names.textField = .expression(Exp(.get) { "display_name" })
        names.textColor = .constant(StyleColor(.white))
        names.textHaloColor = .constant(StyleColor(.black))
        names.textHaloWidth = .constant(1.5)
        names.textSize = .constant(12)
        names.textAnchor = .constant(.top)
        names.textOffset = .constant([0, 4.5])
        names.textAllowOverlap = .constant(true)
        names.textIgnorePlacement = .constant(true)

        do {
            try mapView.mapboxMap.addLayer(circles)
            try mapView.mapboxMap.addLayer(labels)
            try mapView.mapboxMap.addLayer(names)
        } catch {
            print("❌ [MapLayer] Error adding teammate presence layers: \(error)")
        }
    }
    
    // MARK: - Lighting
    
    /// Set up 3D lighting for fill-extrusions
    func setupLighting() {
        guard let mapView = mapView else { return }

        MapTheme.applyLightModeShadowPolicy(to: mapView.mapboxMap)
        print("✅ [MapLayer] Configured 3D lighting and native shadows")
    }
    
    // MARK: - Update Data

    func updateDiamondTerritoryBoundary(_ boundary: GeoJSONObject?, signature: String) {
        guard diamondTerritoryBoundarySignature != signature else { return }
        diamondTerritoryBoundarySignature = signature
        diamondTerritoryBoundary = boundary

        guard let mapView else { return }
        do {
            try diamondGeometryProvider.applyTerritoryBoundary(boundary, on: mapView)
            print("🧪 [MAP_DEBUG] pmtiles_scope_updated scope=\(boundary == nil ? "none" : "campaign_polygon") signature=\(signature)")
        } catch {
            print("❌ [DIAMOND] Error applying Diamond territory scope: \(error)")
            print("🧪 [MAP_DEBUG] pmtiles_scope_failed scope=\(boundary == nil ? "none" : "campaign_polygon") error=\(error.localizedDescription)")
        }
    }

    func updateDiamondGeometry(manifest: DiamondManifest?) {
        guard let mapView = mapView else { return }

        guard let manifest else {
            let hadDiamondGeometry = installedDiamondManifest != nil ||
                activeDiamondGeometrySignature != nil ||
                pendingDiamondGeometrySignature != nil
            installedDiamondManifest = nil
            activeDiamondGeometrySignature = nil
            pendingDiamondGeometrySignature = nil
            failedDiamondGeometrySignatures.removeAll()
            lastAppliedDiamondBuildingVisibility = nil
            lastAppliedDiamondAddressVisibility = nil
            lastAppliedDiamondAddressNumberVisibility = nil
            lastAppliedDiamondParcelVisibility = nil
            if hadDiamondGeometry {
                print("🧪 [MAP_DEBUG] renderer_clear renderer=pmtiles_vector reason=manifest_nil")
            }
            do {
                try diamondGeometryProvider.removeGeometry(from: mapView)
            } catch {
                print("❌ [DIAMOND] Error removing Diamond geometry: \(error)")
            }
            return
        }

        let signature = [
            manifest.campaignId.lowercased(),
            manifest.geometryProvider ?? "",
            manifest.vectorTileUrlTemplate ?? "",
            manifest.addressVectorTileUrlTemplate ?? "",
            manifest.parcelVectorTileUrlTemplate ?? "",
            String(manifest.geometryVersion ?? 0),
            manifest.geometryEtag ?? ""
        ].joined(separator: "|")

        guard !failedDiamondGeometrySignatures.contains(signature) else {
            applyDiamondGeometryVisibilityIfNeeded()
            return
        }

        guard activeDiamondGeometrySignature != signature,
              pendingDiamondGeometrySignature != signature else {
            applyDiamondGeometryVisibilityIfNeeded()
            return
        }

        pendingDiamondGeometrySignature = signature
        let debugInstallStartedAt = Date()
        print(
            "🧪 [MAP_DEBUG] pmtiles_install_start campaign=\(manifest.campaignId) " +
            "buildingTiles=\(manifest.vectorTileUrlTemplate != nil) " +
            "addressTiles=\(manifest.addressVectorTileUrlTemplate != nil) " +
            "parcelTiles=\(manifest.parcelVectorTileUrlTemplate != nil) " +
            "buildingLayer=\(manifest.sourceLayers?.buildings ?? "nil") " +
            "addressCirclesLayer=\(manifest.sourceLayers?.addressCircles ?? "nil")"
        )

        Task { @MainActor [weak self, weak mapView] in
            guard let self, let mapView else { return }
            do {
                try await self.diamondGeometryProvider.installGeometry(
                    for: manifest.campaignId,
                    manifest: manifest,
                    on: mapView,
                    territoryBoundary: self.diamondTerritoryBoundary
                )
                self.installedDiamondManifest = manifest
                self.activeDiamondGeometrySignature = signature
                self.pendingDiamondGeometrySignature = nil
                self.lastAppliedDiamondBuildingVisibility = nil
                self.lastAppliedDiamondAddressVisibility = nil
                self.lastAppliedDiamondAddressNumberVisibility = nil
                self.lastAppliedDiamondParcelVisibility = nil
                self.applyDiamondGeometryVisibilityIfNeeded()
                self.updateDiamondAddressModeZoomVisibility(isAddressMode: self.desiredAddressModeZoomVisibility)
                self.setCoverageMode(self.coverageModeEnabled)
                self.applyFarmCycleStyle()
                self.replayCachedFeatureStates(reason: "diamond_install")
                print("💎 [DIAMOND] Installed vector tile geometry for campaign \(manifest.campaignId)")
                print("🧪 [MAP_DEBUG] pmtiles_install_done campaign=\(manifest.campaignId) ms=\(Int(Date().timeIntervalSince(debugInstallStartedAt) * 1000)) renderer=pmtiles_vector")
            } catch {
                self.failedDiamondGeometrySignatures.insert(signature)
                self.installedDiamondManifest = nil
                self.activeDiamondGeometrySignature = nil
                self.pendingDiamondGeometrySignature = nil
                self.lastAppliedDiamondBuildingVisibility = nil
                self.lastAppliedDiamondAddressVisibility = nil
                self.lastAppliedDiamondAddressNumberVisibility = nil
                self.lastAppliedDiamondParcelVisibility = nil
                do {
                    try self.diamondGeometryProvider.removeGeometry(from: mapView)
                } catch {
                    print("❌ [DIAMOND] Error removing failed Diamond geometry: \(error)")
                }
                print("❌ [DIAMOND] Error installing vector tile geometry: \(error)")
                print("🧪 [MAP_DEBUG] pmtiles_install_failed campaign=\(manifest.campaignId) ms=\(Int(Date().timeIntervalSince(debugInstallStartedAt) * 1000)) error=\(error.localizedDescription)")
                self.onDiamondGeometryInstallFailed?(manifest.campaignId, error.localizedDescription)
            }
        }
    }

    func updateCanonicalTileScope(buildings: [String]?, addresses: [String]?, parcels: [String]?) {
        guard let mapView else { return }
        do { try diamondGeometryProvider.applyCanonicalScope(buildings: buildings, addresses: addresses, parcels: parcels, on: mapView) }
        catch { print("❌ [MapLayer] Could not scope canonical tiles: \(error)") }
    }

    func updateCanonicalAddressExclusions(_ ids: Set<String>) {
        guard let mapView else { return }
        do { try diamondGeometryProvider.applyCanonicalAddressExclusions(ids, on: mapView) }
        catch { print("[MapLayer] Could not exclude replaced tile addresses: \(error)") }
    }

    func setDiamondGeometryVisibility(_ isVisible: Bool, addressNumbers: Bool? = nil, parcels: Bool? = nil) {
        desiredDiamondBuildingVisibility = isVisible
        desiredDiamondAddressVisibility = isVisible
        desiredDiamondAddressNumberVisibility = addressNumbers
        desiredDiamondParcelVisibility = parcels ?? isVisible
        applyDiamondGeometryVisibilityIfNeeded()
    }

    func setDiamondGeometryVisibility(buildings: Bool, addresses: Bool, addressNumbers: Bool? = nil, parcels: Bool? = nil) {
        desiredDiamondBuildingVisibility = buildings
        desiredDiamondAddressVisibility = addresses
        desiredDiamondAddressNumberVisibility = addressNumbers
        desiredDiamondParcelVisibility = parcels
        applyDiamondGeometryVisibilityIfNeeded()
    }

    private func applyDiamondGeometryVisibilityIfNeeded() {
        defer { applyFarmCycleStyle() }
        guard let mapView = mapView else { return }
        let layerIds = [
            VectorTileDiamondGeometryProvider.parcelFillLayerId,
            VectorTileDiamondGeometryProvider.parcelLineLayerId,
            VectorTileDiamondGeometryProvider.buildingFillLayerId,
            VectorTileDiamondGeometryProvider.buildingLineLayerId,
            VectorTileDiamondGeometryProvider.buildingLeadGlowLayerId,
            VectorTileDiamondGeometryProvider.buildingAddressNumberLayerId,
            VectorTileDiamondGeometryProvider.addressCircleLayerId,
            VectorTileDiamondGeometryProvider.addressOverviewLayerId,
            VectorTileDiamondGeometryProvider.selectedAddressCircleLayerId,
            VectorTileDiamondGeometryProvider.addressNumberLayerId
        ].flatMap { layerId in
            if layerId == VectorTileDiamondGeometryProvider.addressNumberLayerId ||
                layerId == VectorTileDiamondGeometryProvider.buildingAddressNumberLayerId {
                return [layerId, layerId + "-shadow"]
            }
            return [layerId]
        }

        let existingLayerIds = Set(mapView.mapboxMap.allLayerIdentifiers.map(\.id))
        guard layerIds.contains(where: existingLayerIds.contains) else { return }
        guard lastAppliedDiamondBuildingVisibility != desiredDiamondBuildingVisibility ||
              lastAppliedDiamondAddressVisibility != desiredDiamondAddressVisibility ||
              lastAppliedDiamondAddressNumberVisibility != desiredDiamondAddressNumberVisibility ||
              lastAppliedDiamondParcelVisibility != desiredDiamondParcelVisibility else { return }

        let shouldShowAddressNumbers = desiredDiamondAddressNumberVisibility ?? desiredDiamondAddressVisibility
        let shouldShowParcels = desiredDiamondParcelVisibility ?? (desiredDiamondBuildingVisibility || desiredDiamondAddressVisibility)

        for layerId in layerIds where existingLayerIds.contains(layerId) {
            let baseLayerId = layerId.hasSuffix("-shadow") ? String(layerId.dropLast(7)) : layerId
            let isAddressCircleLayer = baseLayerId == VectorTileDiamondGeometryProvider.addressCircleLayerId ||
                baseLayerId == VectorTileDiamondGeometryProvider.selectedAddressCircleLayerId
            let isAddressOverviewLayer = baseLayerId == VectorTileDiamondGeometryProvider.addressOverviewLayerId
            let isAddressNumberLayer = baseLayerId == VectorTileDiamondGeometryProvider.addressNumberLayerId
            let isBuildingAddressNumberLayer = baseLayerId == VectorTileDiamondGeometryProvider.buildingAddressNumberLayerId
            let isParcelLayer = baseLayerId == VectorTileDiamondGeometryProvider.parcelFillLayerId ||
                baseLayerId == VectorTileDiamondGeometryProvider.parcelLineLayerId
            let shouldShow: Bool
            if isParcelLayer {
                shouldShow = shouldShowParcels
            } else if isAddressCircleLayer || isAddressOverviewLayer {
                shouldShow = desiredDiamondAddressVisibility
            } else if isAddressNumberLayer {
                shouldShow = shouldShowAddressNumbers && (desiredDiamondAddressVisibility || desiredDiamondBuildingVisibility)
            } else if isBuildingAddressNumberLayer {
                // Use building numbers only as a fallback when there is no
                // canonical address-number layer; showing both duplicates homes.
                shouldShow = shouldShowAddressNumbers && desiredDiamondBuildingVisibility &&
                    !existingLayerIds.contains(VectorTileDiamondGeometryProvider.addressNumberLayerId)
            } else {
                shouldShow = desiredDiamondBuildingVisibility
            }
            let visibility: Visibility = shouldShow ? .visible : .none

            if baseLayerId == VectorTileDiamondGeometryProvider.parcelFillLayerId {
                try? mapView.mapboxMap.updateLayer(withId: layerId, type: FillLayer.self) {
                    $0.visibility = .constant(visibility)
                }
            } else if baseLayerId == VectorTileDiamondGeometryProvider.buildingFillLayerId {
                try? mapView.mapboxMap.updateLayer(withId: layerId, type: FillExtrusionLayer.self) {
                    $0.visibility = .constant(visibility)
                }
            } else if isAddressOverviewLayer {
                try? mapView.mapboxMap.updateLayer(withId: layerId, type: CircleLayer.self) {
                    $0.visibility = .constant(visibility)
                }
            } else if baseLayerId == VectorTileDiamondGeometryProvider.addressCircleLayerId ||
                        baseLayerId == VectorTileDiamondGeometryProvider.selectedAddressCircleLayerId {
                if installedDiamondManifest?.sourceLayers?.addressCircles?.isEmpty == false {
                    try? mapView.mapboxMap.updateLayer(withId: layerId, type: FillExtrusionLayer.self) {
                        $0.visibility = .constant(visibility)
                    }
                } else {
                    try? mapView.mapboxMap.updateLayer(withId: layerId, type: CircleLayer.self) {
                        $0.visibility = .constant(visibility)
                    }
                }
            } else if baseLayerId == VectorTileDiamondGeometryProvider.addressNumberLayerId ||
                        baseLayerId == VectorTileDiamondGeometryProvider.buildingAddressNumberLayerId {
                try? mapView.mapboxMap.updateLayer(withId: layerId, type: SymbolLayer.self) {
                    $0.visibility = .constant(visibility)
                }
            } else {
                try? mapView.mapboxMap.updateLayer(withId: layerId, type: LineLayer.self) {
                    $0.visibility = .constant(visibility)
                }
            }
        }

        lastAppliedDiamondBuildingVisibility = desiredDiamondBuildingVisibility
        lastAppliedDiamondAddressVisibility = desiredDiamondAddressVisibility
        lastAppliedDiamondAddressNumberVisibility = desiredDiamondAddressNumberVisibility
        lastAppliedDiamondParcelVisibility = desiredDiamondParcelVisibility
    }
    
    /// Update buildings source with new GeoJSON data (polygon-only or empty to avoid FillBucket LineString errors).
    /// When `data` is nil, clears the source with an empty FeatureCollection.
    /// Always updates the source when map is available so switching display mode shows correct data.
    func updateBuildings(_ data: Data?) {
        guard let mapView = mapView else { return }
        let debugStartedAt = Date()
        
        let dataToUse: Data
        if let data = data {
            dataToUse = data
        } else {
            dataToUse = Self.encodedEmptyBuildings()
        }
        let inputSignature = Self.sourceSignature(for: dataToUse)
        guard lastBuildingsSourceSignature == nil || lastBuildingsInputSignature != inputSignature else { return }
        
        do {
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            let collection = try decoder.decode(BuildingFeatureCollection.self, from: dataToUse)
            let polygonOnly = collection.features.filter { f in
                f.geometry.type == "Polygon" || f.geometry.type == "MultiPolygon"
            }
            let filtered = BuildingFeatureCollection(type: "FeatureCollection", features: polygonOnly)
            let filteredData = try Self.normalizedBuildingSourceGeoJSONData(filtered)
            let signature = Self.sourceSignature(for: filteredData)
            guard lastBuildingsSourceSignature != signature else {
                lastBuildingsInputSignature = inputSignature
                return
            }
            let geoJSON = try JSONDecoder().decode(GeoJSONObject.self, from: filteredData)
            mapView.mapboxMap.updateGeoJSONSource(withId: Self.buildingsSourceId, geoJSON: geoJSON)
            lastBuildingsSourceSignature = signature
            lastBuildingsInputSignature = inputSignature
            replayCachedBuildingFeatureStates(reason: "geojson_buildings_update", featureIDs: Set(polygonOnly.flatMap { $0.properties.buildingIdentifierCandidates }))
            if polygonOnly.count < collection.features.count {
                print("✅ [MapLayer] Updated buildings source (\(polygonOnly.count) polygons, filtered \(collection.features.count - polygonOnly.count) non-polygons)")
            } else {
                print("✅ [MapLayer] Updated buildings source (\(polygonOnly.count) features)")
            }
            print("🧪 [MAP_DEBUG] geojson_building_source_updated ms=\(Int(Date().timeIntervalSince(debugStartedAt) * 1000)) polygons=\(polygonOnly.count) inputFeatures=\(collection.features.count) role=state_overlay_or_fallback")
        } catch {
            print("❌ [MapLayer] Error updating buildings: \(error)")
            print("🧪 [MAP_DEBUG] geojson_building_source_failed ms=\(Int(Date().timeIntervalSince(debugStartedAt) * 1000)) error=\(error.localizedDescription)")
        }
    }

    static func normalizedBuildingSourceGeoJSONData(_ collection: BuildingFeatureCollection) throws -> Data {
        let encoded = try JSONEncoder().encode(collection)
        guard var object = try JSONSerialization.jsonObject(with: encoded) as? [String: Any],
              let features = object["features"] as? [[String: Any]] else {
            return encoded
        }

        object["features"] = features.map { feature in
            var normalizedFeature = feature
            var properties = (feature["properties"] as? [String: Any]) ?? [:]

            if let promotedId = promotedBuildingIdentifier(feature: feature, properties: properties) {
                properties[Self.promotedBuildingIdProperty] = promotedId
            }

            normalizedFeature["properties"] = properties
            return normalizedFeature
        }

        return try stableJSONData(withJSONObject: object)
    }

    private static func promotedBuildingIdentifier(feature: [String: Any], properties: [String: Any]) -> String? {
        let candidates: [Any?] = [
            properties["public_building_id"],
            properties["canonical_building_id"],
            properties["building_id"],
            properties["gers_id"],
            properties["id"],
            feature["id"]
        ]

        for candidate in candidates {
            if let normalized = normalizedStringValue(candidate) {
                return normalized
            }
            if let int = candidate as? Int {
                return String(int)
            }
            if let number = candidate as? NSNumber {
                return number.stringValue
            }
        }

        return nil
    }
    
    private static func encodedEmptyBuildings() -> Data {
        (try? JSONEncoder().encode(BuildingFeatureCollection(type: "FeatureCollection", features: []))) ?? Data()
    }

    private nonisolated static func sourceSignature(for data: Data) -> Int {
        var hasher = Hasher()
        hasher.combine(data.count)
        hasher.combine(data)
        return hasher.finalize()
    }

    private nonisolated static func stableJSONData(withJSONObject object: Any) throws -> Data {
        try JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])
    }

    private static func townhomeGeometrySignature(key: String, links: [String: [UUID]]) -> Int {
        var hasher = Hasher()
        hasher.combine(key)
        for key in links.keys.sorted() {
            hasher.combine(key)
            hasher.combine(links[key])
        }
        return hasher.finalize()
    }

    /// A targeted placement on singleton roofs cannot change townhouse slices.
    /// Advance only an already matching cache; unrelated changes still rebuild.
    func advanceTownhomeGeometryCache(from oldKey: String, links oldLinks: [String: [UUID]],
                                     to newKey: String, links newLinks: [String: [UUID]]) {
        guard cachedTownhomeGeometrySignature == Self.townhomeGeometrySignature(key: oldKey, links: oldLinks) else { return }
        if cachedTownhomeContext != nil {
            // The installed segments remain valid for this singleton edit, but
            // future viewport preparation needs the new authoritative snapshot.
            cachedTownhomeGeometrySignature = nil
            cachedTownhomeContext = nil
            cancelTownhomeViewportPreparation()
            return
        }
        cachedTownhomeGeometrySignature = Self.townhomeGeometrySignature(key: newKey, links: newLinks)
    }

    struct PreparedTownhomeOverlay {
        let data: Data
        let cardLinks: [UUID: Set<String>]
        let source: PreparedTownhomeSource?
        let context: TownhomePreparationContext?
        let bounds: SessionMapBounds?
    }

    /// Full authoritative relationships, plus a conservative index for visual
    /// preparation. An intersecting roof always keeps every related unit/parcel.
    struct TownhomePreparationContext {
        let id = UUID()
        let buildings: [BuildingFeature]
        let addresses: [AddressFeature]
        let parcels: [ParcelFeature]
        let links: [String: [UUID]]
        let cardLinks: [UUID: Set<String>]
        let index: SessionMapSpatialIndex<BuildingFeature>
        let parcelIndex: SessionMapSpatialIndex<Int>
        let parcelIdentityIndex: SessionMapFeatureIndex<Int>
        let addressIdsByBuilding: [String: Set<UUID>]
        let addressesById: [UUID: AddressFeature]

        nonisolated init(buildings: [BuildingFeature], addresses: [AddressFeature], parcels: [ParcelFeature], links: [String: [UUID]]) {
            self.buildings = buildings; self.addresses = addresses; self.parcels = parcels; self.links = links
            cardLinks = MapLayerManager.cardEngagementBuildingLinks(buildings: buildings, addresses: addresses,
                orderedAddressIdsByBuilding: links)
            index = SessionMapSpatialIndex(buildings) { SessionMapBounds(geometry: $0.geometry) }
            parcelIndex = SessionMapSpatialIndex(Array(parcels.indices)) { SessionMapBounds(geometry: parcels[$0].geometry) }
            parcelIdentityIndex = SessionMapFeatureIndex(Array(parcels.indices)) { index in
                let parcel = parcels[index], p = parcel.properties
                return ([parcel.id, p.id, p.parcelId, p.externalId, p.addressId].compactMap { $0 } + (p.addressIds ?? []))
                    .map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
            }
            var byBuilding: [String: Set<UUID>] = [:]
            for (id, aliases) in cardLinks { for alias in aliases { byBuilding[alias, default: []].insert(id) } }
            addressIdsByBuilding = byBuilding
            var byId: [UUID: AddressFeature] = [:]
            for address in addresses {
                if let rawId = address.properties.id ?? address.id, let id = UUID(uuidString: rawId) { byId[id] = address }
            }
            addressesById = byId
        }

        nonisolated func parcelsForOverlay(buildings selected: [BuildingFeature]) -> [ParcelFeature] {
            guard selected.count != buildings.count else { return parcels }
            var addressIds: Set<UUID> = []
            var positions: Set<Int> = []
            for building in selected {
                for alias in MapLayerManager.normalizedBuildingIdentifiers(for: building) {
                    addressIds.formUnion(addressIdsByBuilding[alias] ?? [])
                }
                if let bounds = SessionMapBounds(geometry: building.geometry) {
                    positions.formUnion(parcelIndex.matching(bounds))
                }
            }
            var identities = Set(addressIds.map { $0.uuidString.lowercased() })
            for id in addressIds {
                guard let address = addressesById[id] else { continue }
                identities.formUnion([address.properties.parcelId, address.properties.campaignParcelId]
                    .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() })
                // Older pins can point outside the roof; retain every possible
                // containing parcel so their ambiguity/coverage rules stay exact.
                if let bounds = SessionMapBounds(geometry: address.geometry) {
                    positions.formUnion(parcelIndex.matching(bounds))
                }
            }
            positions.formUnion(parcelIdentityIndex.matching(identities))
            return positions.sorted().map { parcels[$0] }
        }

        nonisolated func prepare(bounds: SessionMapBounds?, statuses: [UUID: AddressStatus], rows: [UUID: AddressStatusRow],
            currentUserId: UUID?, covered: Set<UUID>) -> PreparedTownhomeOverlay {
            let selected = bounds.map(index.matching) ?? buildings
            let relevantParcels = parcelsForOverlay(buildings: selected)
            let result = MapLayerManager.prepareTownhomeOverlay(buildings: selected, addresses: addresses, links: links,
                statuses: statuses, rows: rows, currentUserId: currentUserId, covered: covered, parcels: relevantParcels, cardLinks: cardLinks)
            return PreparedTownhomeOverlay(data: result.data, cardLinks: result.cardLinks, source: result.source,
                context: self, bounds: bounds)
        }
    }

    /// Includes every value needed by the renderer, decoded on the worker once.
    struct PreparedTownhomeSource {
        let data: Data
        let geoJSON: GeoJSONObject
        let signature: Int
        let featureIdsByBuilding: [String: Set<String>]
        let completeBuildingIds: Set<String>
        let featureCount: Int
        let addressIds: [UUID]
    }

    nonisolated static func prepareTownhomeSource(_ data: Data) -> PreparedTownhomeSource? {
        guard let geoJSON = try? JSONDecoder().decode(GeoJSONObject.self, from: data),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let features = root["features"] as? [[String: Any]] else { return nil }
        let ids = townhomeOverlayFeatureIdsByBuildingIdentifier(features: features)
        return PreparedTownhomeSource(data: data, geoJSON: geoJSON, signature: sourceSignature(for: data),
            featureIdsByBuilding: ids, completeBuildingIds: completeTownhomeOverlayBuildingIdentifiers(features: features),
            featureCount: features.count,
            addressIds: Set(features.compactMap { feature -> UUID? in
                guard let properties = feature["properties"] as? [String: Any],
                      let id = properties["address_id"] as? String else { return nil }
                return UUID(uuidString: id)
            }).sorted { $0.uuidString < $1.uuidString })
    }

    /// Pure preparation; Mapbox installation and cache ownership stay on the caller.
    nonisolated static func prepareTownhomeOverlay(buildings: [BuildingFeature], addresses: [AddressFeature],
        links: [String: [UUID]], statuses: [UUID: AddressStatus], rows: [UUID: AddressStatusRow],
        currentUserId: UUID?, covered: Set<UUID>, parcels: [ParcelFeature], cardLinks: [UUID: Set<String>]? = nil) -> PreparedTownhomeOverlay {
        let geometryTrace = PerfTrace.begin("campaign_open", "prepare_townhome_geometry")
        let data = buildTownhomeStatusOverlayGeoJSON(buildings: buildings, addresses: addresses,
                orderedAddressIdsByBuilding: links, addressStatuses: statuses, addressStatusRows: rows,
                currentUserId: currentUserId, workspaceCoveredAddressIds: covered, parcels: parcels)
                ?? encodedEmptyTownhomeOverlay()
        geometryTrace.end()
        let sourceTrace = PerfTrace.begin("campaign_open", "prepare_townhome_source")
        let source = prepareTownhomeSource(data)
        sourceTrace.end()
        let linksTrace = PerfTrace.begin("campaign_open", "prepare_card_links")
        let cardLinks = cardLinks ?? cardEngagementBuildingLinks(buildings: buildings, addresses: addresses,
            orderedAddressIdsByBuilding: links)
        linksTrace.end()
        return PreparedTownhomeOverlay(data: data, cardLinks: cardLinks, source: source, context: nil, bounds: nil)
    }

    func townhomePreparationContext(key: String?, links: [String: [UUID]]) -> TownhomePreparationContext? {
        guard let key, cachedTownhomeGeometrySignature == Self.townhomeGeometrySignature(key: key, links: links) else { return nil }
        return cachedTownhomeContext
    }

    func townhomeViewportBounds() -> SessionMapBounds? {
        guard let mapView, mapView.bounds.width > 0, mapView.bounds.height > 0 else { return nil }
        let bounds = mapView.mapboxMap.coordinateBounds(for: mapView.bounds)
        return SessionMapBounds(west: bounds.southwest.longitude, south: bounds.southwest.latitude,
            east: bounds.northeast.longitude, north: bounds.northeast.latitude)
    }

    func hasPreparedTownhomeGeometry(key: String?, links: [String: [UUID]]) -> Bool {
        guard let key else { return false }
        return cachedTownhomeOverlayData != nil &&
            cachedTownhomeGeometrySignature == Self.townhomeGeometrySignature(key: key, links: links) &&
            townhomeViewportIsPrepared()
    }

    private func townhomeViewportIsPrepared() -> Bool {
        guard let prepared = cachedTownhomeBounds else { return cachedTownhomeOverlayData != nil }
        guard let viewport = townhomeViewportBounds() else { return false }
        return prepared.contains(viewport)
    }

    func cancelTownhomeViewportPreparation() {
        townhomeViewportTask?.cancel()
        townhomeViewportTask = nil
        townhomeViewportRequestID = nil
    }

    /// Camera events only query bounds. New geometry is prepared outside the
    /// interface thread, with cancellation and a buffer to avoid edge churn.
    func refreshTownhomeViewport() {
        guard let context = cachedTownhomeContext, !townhomeViewportIsPrepared(), townhomeViewportTask == nil,
              let viewport = townhomeViewportBounds(), let mapView else { return }
        let bounds = viewport.padded(fraction: 0.5)
        let statuses = latestTownhomeStatuses, rows = latestTownhomeRows
        let user = latestTownhomeUser, covered = latestTownhomeCovered
        let requestID = UUID()
        townhomeViewportRequestID = requestID
        townhomeViewportTask = Task { @MainActor [weak self, weak mapView] in
            let worker = Task.detached(priority: .userInitiated) {
                context.prepare(bounds: bounds, statuses: statuses, rows: rows, currentUserId: user, covered: covered)
            }
            let prepared = await withTaskCancellationHandler { await worker.value } onCancel: { worker.cancel() }
            guard let self, self.townhomeViewportRequestID == requestID else { return }
            self.townhomeViewportTask = nil
            self.townhomeViewportRequestID = nil
            guard !Task.isCancelled, let mapView, self.mapView === mapView,
                  self.cachedTownhomeContext?.id == context.id else { return }
            // If the camera outran this preparation, keep the current source
            // and prepare its newest viewport rather than flashing an old area.
            guard let current = self.townhomeViewportBounds(), bounds.contains(current) else {
                self.refreshTownhomeViewport()
                return
            }
            self.installTownhomeOverlay(prepared.data, on: mapView, prepared: prepared.source)
            self.cachedTownhomeBounds = bounds
            _ = self.updateCachedTownhomeStatuses(addressStatuses: self.latestTownhomeStatuses,
                addressStatusRows: self.latestTownhomeRows, currentUserId: self.latestTownhomeUser,
                workspaceCoveredAddressIds: self.latestTownhomeCovered)
        }
    }

    func updateTownhomeStatusOverlay(
        buildings: [BuildingFeature],
        addresses: [AddressFeature],
        orderedAddressIdsByBuilding: [String: [UUID]],
        addressStatuses: [UUID: AddressStatus],
        addressStatusRows: [UUID: AddressStatusRow] = [:],
        currentUserId: UUID? = nil,
        workspaceCoveredAddressIds: Set<UUID> = [],
        parcels: [ParcelFeature] = [],
        geometryCacheKey: String? = nil,
        prepared: PreparedTownhomeOverlay? = nil
    ) {
        guard let mapView = mapView else { return }
        latestTownhomeStatuses = addressStatuses
        latestTownhomeRows = addressStatusRows
        latestTownhomeUser = currentUserId
        latestTownhomeCovered = workspaceCoveredAddressIds

        var geometrySignature: Int?
        if let geometryCacheKey {
            geometrySignature = Self.townhomeGeometrySignature(key: geometryCacheKey, links: orderedAddressIdsByBuilding)
            if cachedTownhomeGeometrySignature == geometrySignature,
               (townhomeViewportIsPrepared() || (prepared == nil && cachedTownhomeContext != nil)),
               updateCachedTownhomeStatuses(addressStatuses: addressStatuses, addressStatusRows: addressStatusRows,
                    currentUserId: currentUserId, workspaceCoveredAddressIds: workspaceCoveredAddressIds) {
                // The camera can leave the buffer while another source update
                // awaits its worker. Never fall back to a full main-thread build.
                refreshTownhomeViewport()
                PerfTrace.event("farm_map", "townhome_geometry_reused")
                return
            }
        }
        let cardLinks = prepared?.cardLinks ?? Self.cardEngagementBuildingLinks(
            buildings: buildings, addresses: addresses,
            orderedAddressIdsByBuilding: orderedAddressIdsByBuilding
        )
        if cardLinks != cardBuildingIdentifiersByAddress {
            cardBuildingIdentifiersByAddress = cardLinks
            updateCardEngagement(cardEngagementRows)
        }

        let data = prepared?.data ?? Self.buildTownhomeStatusOverlayGeoJSON(
            buildings: buildings,
            addresses: addresses,
            orderedAddressIdsByBuilding: orderedAddressIdsByBuilding,
            addressStatuses: addressStatuses,
            addressStatusRows: addressStatusRows,
            currentUserId: currentUserId,
            workspaceCoveredAddressIds: workspaceCoveredAddressIds,
            parcels: parcels
        ) ?? Self.encodedEmptyTownhomeOverlay()
#if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--audit-townhome-overlays") {
            logTownhomeOverlayUnitChanges(
                buildings: buildings,
                addresses: addresses,
                orderedAddressIdsByBuilding: orderedAddressIdsByBuilding
            )
        }
#endif
        installTownhomeOverlay(data, on: mapView, prepared: prepared?.source)
        cachedTownhomeGeometrySignature = geometrySignature
        cancelTownhomeViewportPreparation()
        cachedTownhomeContext = prepared?.context
        cachedTownhomeBounds = prepared?.bounds
        // Initial camera framing can finish while a worker is preparing.
        refreshTownhomeViewport()
    }

    /// Replace only the edited row's segments, retaining every other building's overlay.
    func updateTownhomeRow(buildings: [BuildingFeature], addresses: [AddressFeature],
                           parcels: [ParcelFeature], links: [String: [UUID]],
                           statuses: [UUID: AddressStatus], rows: [UUID: AddressStatusRow],
                           currentUserId: UUID?, covered: Set<UUID>) {
        guard let mapView else { return }
        let identifiers = Set(buildings.flatMap { Self.normalizedBuildingIdentifiers(for: $0) })
        guard !identifiers.isEmpty,
              let replacement = Self.buildTownhomeStatusOverlayGeoJSON(buildings: buildings, addresses: addresses,
                orderedAddressIdsByBuilding: links, addressStatuses: statuses, addressStatusRows: rows,
                currentUserId: currentUserId, workspaceCoveredAddressIds: covered, parcels: parcels),
              let merged = Self.replacingTownhomeRows(in: cachedTownhomeOverlayData ?? Self.encodedEmptyTownhomeOverlay(),
                with: replacement, identifiers: identifiers) else { return }
        installTownhomeOverlay(merged, on: mapView)
        cachedTownhomeGeometrySignature = nil
        cachedTownhomeContext = nil
        cancelTownhomeViewportPreparation()
    }

    static func replacingTownhomeRows(in existing: Data, with replacement: Data, identifiers: Set<String>) -> Data? {
        guard var root = (try? JSONSerialization.jsonObject(with: existing)) as? [String: Any],
              let old = root["features"] as? [[String: Any]],
              let newRoot = (try? JSONSerialization.jsonObject(with: replacement)) as? [String: Any],
              let new = newRoot["features"] as? [[String: Any]] else { return nil }
        let wanted = Set(identifiers.map { $0.lowercased() })
        root["features"] = old.filter { feature in
            let properties = feature["properties"] as? [String: Any] ?? [:]
            let aliases = (properties["building_identifiers"] as? [String] ?? []) + [properties["gers_id"] as? String].compactMap { $0 }
            return !aliases.contains { wanted.contains($0.lowercased()) }
        } + new
        return try? JSONSerialization.data(withJSONObject: root, options: [.sortedKeys])
    }

    /// Returns false before geometry is available so the caller can rebuild.
    /// Does not resolve visible geometry or building/address links on a status tap.
    func updateCachedTownhomeStatuses(
        addressStatuses: [UUID: AddressStatus],
        addressStatusRows: [UUID: AddressStatusRow],
        currentUserId: UUID?,
        workspaceCoveredAddressIds: Set<UUID>
    ) -> Bool {
        latestTownhomeStatuses = addressStatuses
        latestTownhomeRows = addressStatusRows
        latestTownhomeUser = currentUserId
        latestTownhomeCovered = workspaceCoveredAddressIds
        guard let mapView, let cachedTownhomeOverlayData else { return false }
        // Avoid decoding thousands of polygons when their visual state is unchanged.
        var hasher = Hasher()
        for id in townhomeOverlayAddressIds {
            hasher.combine(id)
            let covered = workspaceCoveredAddressIds.contains(id)
            hasher.combine(covered ? "visited" : Self.overlaySegmentStatus(for: addressStatuses[id]))
            hasher.combine(covered ? "teammate" : Self.overlayVisitOwner(for: addressStatusRows[id], currentUserId: currentUserId))
        }
        let signature = hasher.finalize()
        if cachedTownhomeStatusInputSignature == signature { return true }
        guard let data = Self.updatingTownhomeOverlayStatuses(
            in: cachedTownhomeOverlayData, addressStatuses: addressStatuses,
            addressStatusRows: addressStatusRows, currentUserId: currentUserId,
            workspaceCoveredAddressIds: workspaceCoveredAddressIds
        ) else { return false }
        installTownhomeOverlay(data, on: mapView)
        cachedTownhomeStatusInputSignature = signature
        return true
    }

    private func installTownhomeOverlay(_ data: Data, on mapView: MapView, prepared: PreparedTownhomeSource? = nil) {
        if cachedTownhomeOverlayData != data { cachedTownhomeStatusInputSignature = nil }
        cachedTownhomeOverlayData = data
        let signature = prepared?.signature ?? Self.sourceSignature(for: data)
        guard lastTownhomeOverlaySignature != signature else { return }

        if let source = prepared ?? Self.prepareTownhomeSource(data) {
            mapView.mapboxMap.updateGeoJSONSource(withId: Self.townhomeOverlaySourceId, geoJSON: source.geoJSON)
            lastTownhomeOverlaySignature = signature
            townhomeOverlayFeatureIdsByBuildingIdentifier = source.featureIdsByBuilding
            townhomeOverlayAddressIds = source.addressIds
            syncTownhomeOverlayBaseStates(nextBuildingIdentifiers: Set(townhomeOverlayFeatureIdsByBuildingIdentifier.keys))
            do {
                try diamondGeometryProvider.applyCoveredTownhomeBuildings(
                    source.completeBuildingIds, on: mapView
                )
            } catch {
                print("❌ [DIAMOND] Could not update townhome coverage: \(error)")
            }
            print("✅ [MapLayer] Updated townhouse overlay source (\(source.featureCount) features)")
            // Slices can arrive or disappear after a tap as the overlay viewport changes.
            for buildingID in selectedTownhomeAddressByBuilding.keys {
                guard let state = buildingFeatureStateCache[buildingID] else { continue }
                applyBuildingFeatureState(featureId: buildingID, state: state, mapView: mapView, logSuccess: false)
            }
            replayTownhomeOverlaySelectionStates(reason: "townhome_overlay_update")
            // Only the townhome source changed; replay its engagement state
            // directly instead of rewriting every address and parcel source.
            let unitIDs = Set(townhomeOverlayFeatureIdsByBuildingIdentifier.values.flatMap { $0 })
            for id in unitIDs {
                guard let engaged = addressFeatureStateCache[id.lowercased()]?["card_engaged"] as? Bool else { continue }
                mapView.mapboxMap.setFeatureState(sourceId: Self.townhomeOverlaySourceId,
                    sourceLayerId: nil, featureId: id, state: ["card_engaged": engaged], callback: { _ in })
            }
        } else {
            print("❌ [MapLayer] Invalid prepared townhouse overlay")
        }
    }

    /// Changes only state properties. Geometry, dividers, IDs and ordering are
    /// retained exactly; a full geometry refresh replaces this snapshot.
    static func updatingTownhomeOverlayStatuses(
        in data: Data,
        addressStatuses: [UUID: AddressStatus],
        addressStatusRows: [UUID: AddressStatusRow] = [:],
        currentUserId: UUID? = nil,
        workspaceCoveredAddressIds: Set<UUID> = []
    ) -> Data? {
        guard var collection = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              var features = collection["features"] as? [[String: Any]] else { return nil }
        var changed = false
        for index in features.indices {
            guard var properties = features[index]["properties"] as? [String: Any],
                  let rawId = properties["address_id"] as? String,
                  let addressId = UUID(uuidString: rawId) else { continue }
            let covered = workspaceCoveredAddressIds.contains(addressId)
            let status = covered ? "visited" : overlaySegmentStatus(for: addressStatuses[addressId])
            let owner = covered ? "teammate" : overlayVisitOwner(for: addressStatusRows[addressId], currentUserId: currentUserId)
            guard properties["segment_status"] as? String != status ||
                  properties["visit_owner"] as? String != owner else { continue }
            properties["segment_status"] = status
            properties["visit_owner"] = owner
            features[index]["properties"] = properties
            changed = true
        }
        guard changed else { return data }
        collection["features"] = features
        return try? stableJSONData(withJSONObject: collection)
    }

    static func townhomeOverlayBuildingIdentifiers(from data: Data) -> Set<String> {
        Set(townhomeOverlayFeatureIdsByBuildingIdentifier(from: data).keys)
    }

    nonisolated static func townhomeOverlayFeatureIdsByBuildingIdentifier(from data: Data) -> [String: Set<String>] {
        guard let collection = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let features = collection["features"] as? [[String: Any]] else {
            return [:]
        }

        return townhomeOverlayFeatureIdsByBuildingIdentifier(features: features)
    }

    private nonisolated static func townhomeOverlayFeatureIdsByBuildingIdentifier(features: [[String: Any]]) -> [String: Set<String>] {
        var result: [String: Set<String>] = [:]
        for feature in features {
            guard let properties = feature["properties"] as? [String: Any],
                  let geometry = feature["geometry"] as? [String: Any],
                  let geometryType = normalizedStringValue(geometry["type"]),
                  geometryType == "polygon" || geometryType == "multipolygon",
                  let featureId = normalizedStringValue(feature["id"]) ?? normalizedStringValue(properties["address_id"]) else {
                continue
            }

            let buildingIdentifiers = Set(
                normalizedStringValues(properties["building_identifiers"])
                    + [normalizedStringValue(properties["gers_id"])].compactMap { $0 }
            )
            for buildingId in buildingIdentifiers {
                result[buildingId, default: []].insert(featureId)
            }
        }
        return result
    }

    // Hide the tiled parent only when every unit has a replacement extrusion.
    // This prevents tile simplification from showing the parent through its walls.
    nonisolated static func completeTownhomeOverlayBuildingIdentifiers(from data: Data) -> Set<String> {
        guard let collection = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let features = collection["features"] as? [[String: Any]] else { return [] }
        return completeTownhomeOverlayBuildingIdentifiers(features: features)
    }

    private nonisolated static func completeTownhomeOverlayBuildingIdentifiers(features: [[String: Any]]) -> Set<String> {
        var expected: [String: Int] = [:]
        var rendered: [String: Set<String>] = [:]
        for feature in features {
            guard let properties = feature["properties"] as? [String: Any],
                  let geometry = feature["geometry"] as? [String: Any],
                  let geometryType = normalizedStringValue(geometry["type"]),
                  geometryType == "polygon" || geometryType == "multipolygon",
                  let featureId = normalizedStringValue(feature["id"]),
                  let count = properties["unit_count"] as? Int, count >= 2 else { continue }
            let identifiers = Set(normalizedStringValues(properties["building_identifiers"])
                + [normalizedStringValue(properties["gers_id"])].compactMap { $0 })
            for id in identifiers {
                expected[id] = max(expected[id] ?? 0, count)
                rendered[id, default: []].insert(featureId)
            }
        }
        return Set(expected.compactMap { id, count in
            rendered[id]?.count == count ? id : nil
        })
    }

    private func syncTownhomeOverlayBaseStates(nextBuildingIdentifiers: Set<String>) {
        let normalizedNext = Set(
            nextBuildingIdentifiers
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
                .filter { !$0.isEmpty }
        )
        let previous = townhomeOverlayBaseStateBuildingIdentifiers
        let identifiersToEnable = normalizedNext.subtracting(previous)
        let identifiersToDisable = previous.subtracting(normalizedNext)

        for identifier in identifiersToEnable {
            updateBuildingTownhomeOverlayState(gersId: identifier, hasTownhomeOverlay: true)
        }
        for identifier in identifiersToDisable {
            updateBuildingTownhomeOverlayState(gersId: identifier, hasTownhomeOverlay: false)
        }

        townhomeOverlayBaseStateBuildingIdentifiers = normalizedNext
    }

    private nonisolated static func normalizedStringValue(_ value: Any?) -> String? {
        switch value {
        case let string as String:
            let normalized = string.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            return normalized.isEmpty ? nil : normalized
        case let number as NSNumber:
            let normalized = number.stringValue.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            return normalized.isEmpty ? nil : normalized
        case let int as Int:
            return String(int)
        case let double as Double where double.isFinite:
            return double.rounded() == double ? String(Int(double)) : String(double)
        default:
            return nil
        }
    }

    private nonisolated static func normalizedStringValues(_ value: Any?) -> [String] {
        if let values = value as? [Any] {
            return values.compactMap(normalizedStringValue)
        }
        return normalizedStringValue(value).map { [$0] } ?? []
    }

#if DEBUG
    private func logTownhomeOverlayUnitChanges(
        buildings: [BuildingFeature],
        addresses: [AddressFeature],
        orderedAddressIdsByBuilding: [String: [UUID]]
    ) {
        let audits = Self.townhomeOverlayAuditCounts(
            buildings: buildings,
            addresses: addresses,
            orderedAddressIdsByBuilding: orderedAddressIdsByBuilding
        )
        var nextCounts: [String: Int] = [:]
        var changedAudits: [TownhomeOverlayAudit] = []
        for audit in audits {
            nextCounts[audit.buildingId] = audit.renderedSliceCount
            guard lastTownhomeOverlayRenderedUnitCounts[audit.buildingId] != audit.renderedSliceCount else {
                continue
            }
            changedAudits.append(audit)
        }
        if !changedAudits.isEmpty {
            let sample = changedAudits.prefix(5).map {
                "\($0.buildingId):\($0.linkedCount)->\($0.renderedSliceCount)"
            }.joined(separator: ",")
            print(
                "🧪 [MapLayer] townhome_overlay_units_changed count=\(changedAudits.count) " +
                "sample=\(sample)"
            )
        }
        lastTownhomeOverlayRenderedUnitCounts = nextCounts
    }
#endif

    private nonisolated static func encodedEmptyTownhomeOverlay() -> Data {
        let collection: [String: Any] = [
            "type": "FeatureCollection",
            "features": [] as [[String: Any]]
        ]
        return (try? stableJSONData(withJSONObject: collection)) ?? Data()
    }

    nonisolated static func buildTownhomeStatusOverlayGeoJSON(
        buildings: [BuildingFeature],
        addresses: [AddressFeature],
        orderedAddressIdsByBuilding: [String: [UUID]],
        addressStatuses: [UUID: AddressStatus],
        addressStatusRows: [UUID: AddressStatusRow] = [:],
        currentUserId: UUID? = nil,
        workspaceCoveredAddressIds: Set<UUID> = [],
        parcels: [ParcelFeature] = []
    ) -> Data? {
        let addressContextsById = overlayAddressContextsById(addresses)
        let addressesByBuilding = Dictionary(grouping: addressContextsById.values, by: \.buildingGersId)
        let normalizedLinks = normalizedOrderedAddressIdsByBuilding(orderedAddressIdsByBuilding)
        // Resolve candidates before touching parcel geometry. Most roofs have
        // one home and require no supplemental segments or parcel inference.
        let candidates = buildings.compactMap { building -> (BuildingFeature, [String], [OverlayAddressContext])? in
            let identifiers = normalizedBuildingIdentifiers(for: building)
            let resolution = orderedAddressResolutionForTownhome(buildingIdentifiers: identifiers,
                embeddedAddressIds: building.properties.addressUUIDs, fallbackAddressId: building.properties.addressId,
                addressesById: addressContextsById, addressesByBuilding: addressesByBuilding,
                orderedAddressIdsByBuilding: normalizedLinks)
            // A lot line crossing a single home's footprint does not make it a shared roof.
            // For a partially linked row, keep the parcel slice when the building itself
            // indicates there are multiple homes.
            let properties = building.properties
            let hasSharedRoof = properties.isTownhome || properties.unitsCount > 1 || (properties.addressCount ?? 0) > 1
            let hasOneKnownUnit = hasSharedRoof && !parcels.isEmpty && resolution.addresses.count == 1
            guard shouldRenderTownhomeOverlay(for: resolution.addresses) || hasOneKnownUnit else { return nil }
            return (building, identifiers, resolution.addresses)
        }
        guard !candidates.isEmpty else { return encodedEmptyTownhomeOverlay() }
        let candidateAddressIds = Set(candidates.flatMap { $0.2.map(\.id) })
        // Index once: each multi-home building needs only parcels linked to its
        // own addresses. Scanning every parcel for every building freezes large farms.
        var parcelIndicesByAddress: [UUID: [Int]] = [:]
        var parcelIndicesByAlias: [String: Set<Int>] = [:]
        var addressIdsByParcelIndex: [Int: Set<UUID>] = [:]
        for (index, parcel) in parcels.enumerated() {
            for alias in [parcel.id, parcel.properties.id, parcel.properties.parcelId, parcel.properties.externalId].compactMap({ $0?.lowercased() }) {
                parcelIndicesByAlias[alias, default: []].insert(index)
            }
            let rawIds = [parcel.properties.addressId].compactMap { $0 } + (parcel.properties.addressIds ?? [])
            for id in Set(rawIds.compactMap(UUID.init(uuidString:))) {
                parcelIndicesByAddress[id, default: []].append(index)
                addressIdsByParcelIndex[index, default: []].insert(id)
            }
        }
        // Newly created addresses can carry the parcel relationship before the
        // parcel source has been refreshed. Resolve aliases only when unique.
        for address in addresses {
            guard let rawId = address.properties.id ?? address.id, let id = UUID(uuidString: rawId) else { continue }
            let matches = Set([address.properties.parcelId, address.properties.campaignParcelId]
                .compactMap { $0?.lowercased() }.flatMap { parcelIndicesByAlias[$0] ?? [] })
            guard matches.count == 1, let index = matches.first else { continue }
            if !(parcelIndicesByAddress[id] ?? []).contains(index) {
                parcelIndicesByAddress[id, default: []].append(index)
            }
            addressIdsByParcelIndex[index, default: []].insert(id)
        }

        // Resolve older pins that predate parcel links from their saved position.
        // A small spatial index avoids scanning an entire farm for every home.
        struct ParcelCell: Hashable { let x: Int; let y: Int }
        let cellSize = 0.001
        func cell(_ x: Double, _ y: Double) -> ParcelCell {
            ParcelCell(x: Int(floor(x / cellSize)), y: Int(floor(y / cellSize)))
        }
        let needsParcelInference = candidateAddressIds.contains { (parcelIndicesByAddress[$0] ?? []).isEmpty }
        // Include other unlinked pins in ambiguity checks, even when their roof
        // needs no segment. Two homes in one unlinked parcel must remain unresolved.
        let unlinkedAddresses = needsParcelInference ? addresses.filter { address in
            guard let rawId = address.properties.id ?? address.id, let id = UUID(uuidString: rawId) else { return false }
            return (parcelIndicesByAddress[id] ?? []).isEmpty
        } : []
        var parcelsByCell: [ParcelCell: [Int]] = [:]
        for (index, parcel) in parcels.enumerated() where !unlinkedAddresses.isEmpty {
            let points = polygonRings(from: parcel.geometry).flatMap { $0 }.filter { $0.count >= 2 && $0[0].isFinite && $0[1].isFinite }
            guard let minX = points.map({ $0[0] }).min(), let maxX = points.map({ $0[0] }).max(),
                  let minY = points.map({ $0[1] }).min(), let maxY = points.map({ $0[1] }).max() else { continue }
            let low = cell(minX, minY), high = cell(maxX, maxY)
            // Do not expand unusually large or invalid polygons into an unbounded grid.
            guard high.x - low.x <= 20, high.y - low.y <= 20 else { continue }
            for x in low.x...high.x { for y in low.y...high.y {
                parcelsByCell[ParcelCell(x: x, y: y), default: []].append(index)
            } }
        }
        var inferredAddressesByParcel: [Int: Set<UUID>] = [:]
        for address in unlinkedAddresses {
            guard let rawId = address.properties.id ?? address.id, let id = UUID(uuidString: rawId),
                  (parcelIndicesByAddress[id] ?? []).isEmpty,
                  let point = address.geometry.asPoint, point.count >= 2,
                  point[0].isFinite, point[1].isFinite else { continue }
            let matches = (parcelsByCell[cell(point[0], point[1])] ?? []).filter { index in
                guard let geometry = parcels[index].geometry.nativeGeometry else { return false }
                return CanonicalParcelFieldGeometry.contains(point, in: geometry)
            }
            guard matches.count == 1, let index = matches.first,
                  (addressIdsByParcelIndex[index] ?? []).isEmpty else { continue }
            inferredAddressesByParcel[index, default: []].insert(id)
        }
        for (index, ids) in inferredAddressesByParcel where ids.count == 1 {
            guard let id = ids.first else { continue }
            parcelIndicesByAddress[id] = [index]
            addressIdsByParcelIndex[index, default: []].insert(id)
        }

        var featureDictionaries: [[String: Any]] = []

        for (building, buildingIdentifiers, linkedAddresses) in candidates {
            let gersId = (building.properties.canonicalBuildingIdentifier ?? building.id ?? "").lowercased()
            guard !gersId.isEmpty else { continue }

            let polygons = polygonRings(from: building.geometry)
            guard !polygons.isEmpty else { continue }

            let height = max(
                building.properties.heightM ?? building.properties.height,
                Self.defaultBuildingExtrusionHeight
            ) * Self.buildingExtrusionHeightScale
            let base = max(
                0,
                min(
                    building.properties.minHeight * Self.buildingExtrusionHeightScale,
                    height - 0.01
                )
            )
            let roofOverlayBase = height + Self.townhomeOverlayHeightLift
            let overlayHeight = roofOverlayBase + Self.townhomeOverlayPlateThickness
            let dividerHeight = overlayHeight + Self.townhomeDividerLineLift
            let sliceIndices = townhomeSliceIndices(polygons: polygons, addresses: linkedAddresses)

            let parcelIndices = Set(linkedAddresses.flatMap { parcelIndicesByAddress[$0.id] ?? [] }).sorted()
            let relevantParcels = parcelIndices.map { index -> ParcelFeature in
                let parcel = parcels[index], p = parcel.properties
                return ParcelFeature(id: parcel.id, geometry: parcel.geometry,
                    properties: .init(id: p.id, parcelId: p.parcelId, externalId: p.externalId,
                        source: p.source, areaSqm: p.areaSqm,
                        addressIds: (addressIdsByParcelIndex[index] ?? []).map(\.uuidString)))
            }
            let allAddressIds = linkedAddresses.map(\.id)
            guard linkedAddresses.count > 1 || !relevantParcels.isEmpty else { continue }
            let completeSegments = parcelAlignedTownhomeSegments(
                buildingPolygons: polygons, addressIds: allAddressIds, parcels: relevantParcels
            )
            // A single address covering the roof already gets its status from the building layer.
            if linkedAddresses.count == 1, completeSegments != nil { continue }
            // Preserve known parcel boundaries even when another home is unlinked
            // or the parcel and building datasets have a small coverage gap.
            let uniquelyLinkedIds = allAddressIds.filter { id in
                guard let indices = parcelIndicesByAddress[id], indices.count == 1, let parcelIndex = indices.first else { return false }
                return addressIdsByParcelIndex[parcelIndex] == Set([id])
            }
            let parcelSegments = completeSegments ?? (uniquelyLinkedIds.isEmpty ? nil : parcelAlignedTownhomeSegments(
                buildingPolygons: polygons, addressIds: uniquelyLinkedIds, parcels: relevantParcels,
                allowPartialSingleParcel: true
            ))
            let hasParcelEvidence = !relevantParcels.isEmpty
            for (index, address) in linkedAddresses.enumerated() {
                let sliceIndex = sliceIndices[address.id] ?? index
                let startFraction = Double(sliceIndex) / Double(linkedAddresses.count)
                let endFraction = Double(sliceIndex + 1) / Double(linkedAddresses.count)

                let segment = hasParcelEvidence ? parcelSegments?[address.id] : slicedPolygons(
                    polygons: polygons,
                    startFraction: startFraction,
                    endFraction: endFraction
                )
                guard let clippedPolygons = segment, !clippedPolygons.isEmpty else {
                    continue
                }
                // Extend each status segment to the building's exterior walls.
                let displayPolygons = clippedPolygons

                let properties: [String: Any] = [
                    "gers_id": gersId,
                    "building_identifiers": buildingIdentifiers,
                    "address_id": address.id.uuidString.lowercased(),
                    "unit_index": index,
                    "unit_count": linkedAddresses.count,
                    "segment_status": workspaceCoveredAddressIds.contains(address.id) ? "visited" : overlaySegmentStatus(for: addressStatuses[address.id]),
                    "visit_owner": workspaceCoveredAddressIds.contains(address.id) ? "teammate" : overlayVisitOwner(for: addressStatusRows[address.id], currentUserId: currentUserId),
                    "height": height,
                    "height_m": height,
                    "min_height": base,
                    "overlay_height": overlayHeight,
                    "overlay_base": base
                ]

                var feature: [String: Any] = [
                    "type": "Feature",
                    "properties": properties,
                    "id": address.id.uuidString.lowercased()
                ]
                if displayPolygons.count == 1 {
                    feature["geometry"] = [
                        "type": "Polygon",
                        "coordinates": [displayPolygons[0]]
                    ]
                } else {
                    feature["geometry"] = [
                        "type": "MultiPolygon",
                        "coordinates": displayPolygons.map { [$0] }
                    ]
                }
                featureDictionaries.append(feature)
            }

            let dividerLines = !hasParcelEvidence ? townhomeDividerLineStrings(
                polygons: polygons,
                unitCount: linkedAddresses.count
            ) : []
            for (dividerIndex, line) in dividerLines.enumerated() {
                guard line.count >= 2 else { continue }
                featureDictionaries.append([
                    "type": "Feature",
                    "id": "\(gersId)-divider-\(dividerIndex)",
                    "properties": [
                        "gers_id": gersId,
                        "feature_kind": "divider",
                        "unit_count": linkedAddresses.count,
                        "height": height,
                        "height_m": height,
                        "min_height": base,
                        "overlay_height": dividerHeight,
                        "overlay_base": base
                    ],
                    "geometry": [
                        "type": "LineString",
                        "coordinates": line
                    ]
                ])

            }
        }

        let collection: [String: Any] = [
            "type": "FeatureCollection",
            "features": featureDictionaries
        ]
        return try? stableJSONData(withJSONObject: collection)
    }
    
    /// Allow a manual map refresh to reapply labels even when their data has not changed.
    func invalidateAddressNumberRendering() {
        lastAddressNumbersSourceSignature = nil
        lastAddressNumbersVisible = nil
        lastAppliedDiamondAddressNumberVisibility = nil
    }

    /// Update addresses source: convert Point features to circle-polygon features (fill extrusions) then update source
    private var addressOverlayFeatureIDs = Set<String>()
    private var numberOverlayFeatureIDs = Set<String>()

    /// Remove superseded editable markers as well as excluding their PMTiles
    /// features. Partial upserts otherwise leave a stale second pin on the lot.
    /// Publish only the changed points and labels; the full relationship refresh
    /// can follow without delaying feedback for a tap-to-place edit.
    func moveAddressPinsImmediately(_ addresses: [AddressFeature]) throws {
        guard let mapView else { throw NSError(domain: "AddressOverlay", code: 1) }
        let ids = Set(addresses.compactMap { ($0.properties.id ?? $0.id)?.lowercased() })
        try upsertPlacedAddressFeatures(addresses: addresses, buildings: [], links: [:])
        try diamondGeometryProvider.excludeCanonicalAddressesImmediately(ids, on: mapView)
    }

    func removeAddressPinsImmediately(_ ids: Set<String>) {
        guard let mapView, !ids.isEmpty else { return }
        removePlacedAddressFeatures(ids)
        do { try diamondGeometryProvider.excludeCanonicalAddressesImmediately(ids, on: mapView) }
        catch { print("[MapLayer] Could not hide tile pins immediately: \(error)") }
    }

    func removePlacedAddressFeatures(_ ids: Set<String>) {
        guard let map = mapView?.mapboxMap, !ids.isEmpty else { return }
        let normalized = Set(ids.map { $0.lowercased() })
        let markerIDs = addressOverlayFeatureIDs.intersection(normalized)
        let labelIDs = numberOverlayFeatureIDs.intersection(normalized)
        if !markerIDs.isEmpty { map.removeGeoJSONSourceFeatures(forSourceId: Self.addressesSourceId, featureIds: Array(markerIDs)) }
        if !labelIDs.isEmpty { map.removeGeoJSONSourceFeatures(forSourceId: Self.addressNumbersSourceId, featureIds: Array(labelIDs)) }
        addressOverlayFeatureIDs.subtract(normalized)
        numberOverlayFeatureIDs.subtract(normalized)
    }

    /// Partial source updates are queued by Mapbox. Only changed homes are
    /// serialized; existing corrections and feature states stay in their source.
    func upsertPlacedAddressFeatures(addresses: [AddressFeature], buildings: [BuildingFeature],
                                     links: [String: [UUID]]) throws {
        guard let mapView, mapView.mapboxMap.sourceExists(withId: Self.addressesSourceId),
              mapView.mapboxMap.sourceExists(withId: Self.addressNumbersSourceId) else {
            throw NSError(domain: "AddressOverlay", code: 1)
        }
        let ids = Set(addresses.compactMap { ($0.properties.id ?? $0.id)?.lowercased() })
        let labels = try JSONDecoder().decode(FeatureCollection.self, from: Self.smartAddressLabelPointCollection(
            addresses: addresses, buildings: buildings, orderedAddressIdsByBuilding: links))
        let points = try Self.smartAddressMarkerPointCollection(addresses: addresses, buildings: buildings,
            orderedAddressIdsByBuilding: links)
        let circles = try JSONDecoder().decode(FeatureCollection.self, from: Self.convertAddressPointsToCirclePolygons(
            points, radiusMeters: 2, height: Self.addressMarkerExtrusionHeight, segments: 12))
        func apply(_ input: [Feature], source: String, known: inout Set<String>) {
            let features = input.filter { feature in
                if case .string(let id)? = feature.identifier { return ids.contains(id.lowercased()) }
                return false
            }
            let existing = features.filter { feature in
                if case .string(let id)? = feature.identifier { return known.contains(id.lowercased()) }
                return false
            }
            let added = features.filter { feature in
                if case .string(let id)? = feature.identifier { return !known.contains(id.lowercased()) }
                return false
            }
            if !existing.isEmpty { mapView.mapboxMap.updateGeoJSONSourceFeatures(forSourceId: source, features: existing) }
            if !added.isEmpty { mapView.mapboxMap.addGeoJSONSourceFeatures(forSourceId: source, features: added) }
            for feature in features { if case .string(let id)? = feature.identifier { known.insert(id.lowercased()) } }
        }
        apply(labels.features, source: Self.addressNumbersSourceId, known: &numberOverlayFeatureIDs)
        apply(circles.features, source: Self.addressesSourceId, known: &addressOverlayFeatureIDs)
        lastAddressNumbersSourceSignature = nil
        lastAddressesSourceSignature = nil
        cachedAddressPointSignature = nil
        cachedAddressPolygonData = nil
        replayCachedAddressFeatureStates(reason: "partial_address_placement", featureIDs: ids)
    }

    func updateAddressNumberLabels(
        addresses: [AddressFeature],
        buildings: [BuildingFeature],
        orderedAddressIdsByBuilding: [String: [UUID]]
    ) {
        guard let mapView = mapView else { return }

        do {
            let labelPointData = try Self.smartAddressLabelPointCollection(
                addresses: addresses,
                buildings: buildings,
                orderedAddressIdsByBuilding: orderedAddressIdsByBuilding
            )

            #if DEBUG
            let generatedLabelCount = (try? JSONSerialization.jsonObject(with: labelPointData) as? [String: Any])
                .flatMap { $0["features"] as? [[String: Any]] }?.count ?? 0
            print(
                "🧪 [MAP_LABELS] addresses=\(addresses.count) buildings=\(buildings.count) " +
                "explicitLinks=\(orderedAddressIdsByBuilding.count) generated=\(generatedLabelCount)"
            )
            #endif
            let labelSignature = Self.sourceSignature(for: labelPointData)
            guard lastAddressNumbersSourceSignature != labelSignature else { return }
            let labelGeoJSON = try JSONDecoder().decode(GeoJSONObject.self, from: labelPointData)
            let collection = try JSONDecoder().decode(FeatureCollection.self, from: labelPointData)
            numberOverlayFeatureIDs = Set(collection.features.compactMap { feature in
                if case .string(let id)? = feature.identifier { return id.lowercased() }; return nil
            })
            mapView.mapboxMap.updateGeoJSONSource(withId: Self.addressNumbersSourceId, geoJSON: labelGeoJSON)
            lastAddressNumbersSourceSignature = labelSignature
        } catch {
            print("❌ [MapLayer] Error updating address number labels: \(error)")
        }
    }

    func updateAddresses(
        _ data: Data,
        addresses: [AddressFeature] = [],
        buildings: [BuildingFeature] = [],
        orderedAddressIdsByBuilding: [String: [UUID]] = [:],
        sparseOverlay: Bool = false
    ) {
        guard let mapView = mapView else { return }
        
        do {
            let pointData: Data
            if !addresses.isEmpty, !buildings.isEmpty {
                let relevantBuildings = sparseOverlay
                    ? Self.buildingsRelevantToAddressMarkers(addresses: addresses, buildings: buildings, orderedAddressIdsByBuilding: orderedAddressIdsByBuilding)
                    : buildings
                pointData = try Self.smartAddressMarkerPointCollection(
                    addresses: addresses,
                    buildings: relevantBuildings,
                    orderedAddressIdsByBuilding: orderedAddressIdsByBuilding
                )
            } else {
                pointData = data
            }

            let pointSignature = Self.sourceSignature(for: pointData)
            let pointCount = (try? JSONSerialization.jsonObject(with: pointData) as? [String: Any]).flatMap { $0["features"] as? [[String: Any]] }?.count ?? 0
            let polygonData: Data
            if cachedAddressPointSignature == pointSignature, let cachedAddressPolygonData {
                polygonData = cachedAddressPolygonData
            } else {
                polygonData = try Self.convertAddressPointsToCirclePolygons(
                    pointData,
                    radiusMeters: 2.0,
                    height: Self.addressMarkerExtrusionHeight,
                    segments: 12
                )
                cachedAddressPointSignature = pointSignature
                cachedAddressPolygonData = polygonData
            }
            let polygonSignature = Self.sourceSignature(for: polygonData)
            guard lastAddressesSourceSignature != polygonSignature else { return }
            let renderedFeatures = (try? JSONSerialization.jsonObject(with: polygonData) as? [String: Any])
                .flatMap { $0["features"] as? [[String: Any]] } ?? []
            let polygonCount = renderedFeatures.filter { feature in
                guard let geometry = feature["geometry"] as? [String: Any],
                      let type = geometry["type"] as? String else { return false }
                return type == "Polygon" || type == "MultiPolygon"
            }.count
            let manualPinCount = renderedFeatures.filter { feature in
                guard let geometry = feature["geometry"] as? [String: Any],
                      geometry["type"] as? String == "Polygon",
                      let properties = feature["properties"] as? [String: Any] else { return false }
                return Self.isManualPinMarkerProperties(properties)
            }.count
            print("🔍 [MapLayer] Address render source: \(pointCount) points → \(polygonCount) extrusion polygon(s), \(manualPinCount) manual round marker(s)")
            if polygonCount == 0, manualPinCount == 0, pointCount > 0 {
                print("⚠️ [MapLayer] No circle polygons produced; check Point geometry in address GeoJSON")
            }
            let geoJSON = try JSONDecoder().decode(GeoJSONObject.self, from: polygonData)
            addressOverlayFeatureIDs = Set(renderedFeatures.compactMap { ($0["id"] as? String)?.lowercased() })
            mapView.mapboxMap.updateGeoJSONSource(withId: Self.addressesSourceId, geoJSON: geoJSON)
            if manualPinCount > 0 {
                ensureManualPinLayers()
                print(
                    "🔍 [MapLayer] Manual pin layers presence base=\(mapView.mapboxMap.layerExists(withId: Self.manualPinBaseLayerId)) " +
                    "top=\(mapView.mapboxMap.layerExists(withId: Self.manualPinLayerId)) " +
                    "source=\(mapView.mapboxMap.sourceExists(withId: Self.addressesSourceId))"
                )
            }
            applyAddressExtrusionVisibilityIfNeeded()
            lastAddressesSourceSignature = polygonSignature
            replayCachedAddressFeatureStates(reason: "geojson_addresses_update", featureIDs: Set(renderedFeatures.compactMap { ($0["id"] as? String)?.lowercased() }))
            let renderedFeatureCount = renderedFeatures.count
            if renderedFeatureCount > 0 {
                print("✅ [MapLayer] Updated addresses source (\(Self.addressesSourceId)) features=\(renderedFeatureCount) polygons=\(polygonCount) manualPins=\(manualPinCount) (layer minZoom=\(Self.addressMarkersLayerMinZoom))")
            } else {
                print("✅ [MapLayer] Updated addresses source (\(Self.addressesSourceId)) features=0")
            }
        } catch {
            print("❌ [MapLayer] Error updating addresses: \(error)")
        }
    }

    private func applyAddressExtrusionVisibilityIfNeeded() {
        defer { applyFarmCycleStyle() }
        guard let mapView = mapView else { return }
        let visibility: Visibility = addressExtrusionsVisible ? .visible : .none

        if mapView.mapboxMap.layerExists(withId: Self.addressesLayerId) {
            try? mapView.mapboxMap.updateLayer(withId: Self.addressesLayerId, type: FillExtrusionLayer.self) {
                $0.visibility = .constant(visibility)
            }
        }

        for id in [Self.selectedAddressesLayerId, "farm-live-address-pins"] where mapView.mapboxMap.layerExists(withId: id) {
            try? mapView.mapboxMap.updateLayer(withId: id, type: FillExtrusionLayer.self) {
                $0.visibility = .constant(visibility)
            }
        }
        for id in ["farm-live-address-numbers", "farm-live-address-numbers-shadow"] where mapView.mapboxMap.layerExists(withId: id) {
            try? mapView.mapboxMap.updateLayer(withId: id, type: SymbolLayer.self) {
                $0.symbolZOffset = .expression(Self.addressNumberElevationExpression(isAddressMode: addressExtrusionsVisible))
            }
        }

        for layerId in [Self.manualPinBaseLayerId, Self.manualPinLayerId] where mapView.mapboxMap.layerExists(withId: layerId) {
            try? mapView.mapboxMap.updateLayer(withId: layerId, type: FillExtrusionLayer.self) {
                $0.visibility = .constant(.none)
            }
        }
    }

    /// Kept for older call sites, but intentionally no-ops now.
    /// Flattening extrusions during pitch/rotate made buildings appear to shrink.
    func setInteractionQualityMode(_ active: Bool) {
        isInteractionQualityModeActive = false
    }

    private func updateBuildingInteractionQuality(
        _ active: Bool,
        layerId: String,
        heightExpression: Exp,
        baseExpression: Exp,
        on map: MapboxMap
    ) {
        guard map.layerExists(withId: layerId) else { return }
        try? map.updateLayer(withId: layerId, type: FillExtrusionLayer.self) { layer in
            layer.fillExtrusionHeight = active
                ? .constant(Self.interactionBuildingExtrusionHeight)
                : .expression(heightExpression)
            layer.fillExtrusionBase = active
                ? .constant(0)
                : .expression(baseExpression)
            layer.fillExtrusionHeightTransition = StyleTransition(duration: active ? 0 : 0.14, delay: 0)
        }
    }

    private func updateAddressInteractionQuality(_ active: Bool, layerId: String, on map: MapboxMap) {
        guard map.layerExists(withId: layerId) else { return }
        try? map.updateLayer(withId: layerId, type: FillExtrusionLayer.self) { layer in
            layer.fillExtrusionHeight = active
                ? .constant(Self.interactionAddressExtrusionHeight)
                : .expression(Self.addressMarkerExtrusionHeightExpression)
            layer.fillExtrusionBase = active
                ? .constant(0)
                : .expression(Self.addressMarkerExtrusionBaseExpression)
            layer.fillExtrusionHeightTransition = StyleTransition(duration: active ? 0 : 0.14, delay: 0)
        }
    }

    func updateManualAddressPreview(coordinate: CLLocationCoordinate2D?) {
        guard let mapView = mapView else { return }
        guard mapView.mapboxMap.sourceExists(withId: Self.manualAddressPreviewSourceId) else { return }

        let geoJSON: GeoJSONObject
        if let coordinate {
            do {
                let pointData = try Self.pointFeatureCollectionData(
                    coordinate: coordinate,
                    id: "manual-address-preview",
                    properties: [
                        "id": "manual-address-preview",
                        "height": Self.addressMarkerExtrusionHeight
                    ]
                )
                let polygonData = try Self.convertAddressPointsToCirclePolygons(
                    pointData,
                    radiusMeters: 2.0,
                    height: Self.addressMarkerExtrusionHeight,
                    segments: 36
                )
                geoJSON = try JSONDecoder().decode(GeoJSONObject.self, from: polygonData)
            } catch {
                print("❌ [MapLayer] Error updating manual address preview: \(error)")
                return
            }
        } else {
            geoJSON = .featureCollection(FeatureCollection(features: []))
        }

        mapView.mapboxMap.updateGeoJSONSource(
            withId: Self.manualAddressPreviewSourceId,
            geoJSON: geoJSON
        )
    }

    func clearManualAddressPreview() {
        updateManualAddressPreview(coordinate: nil)
    }

    func updateTeammatePresence(
        _ teammates: [SharedCanvassingTeammate],
        wolfyStyles: [UUID: SharedWolfyMapStyle] = [:]
    ) {
        guard let mapView = mapView else { return }
        guard mapView.mapboxMap.sourceExists(withId: Self.teammatePresenceSourceId) else { return }

        let activeIDs = Set(teammates.map(\.userId))
        for id in teammateWolfRenderers.keys.filter({ !activeIDs.contains($0) }) {
            teammateWolfRenderers[id]?.setVisible(false)
            try? mapView.mapboxMap.removeLayer(withId: "campaign-peer-wolf-\(id.uuidString.lowercased())")
            teammateWolfRenderers.removeValue(forKey: id)
        }
        for teammate in teammates {
            let id = "campaign-peer-wolf-\(teammate.userId.uuidString.lowercased())"
            let coordinate = CLLocationCoordinate2D(latitude: teammate.latitude, longitude: teammate.longitude)
            if !mapView.mapboxMap.layerExists(withId: id) {
                let renderer = WolfyMapPrototypeRenderer(origin: coordinate, drawAboveBuildings: true)
                if (try? mapView.mapboxMap.addCustomLayer(withId: id, layerHost: renderer, layerPosition: nil)) != nil {
                    teammateWolfRenderers[teammate.userId] = renderer
                }
            }
            if let renderer = teammateWolfRenderers[teammate.userId] {
                let style = wolfyStyles[teammate.userId]
                renderer.setAppearance(style?.appearance ?? WolfyAppearance())
                renderer.setEquipment(style?.equipment ?? [:])
                renderer.setGrowthStage(style?.growthStage ?? 1)
                renderer.updateLocation(coordinate, heading: nil, speed: 0, animated: true)
                renderer.setVisible(true)
            }
        }
        mapView.mapboxMap.triggerRepaint()

        let collection: [String: Any] = [
            "type": "FeatureCollection",
            "features": teammates.map { teammate in
                [
                    "type": "Feature",
                    "id": teammate.userId.uuidString.lowercased(),
                    "geometry": [
                        "type": "Point",
                        "coordinates": [teammate.longitude, teammate.latitude]
                    ],
                    "properties": [
                        "initials": teammate.initials,
                        "display_name": teammate.displayName,
                        "freshness": teammate.freshness == .stale ? "stale" : "live",
                        "presence_status": teammate.presenceStatus.rawValue,
                        "opacity": teammate.opacity
                    ]
                ]
            }
        ]

        guard let data = try? Self.stableJSONData(withJSONObject: collection) else { return }
        let signature = Self.sourceSignature(for: data)
        guard lastTeammatePresenceSignature != signature else { return }

        do {
            let geoJSON = try JSONDecoder().decode(GeoJSONObject.self, from: data)
            mapView.mapboxMap.updateGeoJSONSource(withId: Self.teammatePresenceSourceId, geoJSON: geoJSON)
            lastTeammatePresenceSignature = signature
        } catch {
            print("❌ [MapLayer] Error updating teammate presence: \(error)")
        }
    }

    func updateAddressNumberLabelVisibility(isVisible: Bool) {
        guard let mapView = mapView else { return }
        guard lastAddressNumbersVisible != isVisible else { return }
        guard mapView.mapboxMap.layerExists(withId: Self.addressNumbersLayerId) else { return }

        do {
            for layerId in [Self.addressNumbersLayerId, Self.addressNumbersLayerId + "-shadow"]
                where mapView.mapboxMap.layerExists(withId: layerId) {
                try mapView.mapboxMap.updateLayer(withId: layerId, type: SymbolLayer.self) {
                    $0.visibility = .constant(isVisible ? .visible : .none)
                }
            }
            if mapView.mapboxMap.layerExists(withId: Self.addressLabelHitboxLayerId) {
                try mapView.mapboxMap.updateLayer(withId: Self.addressLabelHitboxLayerId, type: CircleLayer.self) {
                    $0.visibility = .constant(isVisible ? .visible : .none)
                }
            }
            lastAddressNumbersVisible = isVisible
        } catch {
            print("❌ [MapLayer] Error updating address number label visibility: \(error)")
        }
    }

    func updateAddressHouseIconVisibility(isVisible: Bool) {
        guard let mapView = mapView else { return }
        guard mapView.mapboxMap.layerExists(withId: Self.addressHouseIconLayerId) else { return }

        do {
            try mapView.mapboxMap.updateLayer(withId: Self.addressHouseIconLayerId, type: SymbolLayer.self) {
                $0.visibility = .constant(isVisible ? .visible : .none)
            }
        } catch {
            print("❌ [MapLayer] Error updating address house emblem visibility: \(error)")
        }
    }

    /// Address mode intentionally keeps addresses and parcels visible across the full camera range.
    /// Building mode restores the normal zoom ramps so the standard map remains uncluttered.
    func updateAddressModeZoomVisibility(isAddressMode: Bool) {
        desiredAddressModeZoomVisibility = isAddressMode
        guard let mapView = mapView else { return }
        guard let map = mapView.mapboxMap else { return }
        let addressMinZoom = isAddressMode ? Self.addressModeMinimumZoom : Self.addressMarkersLayerMinZoom
        // House numbers become noisy and unreadable in an overview. Keep the same
        // close-range cutoff in every map mode, including address mode.
        let addressLabelMinZoom = Self.addressNumbersLayerMinZoom
        let parcelMinZoom = isAddressMode ? Self.addressModeMinimumZoom : Self.parcelsOverviewMinZoom
        let parcelMaxZoom = isAddressMode ? Self.addressModeMaximumZoom : Self.parcelsOverviewMaxZoom

        if map.layerExists(withId: Self.addressesLayerId) {
            try? map.updateLayer(withId: Self.addressesLayerId, type: FillExtrusionLayer.self) {
                $0.minZoom = addressMinZoom
                $0.fillExtrusionOpacity = isAddressMode
                    ? .constant(1.0)
                    : .expression(Self.addressMarkersZoomOpacityExpression)
            }
        }

        if map.layerExists(withId: Self.selectedAddressesLayerId) {
            try? map.updateLayer(withId: Self.selectedAddressesLayerId, type: FillExtrusionLayer.self) {
                $0.minZoom = addressMinZoom
            }
        }

        for layerId in [Self.manualPinBaseLayerId, Self.manualPinLayerId] where map.layerExists(withId: layerId) {
            try? map.updateLayer(withId: layerId, type: FillExtrusionLayer.self) {
                $0.minZoom = addressMinZoom
            }
        }

        for layerId in [Self.addressNumbersLayerId, Self.addressNumbersLayerId + "-shadow"] where map.layerExists(withId: layerId) {
            try? map.updateLayer(withId: layerId, type: SymbolLayer.self) {
                $0.minZoom = addressLabelMinZoom
                $0.textOpacity = .expression(Self.addressNumbersZoomOpacityExpression)
                $0.filter = Self.addressNumberLabelFilter(isAddressMode: isAddressMode)
                $0.symbolZOffset = .expression(Self.addressNumberElevationExpression(isAddressMode: isAddressMode))
                $0.textOffset = .expression(
                    Exp(.switchCase) {
                        Self.manualPinMarkerExpression
                        Exp(.literal) { [0.0, 0.0] }
                        isAddressMode
                        Exp(.literal) { [0.0, 0.0] }
                        Exp(.literal) { [0.0, -0.35] }
                    }
                )
            }
        }

        if map.layerExists(withId: Self.addressLabelHitboxLayerId) {
            try? map.updateLayer(withId: Self.addressLabelHitboxLayerId, type: CircleLayer.self) {
                $0.minZoom = addressLabelMinZoom
                $0.filter = Self.addressNumberLabelFilter(isAddressMode: isAddressMode)
            }
        }

        if map.layerExists(withId: Self.addressHouseIconLayerId) {
            try? map.updateLayer(withId: Self.addressHouseIconLayerId, type: SymbolLayer.self) {
                $0.minZoom = addressMinZoom
                $0.maxZoom = isAddressMode ? Self.addressModeMaximumZoom : 15.4
                $0.iconOpacity = isAddressMode
                    ? .constant(1.0)
                    : .expression(Self.addressHouseIconsZoomOpacityExpression)
            }
        }

        if map.layerExists(withId: Self.parcelsFillLayerId) {
            try? map.updateLayer(withId: Self.parcelsFillLayerId, type: FillLayer.self) {
                $0.minZoom = parcelMinZoom
                $0.maxZoom = parcelMaxZoom
                $0.fillOpacity = isAddressMode
                    ? .expression(Self.addressModeParcelFillOpacityExpression)
                    : .expression(Self.parcelOverviewFillOpacityExpression)
            }
        }

        if map.layerExists(withId: Self.parcelsLineLayerId) {
            try? map.updateLayer(withId: Self.parcelsLineLayerId, type: LineLayer.self) {
                $0.minZoom = parcelMinZoom
                $0.maxZoom = parcelMaxZoom
                $0.lineOpacity = isAddressMode
                    ? .expression(Self.addressModeParcelLineOpacityExpression)
                    : .expression(Self.parcelOverviewLineOpacityExpression)
                $0.lineWidth = .expression(
                    isAddressMode
                        ? Self.addressModeParcelLineWidthExpression
                        : Self.parcelOverviewLineWidthExpression
                )
            }
        }

        updateDiamondAddressModeZoomVisibility(isAddressMode: isAddressMode)
    }

    private func updateDiamondAddressModeZoomVisibility(isAddressMode: Bool) {
        guard let mapView = mapView else { return }
        guard let map = mapView.mapboxMap else { return }
        let addressMinZoom = isAddressMode
            ? Self.addressModeMinimumZoom
            : VectorTileDiamondGeometryProvider.addressLayerMinZoom
        let addressLabelMinZoom = VectorTileDiamondGeometryProvider.addressNumberLayerMinZoom
        let parcelMinZoom = isAddressMode
            ? Self.addressModeMinimumZoom
            : VectorTileDiamondGeometryProvider.parcelOverviewMinZoom
        let parcelMaxZoom = isAddressMode
            ? Self.addressModeMaximumZoom
            : VectorTileDiamondGeometryProvider.parcelOverviewMaxZoom

        if map.layerExists(withId: VectorTileDiamondGeometryProvider.addressCircleLayerId) {
            try? map.updateLayer(withId: VectorTileDiamondGeometryProvider.addressCircleLayerId, type: FillExtrusionLayer.self) {
                $0.minZoom = addressMinZoom
            }
            try? map.updateLayer(withId: VectorTileDiamondGeometryProvider.addressCircleLayerId, type: CircleLayer.self) {
                $0.minZoom = addressMinZoom
            }
        }

        if map.layerExists(withId: VectorTileDiamondGeometryProvider.selectedAddressCircleLayerId) {
            try? map.updateLayer(withId: VectorTileDiamondGeometryProvider.selectedAddressCircleLayerId, type: FillExtrusionLayer.self) {
                $0.minZoom = addressMinZoom
            }
            try? map.updateLayer(withId: VectorTileDiamondGeometryProvider.selectedAddressCircleLayerId, type: CircleLayer.self) {
                $0.minZoom = addressMinZoom
            }
        }

        for layerId in [VectorTileDiamondGeometryProvider.addressNumberLayerId, VectorTileDiamondGeometryProvider.addressNumberLayerId + "-shadow"] where map.layerExists(withId: layerId) {
            try? map.updateLayer(withId: layerId, type: SymbolLayer.self) {
                $0.minZoom = addressLabelMinZoom
                // Address tiles can contain valid townhouse numbers before link metadata
                // is available. Keep them visible in both modes without a data reload.
                $0.textOpacity = .expression(
                    VectorTileDiamondGeometryProvider.addressNumberZoomOpacityExpression
                )
            }
        }

        for layerId in [VectorTileDiamondGeometryProvider.buildingAddressNumberLayerId, VectorTileDiamondGeometryProvider.buildingAddressNumberLayerId + "-shadow"] where map.layerExists(withId: layerId) {
            try? map.updateLayer(withId: layerId, type: SymbolLayer.self) {
                $0.minZoom = addressLabelMinZoom
                $0.textOpacity = .expression(
                    VectorTileDiamondGeometryProvider.linkedAddressNumberOpacityExpression(
                        linkedExpression: VectorTileDiamondGeometryProvider.linkedBuildingNumberExpression,
                        isAddressMode: isAddressMode
                    )
                )
            }
        }

        if map.layerExists(withId: VectorTileDiamondGeometryProvider.parcelFillLayerId) {
            try? map.updateLayer(withId: VectorTileDiamondGeometryProvider.parcelFillLayerId, type: FillLayer.self) {
                $0.minZoom = parcelMinZoom
                $0.maxZoom = parcelMaxZoom
                $0.fillOpacity = isAddressMode
                    ? .expression(Self.addressModeParcelFillOpacityExpression)
                    : .expression(Self.diamondParcelOverviewFillOpacityExpression)
            }
        }

        if map.layerExists(withId: VectorTileDiamondGeometryProvider.parcelLineLayerId) {
            try? map.updateLayer(withId: VectorTileDiamondGeometryProvider.parcelLineLayerId, type: LineLayer.self) {
                $0.minZoom = parcelMinZoom
                $0.maxZoom = parcelMaxZoom
                $0.lineOpacity = isAddressMode
                    ? .expression(Self.addressModeParcelLineOpacityExpression)
                    : .expression(Self.diamondParcelLineOpacityExpression)
                $0.lineWidth = .expression(
                    isAddressMode
                        ? Self.addressModeParcelLineWidthExpression
                        : Self.parcelOverviewLineWidthExpression
                )
            }
        }
    }
    
    /// Extract centroid [lon, lat] from Polygon or MultiPolygon geometry coordinates (handles NSArray/NSNumber from JSONSerialization).
    private static func centroidFromGeometryCoordinates(_ coordsAny: Any?, geomType: String) -> [Double]? {
        guard let coordsAny = coordsAny else { return nil }
        let ring: [[Double]]?
        if geomType == "Polygon" {
            ring = firstRingFromPolygonCoords(coordsAny)
        } else if geomType == "MultiPolygon" {
            ring = firstRingFromMultiPolygonCoords(coordsAny)
        } else {
            return nil
        }
        guard let firstRing = ring, !firstRing.isEmpty else { return nil }
        var sumLon = 0.0, sumLat = 0.0
        for pt in firstRing {
            if pt.count >= 2 {
                sumLon += pt[0]
                sumLat += pt[1]
            }
        }
        let n = Double(firstRing.count)
        return [sumLon / n, sumLat / n]
    }
    
    private static func firstRingFromPolygonCoords(_ any: Any) -> [[Double]]? {
        guard let arr = any as? [Any], let first = arr.first else { return nil }
        return arrayOfDoublePairs(from: first)
    }
    
    private static func firstRingFromMultiPolygonCoords(_ any: Any) -> [[Double]]? {
        guard let polys = any as? [Any], let firstPoly = polys.first else { return nil }
        return firstRingFromPolygonCoords(firstPoly)
    }
    
    private static func arrayOfDoublePairs(from any: Any) -> [[Double]]? {
        guard let arr = any as? [Any] else { return nil }
        var out: [[Double]] = []
        for item in arr {
            if let pair = doublePair(from: item) { out.append(pair) }
        }
        return out.isEmpty ? nil : out
    }
    
    private static func doublePair(from any: Any) -> [Double]? {
        guard let arr = any as? [Any], arr.count >= 2 else { return nil }
        let a = numberToDouble(arr[0])
        let b = numberToDouble(arr[1])
        guard let x = a, let y = b else { return nil }
        return [x, y]
    }
    
    private static func numberToDouble(_ any: Any) -> Double? {
        if let d = any as? Double { return d }
        if let n = any as? NSNumber { return n.doubleValue }
        if let i = any as? Int { return Double(i) }
        return nil
    }
    
    /// Extract [lon, lat] from Point geometry coordinates (handles NSArray/NSNumber from JSONSerialization).
    private static func pointCoordinatesFromAny(_ any: Any) -> [Double]? {
        guard let arr = any as? [Any], arr.count >= 2,
              let lon = numberToDouble(arr[0]), let lat = numberToDouble(arr[1]) else { return nil }
        return [lon, lat]
    }
    
    /// Build a Point FeatureCollection from building polygon centroids (fallback when campaign has no address points).
    /// Circle extrusions can then be drawn at each building center.
    private static func pointFeatureCollectionFromBuildingCentroids(_ buildingGeoJSONData: Data) throws -> Data {
        guard let json = try JSONSerialization.jsonObject(with: buildingGeoJSONData) as? [String: Any],
              let features = json["features"] as? [[String: Any]] else {
            return try stableJSONData(withJSONObject: ["type": "FeatureCollection", "features": [] as [[String: Any]]])
        }
        var pointFeatures: [[String: Any]] = []
        for feature in features {
            guard let geom = feature["geometry"] as? [String: Any],
                  let geomType = geom["type"] as? String else { continue }
            guard let coords = centroidFromGeometryCoordinates(geom["coordinates"], geomType: geomType),
                  coords[0].isFinite, coords[1].isFinite, abs(coords[1]) < 89 else { continue }
            var props = (feature["properties"] as? [String: Any]) ?? [:]
            // Prefer address_id so setFeatureState(addressId) matches; fall back to building_id/gers_id/id.
            var idStr: String?
            if let s = props["address_id"] as? String, !s.isEmpty { idStr = s }
            if idStr == nil, let s = props["building_id"] as? String, !s.isEmpty { idStr = s }
            if idStr == nil, let s = props["gers_id"] as? String, !s.isEmpty { idStr = s }
            if idStr == nil, let s = props["id"] as? String, !s.isEmpty { idStr = s }
            if idStr == nil, let s = feature["id"] as? String, !s.isEmpty { idStr = s }
            if idStr == nil, let idInt = feature["id"] as? Int { idStr = String(idInt) }
            if idStr == nil, let idNum = feature["id"] as? NSNumber { idStr = idNum.stringValue }
            if let id = idStr { props["id"] = id.contains("-") ? id.lowercased() : id }
            var pointFeature: [String: Any] = [
                "type": "Feature",
                "geometry": ["type": "Point", "coordinates": coords],
                "properties": props
            ]
            if let id = idStr { pointFeature["id"] = id }
            pointFeatures.append(pointFeature)
        }
        let collection: [String: Any] = ["type": "FeatureCollection", "features": pointFeatures]
        return try stableJSONData(withJSONObject: collection)
    }

    private static func pointFeatureCollectionData(
        coordinate: CLLocationCoordinate2D,
        id: String,
        properties: [String: Any]
    ) throws -> Data {
        let feature: [String: Any] = [
            "type": "Feature",
            "id": id,
            "geometry": [
                "type": "Point",
                "coordinates": [coordinate.longitude, coordinate.latitude]
            ],
            "properties": properties
        ]
        return try JSONSerialization.data(
            withJSONObject: [
                "type": "FeatureCollection",
                "features": [feature]
            ]
        )
    }

    private static func smartAddressLabelPointCollection(
        addresses: [AddressFeature],
        buildings: [BuildingFeature],
        orderedAddressIdsByBuilding: [String: [UUID]]
    ) throws -> Data {
        let buildingContexts = labelBuildingContexts(
            buildings: buildings,
            addresses: addresses,
            orderedAddressIdsByBuilding: orderedAddressIdsByBuilding,
            includeAddressFeatureLinks: false
        )

        var buildingByIdentifier: [String: LabelBuildingContext] = [:]
        var buildingByAddressId: [UUID: LabelBuildingContext] = [:]
        for context in buildingContexts {
            for identifier in context.identifiers {
                buildingByIdentifier[identifier] = context
            }
            for addressId in context.orderedAddressIds {
                buildingByAddressId[addressId] = context
            }
        }

        let addressPointFeatures = smartAddressPointFeatures(
            addresses: addresses,
            buildingContexts: buildingContexts,
            buildingByIdentifier: buildingByIdentifier,
            buildingByAddressId: buildingByAddressId,
            requireHouseNumberLabel: true,
            requireCurrentBuildingLink: true,
            // Canonical address points commonly describe a road/driveway entrance. Once the
            // backend has linked an address to a footprint, render the label on that footprint
            // so a valid parcel link cannot leave the visible marker bunched in the road.
            keepSingleAddressCoordinate: false
        )

        let existingAddressFeatureIds = Set(addressPointFeatures.compactMap { feature -> String? in
            guard let id = feature["id"] as? String else { return nil }
            return id.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        })
        let existingBuildingIdentifiers = Set(addressPointFeatures.flatMap { feature -> [String] in
            guard let properties = feature["properties"] as? [String: Any] else { return [] }
            if let identifiers = properties["linked_building_identifiers"] as? [String] {
                return identifiers.map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
                    .filter { !$0.isEmpty }
            }
            return [
                properties["building_gers_id"],
                properties["public_building_id"],
                properties["canonical_building_id"]
            ]
            .compactMap { $0 as? String }
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
            .filter { !$0.isEmpty }
        })
        let buildingFallbackFeatures = buildingAddressLabelPointFeatures(
            buildings: buildings,
            buildingByIdentifier: buildingByIdentifier,
            existingFeatureIds: existingAddressFeatureIds,
            existingBuildingIdentifiers: existingBuildingIdentifiers
        )

        return try stableJSONData(withJSONObject: [
            "type": "FeatureCollection",
            "features": addressPointFeatures + buildingFallbackFeatures
        ])
    }

    static func buildAddressNumberLabelPointGeoJSON(
        addresses: [AddressFeature],
        buildings: [BuildingFeature],
        orderedAddressIdsByBuilding: [String: [UUID]]
    ) throws -> Data {
        try smartAddressLabelPointCollection(
            addresses: addresses,
            buildings: buildings,
            orderedAddressIdsByBuilding: orderedAddressIdsByBuilding
        )
    }

    /// Keep explicitly linked roofs and every roof that could overlap a marker.
    /// This preserves manual pin roof clearance without constructing label
    /// contexts for every building in a large tiled campaign.
    static func buildingsRelevantToAddressMarkers(
        addresses: [AddressFeature], buildings: [BuildingFeature], orderedAddressIdsByBuilding: [String: [UUID]]
    ) -> [BuildingFeature] {
        let addressIDs = Set(addresses.compactMap { UUID(uuidString: $0.properties.id ?? $0.id ?? "") })
        var identifiers = Set(addresses.flatMap { [$0.properties.buildingGersId, $0.properties.linkedBuildingId, $0.properties.gersId] }
            .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }.filter { !$0.isEmpty })
        for (key, ids) in orderedAddressIdsByBuilding where ids.contains(where: { addressIDs.contains($0) }) {
            identifiers.insert(key.trimmingCharacters(in: .whitespacesAndNewlines).lowercased())
        }
        let points = addresses.compactMap { CampaignTargetResolver.coordinate(for: $0.geometry) }
        let capRadius = 2.0
        return buildings.filter { building in
            let aliases = normalizedBuildingIdentifiers(for: building)
            if aliases.contains(where: { identifiers.contains($0) }) ||
                building.properties.addressUUIDs.contains(where: { addressIDs.contains($0) }) ||
                building.properties.addressId.flatMap(UUID.init(uuidString:)).map({ addressIDs.contains($0) }) == true { return true }
            let polygons = building.geometry.asMultiPolygon ?? building.geometry.asPolygon.map { [$0] } ?? []
            var minX = Double.infinity, maxX = -Double.infinity
            var minY = Double.infinity, maxY = -Double.infinity
            for polygon in polygons {
                for vertex in polygon.first ?? [] where vertex.count >= 2 {
                    minX = min(minX, vertex[0]); maxX = max(maxX, vertex[0])
                    minY = min(minY, vertex[1]); maxY = max(maxY, vertex[1])
                }
            }
            guard minX.isFinite, minY.isFinite else { return true }
            return points.contains { point in
                let latitudeMargin = capRadius / 111_320.0
                let longitudeMargin = latitudeMargin / max(0.01, abs(cos(point.latitude * .pi / 180)))
                return point.latitude >= minY - latitudeMargin && point.latitude <= maxY + latitudeMargin &&
                    point.longitude >= minX - longitudeMargin && point.longitude <= maxX + longitudeMargin
            }
        }
    }

    static func smartAddressMarkerPointCollection(
        addresses: [AddressFeature],
        buildings: [BuildingFeature],
        orderedAddressIdsByBuilding: [String: [UUID]]
    ) throws -> Data {
        let buildingContexts = labelBuildingContexts(
            buildings: buildings,
            addresses: addresses,
            orderedAddressIdsByBuilding: orderedAddressIdsByBuilding
        )

        var buildingByIdentifier: [String: LabelBuildingContext] = [:]
        var buildingByAddressId: [UUID: LabelBuildingContext] = [:]
        for context in buildingContexts {
            for identifier in context.identifiers {
                buildingByIdentifier[identifier] = context
            }
            for addressId in context.orderedAddressIds {
                buildingByAddressId[addressId] = context
            }
        }

        let pointFeatures = smartAddressPointFeatures(
            addresses: addresses,
            buildingContexts: buildingContexts,
            buildingByIdentifier: buildingByIdentifier,
            buildingByAddressId: buildingByAddressId,
            requireHouseNumberLabel: false,
            requireCurrentBuildingLink: false,
            // Use the same linked-footprint placement as the number label. Keeping the raw
            // source coordinate here made the marker and its building disagree visually.
            keepSingleAddressCoordinate: false
        )

        return try stableJSONData(withJSONObject: [
            "type": "FeatureCollection",
            "features": pointFeatures
        ])
    }

    private static func smartAddressPointFeatures(
        addresses: [AddressFeature],
        buildingContexts: [LabelBuildingContext],
        buildingByIdentifier: [String: LabelBuildingContext],
        buildingByAddressId: [UUID: LabelBuildingContext],
        requireHouseNumberLabel: Bool,
        requireCurrentBuildingLink: Bool,
        keepSingleAddressCoordinate: Bool
    ) -> [[String: Any]] {
        addresses.compactMap { feature in
            let featureProperties: [String: Any] = [
                "id": feature.properties.id as Any,
                "address_id": feature.properties.id as Any,
                "house_number": feature.properties.houseNumber as Any,
                "house_number_label": feature.properties.houseNumberLabel as Any,
                "street_name": feature.properties.streetName as Any,
                "formatted": feature.properties.formatted as Any,
                "gers_id": feature.properties.gersId as Any,
                "building_gers_id": (feature.properties.buildingGersId ?? feature.properties.linkedBuildingId) as Any,
                "public_building_id": (feature.properties.buildingGersId ?? feature.properties.linkedBuildingId ?? feature.properties.gersId) as Any,
                "canonical_building_id": (feature.properties.buildingGersId ?? feature.properties.linkedBuildingId ?? feature.properties.gersId) as Any,
                "source": feature.properties.source as Any,
                "parcel_id": feature.properties.parcelId as Any,
                "campaign_parcel_id": feature.properties.campaignParcelId as Any,
                "has_building_link": feature.properties.hasBuildingLink as Any,
                "has_parcel_link": feature.properties.hasParcelLink as Any,
                "label_visibility_mode": feature.properties.labelVisibilityMode as Any,
                "label_anchor_lon": feature.properties.labelAnchorLon as Any,
                "label_anchor_lat": feature.properties.labelAnchorLat as Any,
                "label_group_key": feature.properties.labelGroupKey as Any,
                "label_group_index": feature.properties.labelGroupIndex as Any,
                "label_group_count": feature.properties.labelGroupCount as Any,
                "label_priority": feature.properties.labelPriority as Any
            ]

            guard let addressIdString = normalizedFeatureIdentifier(
                feature: ["id": feature.id as Any],
                properties: featureProperties
            ) else {
                return nil
            }

            let houseLabel = normalizedHouseNumberLabel(from: featureProperties)
            let isManualPin = isManualPinAddressFeature(feature)
            guard !requireHouseNumberLabel || !houseLabel.isEmpty else { return nil }
            guard let baseCoordinate = CampaignTargetResolver.coordinate(for: feature.geometry) else { return nil }

            let addressUUID = UUID(uuidString: addressIdString)
            let buildingIdentifiers = [
                feature.properties.buildingGersId,
                feature.properties.gersId
            ]
            .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
            let linkedBuildingByIdentifier = buildingIdentifiers.compactMap { buildingByIdentifier[$0] }.first { context in
                guard context.usesExplicitAddressIds, let addressUUID else { return true }
                return context.orderedAddressIds.contains(addressUUID)
            }
            let containingBuilding = buildingContext(containing: baseCoordinate, in: buildingContexts).flatMap { context -> LabelBuildingContext? in
                guard context.usesExplicitAddressIds else { return context }
                guard let addressUUID else { return nil }
                return context.orderedAddressIds.contains(addressUUID) ? context : nil
            }

            let explicitlyLinkedBuilding = addressUUID.flatMap { buildingByAddressId[$0] }
            // Newly saved overlay addresses can have a building ID before the
            // reverse address index is rebuilt. The identifier lookup above
            // still rejects a conflicting explicit address list.
            let linkedBuilding = requireCurrentBuildingLink
                ? explicitlyLinkedBuilding ?? linkedBuildingByIdentifier
                : explicitlyLinkedBuilding ?? linkedBuildingByIdentifier ?? containingBuilding
            let rawBackendLabelMode = feature.properties.labelVisibilityMode?
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .lowercased()
            let backendLabelMode: String? = {
                guard let rawBackendLabelMode, !rawBackendLabelMode.isEmpty else { return nil }
                switch rawBackendLabelMode {
                case "all_modes", "address_mode_only":
                    return rawBackendLabelMode
                default:
                    return requireHouseNumberLabel ? "address_mode_only" : rawBackendLabelMode
                }
            }()
            let isPlacedParcelAddress = feature.properties.hasParcelLink == true &&
                ["address", "parcel_center", "building_centroid", "building_parcel_centroid"]
                    .contains(feature.properties.pinPlacement ?? "")
            // Earlier local saves marked parcel-only homes as address-mode-only.
            // A confirmed field address owns its parcel anchor even without a roof.
            let isSavedFieldParcelAddress = isPlacedParcelAddress &&
                ["manual", "mapbox_reverse_geocode"].contains(feature.properties.source?.lowercased() ?? "") &&
                (rawBackendLabelMode == nil || rawBackendLabelMode == "address_mode_only")
            let effectiveLabelMode = (isSavedFieldParcelAddress ? "all_modes" : backendLabelMode)
                ?? (linkedBuilding != nil ? "all_modes" : (requireHouseNumberLabel ? "address_mode_only" : "hidden"))
            let backendAllowsLabel = rawBackendLabelMode != "hidden" &&
                (isManualPin || effectiveLabelMode == "all_modes" || effectiveLabelMode == "address_mode_only")
            guard !requireHouseNumberLabel || backendAllowsLabel else { return nil }
            let isVisibleStandaloneAddress = feature.properties.pinPlacement == "address" && effectiveLabelMode == "all_modes"
            guard !requireCurrentBuildingLink || linkedBuilding != nil || isManualPin || isPlacedParcelAddress || isVisibleStandaloneAddress else { return nil }

            let resolvedCoordinate: CLLocationCoordinate2D
            var labelPriority: Double
            var labelZOffset = Self.addressMarkerExtrusionHeight + Self.addressNumberRoofClearance

            let usesCanonicalPlacement = ["parcel_center", "building_centroid", "building_parcel_centroid", "address"]
                .contains(feature.properties.pinPlacement ?? "") ||
                (feature.properties.source?.lowercased() == "manual" && feature.properties.hasParcelLink == true)
            if isManualPin {
                // A dropped pin owns its anchor; its number must stay on its cap.
                resolvedCoordinate = baseCoordinate
                labelPriority = 98
            } else if usesCanonicalPlacement {
                // Server placement includes townhouse/parcel intersections. A
                // whole-building center would collapse neighboring unit pins.
                resolvedCoordinate = baseCoordinate
                labelPriority = feature.properties.labelPriority ?? 90
                if let linkedBuilding {
                    labelZOffset = linkedBuilding.height + Self.addressNumberRoofClearance
                }
            } else if let linkedBuilding {
                let totalAddresses = linkedAddressCount(for: linkedBuilding)
                let addressIndex = addressUUID.flatMap { uuid in
                    linkedBuilding.sliceIndices[uuid] ?? linkedBuilding.orderedAddressIds.firstIndex(of: uuid)
                } ?? 0
                if keepSingleAddressCoordinate {
                    resolvedCoordinate = baseCoordinate
                } else {
                    resolvedCoordinate = preferredLabelCoordinate(
                        building: linkedBuilding,
                        addressIndex: addressIndex,
                        totalAddresses: totalAddresses
                    )
                }
                labelPriority = labelPriorityValue(
                    building: linkedBuilding,
                    totalAddresses: totalAddresses,
                    addressIndex: addressIndex
                )
                if !keepSingleAddressCoordinate {
                    labelZOffset = linkedBuilding.height + Self.addressNumberRoofClearance
                }
            } else if let anchorLon = feature.properties.labelAnchorLon,
                      let anchorLat = feature.properties.labelAnchorLat,
                      anchorLon.isFinite,
                      anchorLat.isFinite {
                resolvedCoordinate = CLLocationCoordinate2D(latitude: anchorLat, longitude: anchorLon)
                labelPriority = feature.properties.labelPriority ?? 90
            } else {
                resolvedCoordinate = baseCoordinate
                labelPriority = feature.properties.labelPriority ?? 90
            }
            var pinBaseElevation = 0.0
            if isManualPin {
                // Roof clearance is geometric, not CRM ownership/linkage. A manually
                // dropped pin must also clear overlapping roofs with other address IDs.
                let roofHeight = buildingContexts.filter { context in
                    context.polygons.contains { ring in
                        Self.manualPinCapOverlapsRoof(coordinate: baseCoordinate, ring: ring)
                    }
                }.map { min($0.height, Self.maximumBuildingExtrusionHeight * Self.buildingExtrusionHeightScale) }.max()
                pinBaseElevation = Self.manualPinBaseElevation(roofHeight: roofHeight)
                labelPriority = max(labelPriority, 98)
                labelZOffset = pinBaseElevation + Self.manualPinRenderedHeight + 0.04
            }

            let usesBuildingPlacement = linkedBuilding != nil && !keepSingleAddressCoordinate && !isManualPin
            var labelProperties: [String: Any] = [
                "id": addressIdString,
                "address_id": addressIdString,
                "label_priority": labelPriority,
                "label_z_offset": labelZOffset,
                "geometry_source": usesBuildingPlacement ? "building" : (effectiveLabelMode == "address_mode_only" ? "parcel" : "address_point"),
                "has_building_geometry": linkedBuilding != nil,
                "label_visibility_mode": effectiveLabelMode,
                "has_building_link": linkedBuilding != nil,
                "has_parcel_link": feature.properties.hasParcelLink ?? false
            ]
            if isManualPin {
                labelProperties["manual_pin_translation"] = [0.0, 0.0, pinBaseElevation]
            }
            if let linkedBuilding {
                labelProperties["linked_building_identifiers"] = linkedBuilding.identifiers
                if labelProperties["building_gers_id"] == nil,
                   let buildingIdentifier = linkedBuilding.identifiers.first {
                    labelProperties["building_gers_id"] = buildingIdentifier
                }
                if let publicBuildingIdentifier = linkedBuilding.identifiers.first {
                    labelProperties["public_building_id"] = publicBuildingIdentifier
                    labelProperties["canonical_building_id"] = publicBuildingIdentifier
                }
            }
            if !houseLabel.isEmpty { labelProperties["house_number_label"] = houseLabel }
            if let formatted = feature.properties.formatted { labelProperties["formatted"] = formatted }
            if let houseNumber = feature.properties.houseNumber { labelProperties["house_number"] = houseNumber }
            if let streetName = feature.properties.streetName { labelProperties["street_name"] = streetName }
            if let postalCode = feature.properties.postalCode { labelProperties["postal_code"] = postalCode }
            if let locality = feature.properties.locality { labelProperties["locality"] = locality }
            if let gersId = feature.properties.gersId { labelProperties["gers_id"] = gersId }
            if let buildingGersId = feature.properties.buildingGersId ?? feature.properties.linkedBuildingId { labelProperties["building_gers_id"] = buildingGersId }
            if let parcelId = feature.properties.parcelId { labelProperties["parcel_id"] = parcelId }
            if let campaignParcelId = feature.properties.campaignParcelId { labelProperties["campaign_parcel_id"] = campaignParcelId }
            if let labelGroupKey = feature.properties.labelGroupKey { labelProperties["label_group_key"] = labelGroupKey }
            if let labelGroupIndex = feature.properties.labelGroupIndex { labelProperties["label_group_index"] = labelGroupIndex }
            if let labelGroupCount = feature.properties.labelGroupCount { labelProperties["label_group_count"] = labelGroupCount }
            if let source = feature.properties.source { labelProperties["source"] = source }
            if let featureType = feature.properties.featureType {
                labelProperties["feature_type"] = featureType
            } else if isManualPinAddressFeature(feature) {
                labelProperties["feature_type"] = "manual_pin"
            }

            return [
                "type": "Feature",
                "id": addressIdString,
                "geometry": [
                    "type": "Point",
                    "coordinates": [resolvedCoordinate.longitude, resolvedCoordinate.latitude]
                ],
                "properties": labelProperties
            ]
        }
    }

    private static func buildingAddressLabelPointFeatures(
        buildings: [BuildingFeature],
        buildingByIdentifier: [String: LabelBuildingContext],
        existingFeatureIds: Set<String>,
        existingBuildingIdentifiers: Set<String>
    ) -> [[String: Any]] {
        buildings.compactMap { building -> [String: Any]? in
            let properties = building.properties
            guard properties.effectiveIsLinked else { return nil }
            let houseLabel = normalizedHouseNumberLabel(from: [
                "house_number": properties.houseNumber as Any,
                "formatted": properties.addressText as Any
            ])
            guard !houseLabel.isEmpty else { return nil }

            let identifiers = properties.buildingIdentifierCandidates
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
                .filter { !$0.isEmpty }
            guard !identifiers.contains(where: existingBuildingIdentifiers.contains) else { return nil }
            let linkedBuilding = identifiers.compactMap { buildingByIdentifier[$0] }.first
            let directAddressId = properties.addressId?.trimmingCharacters(in: .whitespacesAndNewlines)
            let rawFeatureId = directAddressId.flatMap { $0.isEmpty ? nil : $0 }
                ?? properties.canonicalBuildingIdentifier
                ?? building.id
                ?? properties.id
            let featureId = rawFeatureId.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !featureId.isEmpty, !existingFeatureIds.contains(featureId.lowercased()) else { return nil }

            let coordinate: CLLocationCoordinate2D
            let labelPriority: Double
            let labelZOffset: Double
            if let linkedBuilding {
                let totalAddresses = linkedAddressCount(for: linkedBuilding)
                let addressIndex = directAddressId
                    .flatMap(UUID.init(uuidString:))
                    .flatMap { linkedBuilding.sliceIndices[$0] ?? linkedBuilding.orderedAddressIds.firstIndex(of: $0) }
                    ?? 0
                coordinate = preferredLabelCoordinate(
                    building: linkedBuilding,
                    addressIndex: addressIndex,
                    totalAddresses: totalAddresses
                )
                labelPriority = labelPriorityValue(
                    building: linkedBuilding,
                    totalAddresses: totalAddresses,
                    addressIndex: addressIndex
                )
                labelZOffset = linkedBuilding.height + Self.addressNumberRoofClearance
            } else if let centroid = CampaignTargetResolver.coordinate(for: building.geometry) {
                coordinate = centroid
                labelPriority = 80
                labelZOffset = max(
                    properties.heightM ?? properties.height,
                    Self.defaultBuildingExtrusionHeight
                ) * Self.buildingExtrusionHeightScale + Self.addressNumberRoofClearance
            } else {
                return nil
            }

            let displayAddress = CampaignTargetResolver.displayAddressText(
                formatted: properties.addressText,
                houseNumber: properties.houseNumber,
                streetName: properties.streetName
            )
            var labelProperties: [String: Any] = [
                "id": featureId,
                "house_number_label": houseLabel,
                "label_priority": labelPriority,
                "label_z_offset": labelZOffset,
                "geometry_source": properties.source?.lowercased() == "manual_fallback" ? "manual_fallback" : "building",
                "has_building_geometry": true
            ]
            if let directAddressId, !directAddressId.isEmpty { labelProperties["address_id"] = directAddressId }
            if let displayAddress { labelProperties["formatted"] = displayAddress }
            if let houseNumber = properties.houseNumber { labelProperties["house_number"] = houseNumber }
            if let streetName = properties.streetName { labelProperties["street_name"] = streetName }
            if let gersId = properties.gersId { labelProperties["gers_id"] = gersId }
            if let buildingId = properties.buildingId ?? properties.gersId ?? properties.canonicalBuildingIdentifier {
                labelProperties["building_gers_id"] = buildingId
            }
            if let publicBuildingId = properties.canonicalBuildingIdentifier {
                labelProperties["public_building_id"] = publicBuildingId
                labelProperties["canonical_building_id"] = publicBuildingId
            }
            if let source = properties.source { labelProperties["source"] = source }

            return [
                "type": "Feature",
                "id": featureId,
                "geometry": [
                    "type": "Point",
                    "coordinates": [coordinate.longitude, coordinate.latitude]
                ],
                "properties": labelProperties
            ]
        }
    }

    private static func normalizedFeatureIdentifier(feature: [String: Any], properties: [String: Any]) -> String? {
        let candidates: [Any?] = [
            properties["id"],
            properties["address_id"],
            feature["id"]
        ]

        for candidate in candidates {
            if let string = candidate as? String, !string.isEmpty {
                return string.contains("-") ? string.lowercased() : string
            }
            if let int = candidate as? Int {
                return String(int)
            }
            if let number = candidate as? NSNumber {
                return number.stringValue
            }
        }
        return nil
    }

    private static func normalizedHouseNumberLabel(from properties: [String: Any]) -> String {
        func clean(_ value: Any?) -> String {
            if let string = value as? String {
                return string.trimmingCharacters(in: .whitespacesAndNewlines)
            }
            if let number = value as? NSNumber {
                return number.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
            }
            if let int = value as? Int {
                return String(int)
            }
            if let double = value as? Double, double.isFinite {
                return double.rounded() == double ? String(Int(double)) : String(double)
            }
            return ""
        }

        func isHouseNumberLabel(_ value: String) -> Bool {
            let normalized = value.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !normalized.isEmpty else { return false }
            let uppercased = normalized.uppercased()
            if uppercased == "UPRN" || uppercased.hasPrefix("UPRN ") || uppercased.hasPrefix("OS-OPEN-UPRN") {
                return false
            }
            if Self.isStreetOnlyOrdinalAddressLabel(normalized) {
                return false
            }
            return normalized.range(of: #"^\d+[A-Za-z0-9/\-]*$"#, options: .regularExpression) != nil
        }

        for key in ["house_number_label", "house_number", "street_number", "number", "address_number"] {
            let directHouseNumber = clean(properties[key])
            if isHouseNumberLabel(directHouseNumber) {
                return directHouseNumber
            }
        }

        let formatted = clean(properties["formatted"])
        let streetOnly = formatted.split(separator: ",", maxSplits: 1, omittingEmptySubsequences: true).first.map(String.init) ?? formatted
        let firstToken = streetOnly.split(separator: " ", omittingEmptySubsequences: true).first.map(String.init) ?? ""
        return isHouseNumberLabel(firstToken) ? firstToken : ""
    }

    private struct LabelBuildingContext {
        let identifiers: [String]
        let centroid: CLLocationCoordinate2D
        let polygons: [[[Double]]]
        let orderedAddressIds: [UUID]
        let sliceIndices: [UUID: Int]
        let addressCount: Int
        let height: Double
        let usesExplicitAddressIds: Bool
    }

    private nonisolated static func labelBuildingContexts(
        buildings: [BuildingFeature],
        addresses: [AddressFeature],
        orderedAddressIdsByBuilding: [String: [UUID]],
        includeAddressFeatureLinks: Bool = true
    ) -> [LabelBuildingContext] {
        let addressesByIdentifier = Dictionary(grouping: addresses) { feature in
            (feature.properties.buildingGersId ?? feature.properties.gersId ?? "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .lowercased()
        }

        let normalizedLinks = normalizedOrderedAddressIdsByBuilding(orderedAddressIdsByBuilding)
        let addressContexts = overlayAddressContextsById(addresses)
        return buildings.compactMap { building in
            guard let centroid = CampaignTargetResolver.coordinate(for: building.geometry) else { return nil }
            let polygons = polygonRings(from: building.geometry)

            let identifiers = normalizedBuildingIdentifiers(for: building)
            guard !identifiers.isEmpty else { return nil }

            let explicitAddressIds = explicitlyMappedAddressIds(
                for: identifiers,
                orderedAddressIdsByBuilding: normalizedLinks
            )

            var orderedAddressIds: [UUID]
            if let explicitAddressIds {
                orderedAddressIds = explicitAddressIds
            } else {
                orderedAddressIds = building.properties.addressUUIDs
                if includeAddressFeatureLinks {
                    for identifier in identifiers {
                        if let featureGroup = addressesByIdentifier[identifier] {
                            orderedAddressIds.append(contentsOf: featureGroup.sorted(by: compareLabelAddresses).compactMap { feature in
                                guard let id = feature.properties.id ?? feature.id else { return nil }
                                return UUID(uuidString: id)
                            })
                        }
                    }
                }

                if let directAddressId = building.properties.addressId.flatMap(UUID.init(uuidString:)) {
                    orderedAddressIds.append(directAddressId)
                }
            }

            orderedAddressIds = dedupePreservingOrder(orderedAddressIds)
            let addressCount = explicitAddressIds != nil
                ? max(orderedAddressIds.count, 1)
                : max(
                    orderedAddressIds.count,
                    building.properties.addressCount ?? 0,
                    building.properties.unitsCount,
                    1
                )

            return LabelBuildingContext(
                identifiers: identifiers,
                centroid: centroid,
                polygons: polygons,
                orderedAddressIds: orderedAddressIds,
                sliceIndices: townhomeSliceIndices(polygons: polygons,
                    addresses: orderedAddressIds.compactMap { addressContexts[$0] }),
                addressCount: addressCount,
                height: max(
                    building.properties.heightM ?? building.properties.height,
                    Self.defaultBuildingExtrusionHeight
                ) * Self.buildingExtrusionHeightScale,
                usesExplicitAddressIds: explicitAddressIds != nil
            )
        }
    }

    private static func compareLabelAddresses(_ lhs: AddressFeature, _ rhs: AddressFeature) -> Bool {
        let lhsHouse = houseNumberSortParts(
            houseNumber: lhs.properties.houseNumber,
            formatted: lhs.properties.formatted
        )
        let rhsHouse = houseNumberSortParts(
            houseNumber: rhs.properties.houseNumber,
            formatted: rhs.properties.formatted
        )

        switch (lhsHouse.number, rhsHouse.number) {
        case let (left?, right?) where left != right:
            return left < right
        case (.some, nil):
            return true
        case (nil, .some):
            return false
        default:
            break
        }

        if lhsHouse.suffix != rhsHouse.suffix {
            return lhsHouse.suffix.localizedStandardCompare(rhsHouse.suffix) == .orderedAscending
        }

        let lhsFormatted = (lhs.properties.formatted ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let rhsFormatted = (rhs.properties.formatted ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return lhsFormatted.localizedStandardCompare(rhsFormatted) == .orderedAscending
    }

    private static func preferredLabelCoordinate(
        building: LabelBuildingContext,
        addressIndex: Int,
        totalAddresses: Int
    ) -> CLLocationCoordinate2D {
        guard totalAddresses > 1,
              let coordinate = roofDistributedLabelCoordinate(
                building: building,
                addressIndex: addressIndex,
                totalAddresses: totalAddresses
              ) else {
            return building.centroid
        }
        return coordinate
    }

    /// Include roof edges under the wider cap, not just the pin's centre point.
    private static func manualPinCapOverlapsRoof(coordinate: CLLocationCoordinate2D, ring: [[Double]]) -> Bool {
        if pointInPolygon(longitude: coordinate.longitude, latitude: coordinate.latitude, ring: ring) { return true }
        guard ring.count >= 3 else { return false }
        let capRadius = 2.0
        let metersPerLatitudeDegree = 111_320.0
        let metersPerLongitudeDegree = metersPerLatitudeDegree * cos(coordinate.latitude * .pi / 180)
        for index in ring.indices {
            let a = ring[index], b = ring[(index + 1) % ring.count]
            guard a.count >= 2, b.count >= 2 else { continue }
            let ax = (a[0] - coordinate.longitude) * metersPerLongitudeDegree
            let ay = (a[1] - coordinate.latitude) * metersPerLatitudeDegree
            let bx = (b[0] - coordinate.longitude) * metersPerLongitudeDegree
            let by = (b[1] - coordinate.latitude) * metersPerLatitudeDegree
            let dx = bx - ax, dy = by - ay
            let lengthSquared = dx * dx + dy * dy
            let t = lengthSquared > 0 ? min(1, max(0, -(ax * dx + ay * dy) / lengthSquared)) : 0
            if hypot(ax + t * dx, ay + t * dy) <= capRadius { return true }
        }
        return false
    }

    private static func buildingContext(
        containing coordinate: CLLocationCoordinate2D,
        in contexts: [LabelBuildingContext]
    ) -> LabelBuildingContext? {
        contexts.first { context in
            context.polygons.contains { ring in
                pointInPolygon(
                    longitude: coordinate.longitude,
                    latitude: coordinate.latitude,
                    ring: ring
                )
            }
        }
    }

    private static func roofDistributedLabelCoordinate(
        building: LabelBuildingContext,
        addressIndex: Int,
        totalAddresses: Int
    ) -> CLLocationCoordinate2D? {
        let clampedIndex = min(max(addressIndex, 0), max(totalAddresses - 1, 0))
        let clampedTotal = max(totalAddresses, 1)
        let startFraction = Double(clampedIndex) / Double(clampedTotal)
        let endFraction = Double(clampedIndex + 1) / Double(clampedTotal)

        guard let addressSlice = slicedPolygons(
            polygons: building.polygons,
            startFraction: startFraction,
            endFraction: endFraction
        ) else {
            return nil
        }

        return centroidCoordinate(for: addressSlice)
    }

    private static func largestPolygonRing(in polygons: [[[Double]]]) -> [[Double]]? {
        polygons
            .filter { $0.count >= 3 }
            .max { abs(polygonSignedArea($0)) < abs(polygonSignedArea($1)) }
    }

    private static func polygonSignedArea(_ ring: [[Double]]) -> Double {
        guard ring.count >= 3 else { return 0 }
        var area = 0.0
        for index in ring.indices {
            let nextIndex = ring.index(after: index) == ring.endIndex ? ring.startIndex : ring.index(after: index)
            area += (ring[index][0] * ring[nextIndex][1]) - (ring[nextIndex][0] * ring[index][1])
        }
        return area / 2.0
    }

    private nonisolated static func pointInPolygon(longitude: Double, latitude: Double, ring: [[Double]]) -> Bool {
        guard ring.count >= 3 else { return false }

        var isInside = false
        var previousIndex = ring.count - 1
        for currentIndex in 0..<ring.count {
            let current = ring[currentIndex]
            let previous = ring[previousIndex]
            guard current.count >= 2, previous.count >= 2 else {
                previousIndex = currentIndex
                continue
            }

            let currentLat = current[1]
            let previousLat = previous[1]
            let currentLon = current[0]
            let previousLon = previous[0]
            let crossesLatitude = (currentLat > latitude) != (previousLat > latitude)

            if crossesLatitude {
                let intersectionLon = (previousLon - currentLon) * (latitude - currentLat) / (previousLat - currentLat) + currentLon
                if longitude < intersectionLon {
                    isInside.toggle()
                }
            }
            previousIndex = currentIndex
        }
        return isInside
    }

    private static func linkedAddressCount(for building: LabelBuildingContext) -> Int {
        if !building.orderedAddressIds.isEmpty {
            return max(building.orderedAddressIds.count, 1)
        }
        return max(building.addressCount, 1)
    }

    private static func labelPriorityValue(
        building: LabelBuildingContext,
        totalAddresses: Int,
        addressIndex: Int
    ) -> Double {
        let linkedPriority = totalAddresses <= 1 ? 0.0 : 8.0
        let densityPenalty = Double(max(totalAddresses - 1, 0)) * 1.7
        let heightBonus = min(building.height / 24.0, 2.5)
        return linkedPriority + densityPenalty + Double(addressIndex) - heightBonus
    }

    
    /// When campaign has buildings but no address points (e.g. snapshot-only), show circle extrusions at building centroids.
    func updateAddressesFromBuildingCentroids(buildingGeoJSONData: Data?) {
        guard let data = buildingGeoJSONData else {
            print("🔍 [MapLayer] updateAddressesFromBuildingCentroids: no building data")
            return
        }
        guard mapView != nil else { return }
        do {
            let pointData = try Self.pointFeatureCollectionFromBuildingCentroids(data)
            guard let parsed = try? JSONSerialization.jsonObject(with: pointData) as? [String: Any],
                  let feats = parsed["features"] as? [[String: Any]] else {
                print("🔍 [MapLayer] updateAddressesFromBuildingCentroids: centroid extraction produced no features")
                return
            }
            if feats.isEmpty {
                print("🔍 [MapLayer] updateAddressesFromBuildingCentroids: 0 centroids (building geometry may not be Polygon/MultiPolygon)")
                return
            }
            updateAddresses(pointData)
            print("✅ [MapLayer] Updated addresses from \(feats.count) building centroids (circle extrusions fallback)")
        } catch {
            print("❌ [MapLayer] Error building centroid points: \(error)")
        }
    }
    
    /// Convert GeoJSON FeatureCollection of Point features to Polygon features (circle rings) for fill extrusion
    static func convertAddressPointsToCirclePolygons(_ pointGeoJSONData: Data, radiusMeters: Double = 2.0, height: Double = 5.5, segments: Int = 12) throws -> Data {
        guard let json = try JSONSerialization.jsonObject(with: pointGeoJSONData) as? [String: Any],
              let features = json["features"] as? [[String: Any]] else {
            print("🔍 [MapLayer] convertAddressPointsToCirclePolygons: no features array in GeoJSON")
            return pointGeoJSONData
        }
        if features.isEmpty {
            print("🔍 [MapLayer] convertAddressPointsToCirclePolygons: input has 0 features")
        }
        let earth = 6_378_137.0
        var polygonFeatures: [[String: Any]] = []
        var skipped = 0
        
        for feature in features {
            guard let geom = feature["geometry"] as? [String: Any] else { skipped += 1; continue }
            guard geom["type"] as? String == "Point" else { skipped += 1; continue }
            let originalProps = (feature["properties"] as? [String: Any]) ?? [:]
            guard let coordsAny = geom["coordinates"],
                  let coords = pointCoordinatesFromAny(coordsAny), coords.count >= 2 else {
                skipped += 1
                continue
            }
            let lon = coords[0]
            let lat = coords[1]
            guard lon.isFinite, lat.isFinite, abs(lat) < 89 else { continue }
            let latRad = lat * .pi / 180
            let cosLat = max(cos(latRad), 1e-10)
            var ring: [[Double]] = []
            for i in 0...segments {
                let theta = 2 * .pi * Double(i) / Double(segments)
                let dx = radiusMeters * cos(theta)
                let dy = radiusMeters * sin(theta)
                let dLat = (dy / earth) * 180 / .pi
                let dLon = (dx / (earth * cosLat)) * 180 / .pi
                let x = lon + dLon
                let y = lat + dLat
                guard x.isFinite, y.isFinite else { continue }
                ring.append([x, y])
            }
            guard ring.count == segments + 1 else { continue }
            var props = originalProps
            props["height"] = height.isFinite ? height : addressMarkerExtrusionHeight
            if isManualPinMarkerProperties(originalProps) {
                // Normalize only the render copy; preserve saved provenance and
                // identity for address editing, undo, and parcel matching.
                props["feature_type"] = "manual_pin"
                let elevation = (originalProps["manual_pin_translation"] as? [Double])?.last ?? 0
                let base = elevation.isFinite ? max(0, elevation) : 0
                props["min_height"] = base
                props["height"] = base + manualPinRenderedHeight
            }
            // promoteId is "id" – ensure id is in properties and at root so setFeatureState can match (prefer address_id when present)
            var featureId: String?
            if let existing = props["id"] as? String, !existing.isEmpty {
                featureId = existing
            } else if let addressId = props["address_id"] as? String, !addressId.isEmpty {
                featureId = addressId
                props["id"] = addressId
            } else if let rootId = feature["id"] as? String, !rootId.isEmpty {
                featureId = rootId
                props["id"] = rootId
            } else if let rootId = feature["id"] as? Int {
                featureId = String(rootId)
                props["id"] = featureId
            }
            // Normalize UUID strings to lowercase so they match Postgres JSON and setFeatureState lookup
            if let idStr = featureId {
                let normalizedId = idStr.contains("-") ? idStr.lowercased() : idStr
                props["id"] = normalizedId
                featureId = normalizedId
            }
            var polygonFeature: [String: Any] = [
                "type": "Feature",
                "geometry": ["type": "Polygon", "coordinates": [ring]],
                "properties": props
            ]
            if let idStr = featureId {
                polygonFeature["id"] = idStr
            }
            polygonFeatures.append(polygonFeature)
        }
        if skipped > 0 {
            print("🔍 [MapLayer] convertAddressPointsToCirclePolygons: skipped \(skipped) features (not Point or bad coords)")
        }
        let collection: [String: Any] = [
            "type": "FeatureCollection",
            "features": polygonFeatures
        ]
        return try stableJSONData(withJSONObject: collection)
    }
    
    /// Update roads source with new GeoJSON data
    func updateRoads(_ data: Data) {
        guard let mapView = mapView else { return }
        let signature = Self.sourceSignature(for: data)
        guard lastRoadsSourceSignature != signature else { return }
        
        do {
            let geoJSON = try JSONDecoder().decode(GeoJSONObject.self, from: data)
            mapView.mapboxMap.updateGeoJSONSource(withId: Self.roadsSourceId, geoJSON: geoJSON)
            lastRoadsSourceSignature = signature
            print("✅ [MapLayer] Updated roads source")
        } catch {
            print("❌ [MapLayer] Error updating roads: \(error)")
        }
    }

    /// Update campaign parcel polygons with campaign-scoped GeoJSON.
    func updateParcels(_ data: Data) {
        guard let mapView = mapView else { return }
        let inputSignature = Self.sourceSignature(for: data)
        guard lastParcelsSourceSignature == nil || lastParcelsInputSignature != inputSignature else { return }

        do {
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            let collection = try decoder.decode(ParcelFeatureCollection.self, from: data)
            let polygonOnly = collection.features.filter { feature in
                let geometryType = feature.geometry.type.lowercased()
                return geometryType == "polygon" || geometryType == "multipolygon"
            }.map(normalizedParcelSelectionIdentity)
            let filtered = ParcelFeatureCollection(type: "FeatureCollection", features: polygonOnly)
            let filteredData = try JSONEncoder().encode(filtered)
            let signature = Self.sourceSignature(for: filteredData)
            guard lastParcelsSourceSignature != signature else {
                lastParcelsInputSignature = inputSignature
                return
            }
            let geoJSON = try JSONDecoder().decode(GeoJSONObject.self, from: filteredData)
            mapView.mapboxMap.updateGeoJSONSource(withId: Self.parcelsSourceId, geoJSON: geoJSON)
            lastParcelsSourceSignature = signature
            lastParcelsInputSignature = inputSignature

            if polygonOnly.count < collection.features.count {
                print("✅ [MapLayer] Updated parcels source features=\(polygonOnly.count) filtered=\(collection.features.count - polygonOnly.count)")
            } else {
                print("✅ [MapLayer] Updated parcels source features=\(polygonOnly.count)")
            }
            replayCachedAddressFeatureStates(reason: "parcels_source_update")
            replayParcelSelections()
        } catch {
            print("❌ [MapLayer] Error updating parcels: \(error)")
        }
    }

    private func normalizedParcelSelectionIdentity(_ feature: ParcelFeature) -> ParcelFeature {
        // Parcels retain their own identity even when they have no address.
        // Address-to-parcel state is propagated through parcelIdsByAddressId.
        let stableID = CampaignMapEdits.parcelItem(feature).featureID
        let primary = feature.properties.addressId ?? feature.properties.addressIds?.first
        let properties = ParcelProperties(id: feature.properties.id,
            parcelId: stableID.isEmpty ? feature.properties.parcelId : stableID,
            externalId: feature.properties.externalId, source: feature.properties.source,
            areaSqm: feature.properties.areaSqm, addressId: primary, addressIds: feature.properties.addressIds)
        return ParcelFeature(type: feature.type, id: feature.id, geometry: feature.geometry, properties: properties)
    }

    // MARK: - Real-time Feature State Updates
    
    /// Update a building's feature state for instant color change (no re-render).
    /// Uses lowercase featureId so it matches promoteId values in the source (buildings use lowercase gers_id).
    nonisolated static func cardEngagementBuildingLinks(
        buildings: [BuildingFeature], addresses: [AddressFeature],
        orderedAddressIdsByBuilding: [String: [UUID]]
    ) -> [UUID: Set<String>] {
        // Engagement needs identity only. Label preparation also computes
        // centroids and slice geometry for every roof in the territory.
        var addressesByBuilding: [String: Set<UUID>] = [:]
        for address in addresses {
            guard let rawId = address.properties.id ?? address.id, let id = UUID(uuidString: rawId) else { continue }
            let key = (address.properties.buildingGersId ?? address.properties.gersId ?? "")
                .trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            addressesByBuilding[key, default: []].insert(id)
        }
        let normalizedLinks = normalizedOrderedAddressIdsByBuilding(orderedAddressIdsByBuilding)
        var links: [UUID: Set<String>] = [:]
        // Tile geometry can render before the matching local footprint is loaded.
        for (identifier, ids) in normalizedLinks {
            for address in ids {
                links[address, default: []].insert(identifier)
            }
        }
        let explicitlyLinkedAddresses = Set(links.keys)
        for building in buildings {
            let identifiers = normalizedBuildingIdentifiers(for: building)
            let ids: Set<UUID>
            if let explicit = explicitlyMappedAddressIds(for: identifiers, orderedAddressIdsByBuilding: normalizedLinks) {
                ids = Set(explicit)
            } else {
                ids = Set(building.properties.addressUUIDs)
                    .union(identifiers.flatMap { addressesByBuilding[$0] ?? [] })
                    .union([building.properties.addressId].compactMap { $0 }.compactMap(UUID.init(uuidString:)))
                    .subtracting(explicitlyLinkedAddresses)
            }
            for address in ids {
                links[address, default: []].formUnion(identifiers)
            }
        }
        return links
    }

    func updateCardEngagement(_ rows: [BusinessCardEngagement]) {
        cardEngagementRows = rows
        var buildings = Set<String>()
        for row in rows {
            if let current = cardBuildingIdentifiersByAddress[row.address_id] {
                buildings.formUnion(current)
            } else if let recorded = row.building_id?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(), !recorded.isEmpty {
                buildings.insert(recorded)
            }
        }
        let addresses = Set(rows.map { $0.address_id.uuidString.lowercased() })
        for id in Set(buildingFeatureStateCache.keys).union(buildings) {
            var state = buildingFeatureStateCache[id] ?? [:]
            state["card_engaged"] = buildings.contains(id)
            buildingFeatureStateCache[id] = state
            if let mapView { applyBuildingFeatureState(featureId: id, state: state, mapView: mapView, logSuccess: false) }
        }
        for id in Set(addressFeatureStateCache.keys).union(addresses) {
            var state = addressFeatureStateCache[id] ?? [:]
            state["card_engaged"] = addresses.contains(id)
            addressFeatureStateCache[id] = state
            if let mapView { applyAddressFeatureState(featureId: id, state: state, mapView: mapView, logSuccess: false) }
        }
    }

    func updateBuildingState(gersId: String, status: String, scansTotal: Int, visitOwner: String? = nil, isLinked: Bool? = nil) {
        let featureId = gersId.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !featureId.isEmpty else { return }

        var state = buildingFeatureStateCache[featureId] ?? [:]
        state["status"] = status
        state["scans_total"] = scansTotal
        state["qr_scanned"] = scansTotal > 0
        state["visit_owner"] = visitOwner ?? ""
        state["suppress_selected_highlight"] = Self.shouldSuppressSelectedHighlight(status: status, scansTotal: scansTotal)
        if let isLinked {
            state["is_linked"] = isLinked
        }

        if let scope = farmCycleStyleScope { state = scope.stamp(state) }
        if let existing = buildingFeatureStateCache[featureId],
           existing["farm_cycle"] as? String == farmCycleStyleScope?.id,
           existing["status"] as? String == status,
           existing["scans_total"] as? Int == scansTotal,
           existing["qr_scanned"] as? Bool == (scansTotal > 0),
           existing["visit_owner"] as? String == (visitOwner ?? ""),
           existing["suppress_selected_highlight"] as? Bool == Self.shouldSuppressSelectedHighlight(status: status, scansTotal: scansTotal),
           isLinked.map({ (existing["is_linked"] as? Bool) == $0 }) ?? true {
            return
        }

        buildingFeatureStateCache[featureId] = state
        guard let mapView else { return }
        applyBuildingFeatureState(featureId: featureId, state: state, mapView: mapView, logSuccess: false)
    }

    private func updateBuildingTownhomeOverlayState(gersId: String, hasTownhomeOverlay: Bool) {
        let featureId = gersId.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !featureId.isEmpty else { return }

        var state = buildingFeatureStateCache[featureId] ?? [:]
        guard state["has_townhome_overlay"] as? Bool != hasTownhomeOverlay else { return }

        state["has_townhome_overlay"] = hasTownhomeOverlay
        buildingFeatureStateCache[featureId] = state
        guard let mapView else { return }
        applyBuildingFeatureState(featureId: featureId, state: state, mapView: mapView, logSuccess: false)
    }

    private static func shouldSuppressSelectedHighlight(status: String, scansTotal: Int) -> Bool {
        if scansTotal > 0 {
            return true
        }

        let normalizedStatus = status.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return !["", "none", "not_visited", "unvisited", "untouched"].contains(normalizedStatus)
    }

    /// Update an address circle's feature state (for 3D address pillars). Use addressId (UUID string) as featureId.
    /// Normalizes addressId to lowercase so it matches Postgres JSON (UUIDs are lowercase there).
    func updateAddressState(addressId: String, status: String, scansTotal: Int, visitOwner: String? = nil) {
        let normalizedId = addressId.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !normalizedId.isEmpty else { return }

        var state: [String: Any] = [
            "card_engaged": addressFeatureStateCache[normalizedId]?["card_engaged"] as? Bool ?? false,
            "status": status,
            "scans_total": scansTotal,
            "qr_scanned": scansTotal > 0,
            "visit_owner": visitOwner ?? ""
        ]

        if let scope = farmCycleStyleScope { state = scope.stamp(state) }
        if let existing = addressFeatureStateCache[normalizedId],
           existing["farm_cycle"] as? String == farmCycleStyleScope?.id,
           existing["status"] as? String == status,
           existing["scans_total"] as? Int == scansTotal,
           existing["qr_scanned"] as? Bool == (scansTotal > 0),
           existing["visit_owner"] as? String == (visitOwner ?? "") {
            return
        }

        addressFeatureStateCache[normalizedId] = state
        guard let mapView else { return }
        applyAddressFeatureState(featureId: normalizedId, state: state, mapView: mapView, logSuccess: false)
    }

    private func applyBuildingFeatureState(
        featureId: String,
        state: [String: Any],
        mapView: MapView,
        logSuccess: Bool
    ) {
        var state = FarmCycleStyleScope.renderedState(state)
        if state["selected"] as? Bool == true {
            // A linked address hides the roof highlight only when its own unit slice can show it.
            let suppressionKey = state["farm_cycle"] == nil ? "suppress_selected_highlight" : "farm_suppress_selected_highlight"
            let selectedUnitHasOverlay = selectedTownhomeAddressByBuilding[featureId].map {
                townhomeOverlayFeatureIdsByBuildingIdentifier[featureId]?.contains($0) == true
            } ?? false
            state[suppressionKey] = (state[suppressionKey] as? Bool == true) || selectedUnitHasOverlay
        }
        if featureStateSourceExists(Self.buildingsSourceId, on: mapView.mapboxMap) {
            mapView.mapboxMap.setFeatureState(
                sourceId: Self.buildingsSourceId,
                sourceLayerId: nil,
                featureId: featureId,
                state: state
            ) { result in
                switch result {
                case .success:
                    if logSuccess {
                        print("✅ [MapLayer] Updated feature state for \(featureId)")
                    }
                case .failure(let error):
                    print("❌ [MapLayer] Error updating feature state: \(error)")
                }
            }
        }

        if let diamondBuildingLayer = installedDiamondManifest?.sourceLayers?.buildings,
           let diamondBuildingSourceId = existingDiamondSourceId(
            preferred: VectorTileDiamondGeometryProvider.buildingSourceId,
            on: mapView.mapboxMap
           ) {
            mapView.mapboxMap.setFeatureState(
                sourceId: diamondBuildingSourceId,
                sourceLayerId: diamondBuildingLayer,
                featureId: featureId,
                state: state
            ) { result in
                switch result {
                case .success:
                    if logSuccess {
                        print("💎 [DIAMOND] Updated building feature state for \(featureId)")
                    }
                case .failure(let error):
                    print("❌ [DIAMOND] Error updating building feature state: \(error)")
                }
            }
        }

        updateDiamondParcelState(featureId: featureId, state: state, logSuccess: logSuccess)
    }

    private func applyAddressFeatureState(
        featureId normalizedId: String,
        state: [String: Any],
        mapView: MapView,
        logSuccess: Bool
    ) {
        let state = FarmCycleStyleScope.renderedState(state)
        if featureStateSourceExists(Self.addressesSourceId, on: mapView.mapboxMap) {
            mapView.mapboxMap.setFeatureState(
                sourceId: Self.addressesSourceId,
                sourceLayerId: nil,
                featureId: normalizedId,
                state: state
            ) { result in
                switch result {
                case .success:
                    if logSuccess {
                        print("✅ [MapLayer] Updated address feature state for \(normalizedId)")
                    }
                case .failure(let error):
                    print("❌ [MapLayer] Error updating address feature state: \(error)")
                }
            }
        }

        if featureStateSourceExists(Self.townhomeOverlaySourceId, on: mapView.mapboxMap),
           let engaged = state["card_engaged"] as? Bool {
            mapView.mapboxMap.setFeatureState(sourceId: Self.townhomeOverlaySourceId,
                sourceLayerId: nil, featureId: normalizedId,
                state: ["card_engaged": engaged], callback: { _ in })
        }

        if featureStateSourceExists(Self.parcelsSourceId, on: mapView.mapboxMap) {
            mapView.mapboxMap.setFeatureState(
                sourceId: Self.parcelsSourceId,
                sourceLayerId: nil,
                featureId: normalizedId,
                state: state,
                callback: { _ in }
            )
        }

        if let diamondBuildingLayer = installedDiamondManifest?.sourceLayers?.buildings,
           let diamondBuildingSourceId = existingDiamondSourceId(
            preferred: VectorTileDiamondGeometryProvider.buildingSourceId,
            on: mapView.mapboxMap
           ) {
            mapView.mapboxMap.setFeatureState(
                sourceId: diamondBuildingSourceId,
                sourceLayerId: diamondBuildingLayer,
                featureId: normalizedId,
                state: state
            ) { result in
                switch result {
                case .success:
                    if logSuccess {
                        print("💎 [DIAMOND] Updated building feature state for address \(normalizedId)")
                    }
                case .failure(let error):
                    print("❌ [DIAMOND] Error updating building feature state: \(error)")
                }
            }
        }

        if let diamondAddressLayer = installedDiamondManifest?.sourceLayers?.primaryAddressLayer,
           let diamondAddressSourceId = existingDiamondSourceId(
            preferred: VectorTileDiamondGeometryProvider.addressSourceId,
            on: mapView.mapboxMap
           ) {
            mapView.mapboxMap.setFeatureState(
                sourceId: diamondAddressSourceId,
                sourceLayerId: diamondAddressLayer,
                featureId: normalizedId,
                state: state
            ) { result in
                switch result {
                case .success:
                    if logSuccess {
                        print("💎 [DIAMOND] Updated address feature state for \(normalizedId)")
                    }
                case .failure(let error):
                    print("❌ [DIAMOND] Error updating address feature state: \(error)")
                }
            }
        }

        updateDiamondParcelState(featureId: normalizedId, state: state, logSuccess: logSuccess)
        for parcelId in parcelIdsByAddressId[normalizedId] ?? [] {
            applyParcelFeatureState(featureId: parcelId, state: state, mapView: mapView)
            applyParcelFeatureState(featureId: "parcel:" + parcelId, state: state, mapView: mapView)
        }
    }

    private func replayCachedFeatureStates(reason: String) {
        replayCachedBuildingFeatureStates(reason: reason)
        replayCachedAddressFeatureStates(reason: reason)
        replayParcelSelections()
    }

    private func replayCachedBuildingFeatureStates(reason: String, featureIDs: Set<String>? = nil) {
        guard let mapView, !buildingFeatureStateCache.isEmpty else { return }
        for featureId in featureIDs ?? Set(buildingFeatureStateCache.keys) {
            guard let state = buildingFeatureStateCache[featureId] else { continue }
            applyBuildingFeatureState(featureId: featureId, state: state, mapView: mapView, logSuccess: false)
        }
        replayTownhomeOverlaySelectionStates(reason: reason)
        print("🧪 [MAP_DEBUG] feature_state_replay kind=buildings reason=\(reason) count=\(buildingFeatureStateCache.count)")
    }

    private func replayCachedAddressFeatureStates(reason: String, featureIDs: Set<String>? = nil) {
        guard let mapView, !addressFeatureStateCache.isEmpty else { return }
        for featureId in featureIDs ?? Set(addressFeatureStateCache.keys) {
            guard let state = addressFeatureStateCache[featureId] else { continue }
            applyAddressFeatureState(featureId: featureId, state: state, mapView: mapView, logSuccess: false)
        }
        print("🧪 [MAP_DEBUG] feature_state_replay kind=addresses reason=\(reason) count=\(addressFeatureStateCache.count)")
    }

    private func existingDiamondSourceId(preferred: String, on map: MapboxMap) -> String? {
        if featureStateSourceExists(preferred, on: map) {
            return preferred
        }
        if preferred != VectorTileDiamondGeometryProvider.sourceId,
           featureStateSourceExists(VectorTileDiamondGeometryProvider.sourceId, on: map) {
            return VectorTileDiamondGeometryProvider.sourceId
        }
        return nil
    }

    private func replayTownhomeOverlaySelectionStates(reason: String) {
        guard let mapView,
              featureStateSourceExists(Self.townhomeOverlaySourceId, on: mapView.mapboxMap),
              !townhomeOverlayFeatureIdsByBuildingIdentifier.isEmpty else {
            return
        }

        let selectedBuildingIds = buildingFeatureStateCache.compactMap { featureId, state -> String? in
            (state["selected"] as? Bool) == true ? featureId : nil
        }
        let selectedOverlayFeatureIds = selectedBuildingIds.flatMap { buildingID -> [String] in
            let ids = overlayFeatureIds(forBuildingIdentifiers: [buildingID])
            guard let addressID = selectedTownhomeAddressByBuilding[buildingID] else { return ids }
            return ids.filter { $0.lowercased() == addressID }
        }
        guard !selectedOverlayFeatureIds.isEmpty else { return }
        applyTownhomeOverlaySelection(featureIds: selectedOverlayFeatureIds, isSelected: true, mapView: mapView)
        print("🧪 [MAP_DEBUG] feature_state_replay kind=townhomes reason=\(reason) count=\(selectedOverlayFeatureIds.count)")
    }

    private func overlayFeatureIds(forBuildingIdentifiers buildingIdentifiers: [String]) -> [String] {
        var seen = Set<String>()
        return buildingIdentifiers
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
            .flatMap { townhomeOverlayFeatureIdsByBuildingIdentifier[$0] ?? [] }
            .filter { seen.insert($0).inserted }
    }

    private func applyTownhomeOverlaySelection(featureIds: [String], isSelected: Bool, mapView: MapView) {
        guard featureStateSourceExists(Self.townhomeOverlaySourceId, on: mapView.mapboxMap) else { return }
        for featureId in featureIds {
            mapView.mapboxMap.setFeatureState(
                sourceId: Self.townhomeOverlaySourceId,
                sourceLayerId: nil,
                featureId: featureId,
                state: ["selected": isSelected],
                callback: { _ in }
            )
        }
    }

    private func installedDiamondParcelLayerId() -> String? {
        let layer = installedDiamondManifest?.parcelSourceLayer ?? installedDiamondManifest?.sourceLayers?.parcels
        guard let trimmed = layer?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty else {
            return nil
        }
        return trimmed
    }

    private func updateDiamondParcelState(featureId: String, state: [String: Any], logSuccess: Bool = true) {
        guard let mapView = mapView,
              let parcelLayer = installedDiamondParcelLayerId(),
              let diamondParcelSourceId = existingDiamondSourceId(
                preferred: VectorTileDiamondGeometryProvider.parcelSourceId,
                on: mapView.mapboxMap
              ) else {
            return
        }

        mapView.mapboxMap.setFeatureState(
            sourceId: diamondParcelSourceId,
            sourceLayerId: parcelLayer,
            featureId: featureId.lowercased(),
            state: state
        ) { result in
            switch result {
            case .success:
                if logSuccess {
                    print("💎 [DIAMOND] Updated parcel feature state for \(featureId)")
                }
            case .failure(let error):
                print("❌ [DIAMOND] Error updating parcel feature state: \(error)")
            }
        }
    }

    func updateBuildingSelection(gersId: String, isSelected: Bool) {
        updateBuildingSelection(identifiers: [gersId], isSelected: isSelected)
    }

    func updateBuildingSelection(identifiers: [String], isSelected: Bool, addressId: UUID? = nil) {
        guard let mapView = mapView else { return }
        var seen = Set<String>()
        let featureIds = identifiers
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
            .filter { !$0.isEmpty && seen.insert($0).inserted }
        guard !featureIds.isEmpty else { return }

        for featureId in featureIds {
            if isSelected, let addressId {
                selectedTownhomeAddressByBuilding[featureId] = addressId.uuidString.lowercased()
            } else {
                selectedTownhomeAddressByBuilding.removeValue(forKey: featureId)
            }
            var state = buildingFeatureStateCache[featureId] ?? [:]
            state["selected"] = isSelected
            buildingFeatureStateCache[featureId] = state
            applyBuildingFeatureState(featureId: featureId, state: state, mapView: mapView, logSuccess: false)
        }

        var overlayFeatureIds = overlayFeatureIds(forBuildingIdentifiers: featureIds)
        if isSelected, let addressId {
            // Switching units in the same roof must clear the previous slice first.
            applyTownhomeOverlaySelection(featureIds: overlayFeatureIds, isSelected: false, mapView: mapView)
            overlayFeatureIds = overlayFeatureIds.filter { $0.lowercased() == addressId.uuidString.lowercased() }
        }
        applyTownhomeOverlaySelection(featureIds: overlayFeatureIds, isSelected: isSelected, mapView: mapView)
    }

    /// A separate screen-sized ring makes edit selection visible even when the
    /// underlying tile uses an unexpected feature ID or status colour.
    func updateEditorAddressHighlight(coordinate: CLLocationCoordinate2D?) {
        guard let map = mapView?.mapboxMap else { return }
        let sourceID = "editor-address-selection-source"
        let layerID = "editor-address-selection-ring"
        do {
            if !map.sourceExists(withId: sourceID) {
                var source = GeoJSONSource(id: sourceID)
                source.data = .featureCollection(FeatureCollection(features: []))
                try map.addSource(source)
            }
            if !map.layerExists(withId: layerID) {
                var ring = CircleLayer(id: layerID, source: sourceID)
                ring.circleRadius = .constant(18)
                ring.circleColor = .constant(StyleColor(.clear))
                ring.circleStrokeColor = .constant(StyleColor(.white))
                ring.circleStrokeWidth = .constant(4)
                ring.circlePitchAlignment = .constant(.viewport)
                try map.addLayer(ring)
            }
            let features = coordinate.map { [Feature(geometry: .point(Point($0)))] } ?? []
            map.updateGeoJSONSource(withId: sourceID, geoJSON: .featureCollection(FeatureCollection(features: features)))
        } catch {
            print("Unable to show address selection: \(error)")
        }
    }

    func updateAddressSelection(addressId: String, isSelected: Bool, editing: Bool = false) {
        guard let mapView = mapView else { return }
        let featureId = addressId.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !featureId.isEmpty else { return }
        let state: [String: Any] = ["selected": isSelected, "edit_selected": editing && isSelected]
        var cached = addressFeatureStateCache[featureId] ?? [:]
        cached["selected"] = isSelected
        cached["edit_selected"] = editing && isSelected
        addressFeatureStateCache[featureId] = cached

        mapView.mapboxMap.setFeatureState(
            sourceId: Self.addressesSourceId,
            sourceLayerId: nil,
            featureId: featureId,
            state: state,
            callback: { _ in }
        )

        if mapView.mapboxMap.sourceExists(withId: Self.parcelsSourceId) {
            mapView.mapboxMap.setFeatureState(
                sourceId: Self.parcelsSourceId,
                sourceLayerId: nil,
                featureId: featureId,
                state: state,
                callback: { _ in }
            )
        }

        if let diamondBuildingLayer = installedDiamondManifest?.sourceLayers?.buildings,
           let diamondBuildingSourceId = existingDiamondSourceId(
            preferred: VectorTileDiamondGeometryProvider.buildingSourceId,
            on: mapView.mapboxMap
           ) {
            mapView.mapboxMap.setFeatureState(
                sourceId: diamondBuildingSourceId,
                sourceLayerId: diamondBuildingLayer,
                featureId: featureId,
                state: state,
                callback: { _ in }
            )
        }

        if let diamondAddressLayer = installedDiamondManifest?.sourceLayers?.primaryAddressLayer,
           let diamondAddressSourceId = existingDiamondSourceId(
            preferred: VectorTileDiamondGeometryProvider.addressSourceId,
            on: mapView.mapboxMap
           ) {
            mapView.mapboxMap.setFeatureState(
                sourceId: diamondAddressSourceId,
                sourceLayerId: diamondAddressLayer,
                featureId: featureId,
                state: state,
                callback: { _ in }
            )
        }

        updateDiamondParcelState(featureId: featureId, state: state)
    }

    func updateParcelSelection(featureIds: [String], isSelected: Bool) {
        guard let mapView = mapView else { return }
        let normalizedFeatureIds = normalizedParcelSelectionFeatureIds(featureIds)
        guard !normalizedFeatureIds.isEmpty else { return }
        let state: [String: Any] = ["selected": isSelected]

        for featureId in normalizedFeatureIds {
            if isSelected { parcelSelectionCache.insert(featureId) } else { parcelSelectionCache.remove(featureId) }
            applyParcelFeatureState(featureId: featureId, state: state, mapView: mapView)
        }
    }

    private func replayParcelSelections() {
        guard let mapView else { return }
        for id in parcelSelectionCache { applyParcelFeatureState(featureId: id, state: ["selected": true], mapView: mapView) }
    }

    private func normalizedParcelSelectionFeatureIds(_ featureIds: [String]) -> [String] {
        var seen = Set<String>()
        var normalized: [String] = []
        for featureId in featureIds {
            let trimmed = featureId.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }
            for candidate in [trimmed, trimmed.lowercased()] where seen.insert(candidate).inserted {
                normalized.append(candidate)
            }
        }
        return normalized
    }

    private func applyParcelFeatureState(featureId: String, state: [String: Any], mapView: MapView) {
        if mapView.mapboxMap.sourceExists(withId: Self.parcelsSourceId) {
            mapView.mapboxMap.setFeatureState(
                sourceId: Self.parcelsSourceId,
                sourceLayerId: nil,
                featureId: featureId,
                state: state,
                callback: { _ in }
            )
        }

        guard let parcelLayer = installedDiamondParcelLayerId(),
              let diamondParcelSourceId = existingDiamondSourceId(
                preferred: VectorTileDiamondGeometryProvider.parcelSourceId,
                on: mapView.mapboxMap
              ) else {
            return
        }

        mapView.mapboxMap.setFeatureState(
            sourceId: diamondParcelSourceId,
            sourceLayerId: parcelLayer,
            featureId: featureId,
            state: state,
            callback: { _ in }
        )
    }
    
    // Coverage is a presentation-only override; keep the original style values so
    // switching it off restores every status colour without modifying saved data.
    private var coverageOriginalColors: [String: Any] = [:]
    private var coverageModeEnabled = false

    func setCoverageMode(_ enabled: Bool) {
        coverageModeEnabled = enabled
        guard let map = mapView?.mapboxMap else { return }
        let layers: [(String, String, Bool)] = [
            (Self.buildingsLayerId, "fill-extrusion-color", false),
            (Self.townhomeOverlayLayerId, "fill-extrusion-color", true),
            (Self.addressesLayerId, "fill-extrusion-color", false),
            (Self.parcelsFillLayerId, "fill-color", false),
            (Self.parcelsLineLayerId, "line-color", false),
            (VectorTileDiamondGeometryProvider.parcelFillLayerId, "fill-color", false),
            (VectorTileDiamondGeometryProvider.parcelLineLayerId, "line-color", false),
            (Self.manualPinBaseLayerId, "fill-extrusion-color", false),
            (VectorTileDiamondGeometryProvider.buildingFillLayerId, "fill-extrusion-color", false),
            (VectorTileDiamondGeometryProvider.addressCircleLayerId, "fill-extrusion-color", false),
            (VectorTileDiamondGeometryProvider.addressCircleLayerId, "circle-color", false)
        ]
        for (id, property, segment) in layers where map.layerExists(withId: id) {
            let key = id + ":" + property
            if enabled {
                let current = map.layerProperty(for: id, property: property)
                guard !(current.value is NSNull) else { continue }
                if coverageOriginalColors[key] == nil { coverageOriginalColors[key] = current.value }
                let status: [Any] = segment
                    ? ["coalesce", ["get", "segment_status"], "not_visited"]
                    : ["coalesce", ["feature-state", "status"], ["get", "status"], "not_visited"]
                let expression: [Any] = ["match", status,
                    ["none", "untouched", "unvisited", "not_visited", "flyer_unvisited", "do_not_knock"], "#ef4444",
                    "#22c55e"]
                let scopedExpression = farmCycleStyleScope?.expression(expression) ?? expression
                try? map.setLayerProperty(for: id, property: property, value: scopedExpression)
            } else if let original = coverageOriginalColors.removeValue(forKey: key) {
                try? map.setLayerProperty(for: id, property: property, value: original)
            }
        }
    }

    // MARK: - Status Filters
    
    /// Update layer filter based on status toggles
    func updateStatusFilter() {
        defer { applyFarmCycleStyle() }
        guard let mapView = mapView else { return }

        do {
            var updatedAnyLayer = false
            if mapView.mapboxMap.layerExists(withId: Self.buildingsLayerId) {
                try mapView.mapboxMap.updateLayer(withId: Self.buildingsLayerId, type: FillExtrusionLayer.self) { layer in
                    layer.filter = Self.buildingsStatusFilter(
                        showQrScanned: showQrScanned,
                        showConversations: showConversations,
                        showTouched: showTouched,
                        showUntouched: showUntouched
                    )
                }
                updatedAnyLayer = true
            }
            if mapView.mapboxMap.layerExists(withId: Self.buildingsLeadGlowLayerId) {
                try mapView.mapboxMap.updateLayer(withId: Self.buildingsLeadGlowLayerId, type: LineLayer.self) { layer in
                    layer.filter = Self.buildingsStatusFilter(
                        showQrScanned: showQrScanned,
                        showConversations: showConversations,
                        showTouched: showTouched,
                        showUntouched: showUntouched
                    )
                }
                updatedAnyLayer = true
            }
            if mapView.mapboxMap.layerExists(withId: Self.townhomeOverlayLayerId) {
                try mapView.mapboxMap.updateLayer(withId: Self.townhomeOverlayLayerId, type: FillExtrusionLayer.self) { layer in
                    layer.filter = Self.townhomeOverlayFilter(
                        showConversations: showConversations,
                        showTouched: showTouched,
                        showUntouched: showUntouched
                    )
                }
                updatedAnyLayer = true
            }
            if mapView.mapboxMap.layerExists(withId: Self.townhomeSliceOutlineLayerId) {
                try mapView.mapboxMap.updateLayer(withId: Self.townhomeSliceOutlineLayerId, type: LineLayer.self) { layer in
                    layer.filter = Self.townhomeOverlayFilter(
                        showConversations: showConversations,
                        showTouched: showTouched,
                        showUntouched: showUntouched
                    )
                }
                updatedAnyLayer = true
            }
            if mapView.mapboxMap.layerExists(withId: Self.townhomeOutlineLayerId) {
                try mapView.mapboxMap.updateLayer(withId: Self.townhomeOutlineLayerId, type: LineLayer.self) { layer in
                    layer.filter = Self.townhomeOverlayFilter(
                        showConversations: showConversations,
                        showTouched: showTouched,
                        showUntouched: showUntouched
                    )
                }
                updatedAnyLayer = true
            }
            if mapView.mapboxMap.layerExists(withId: Self.townhomeDividerLayerId) {
                try mapView.mapboxMap.updateLayer(withId: Self.townhomeDividerLayerId, type: LineLayer.self) { layer in
                    layer.filter = Self.townhomeDividerFilter()
                }
                updatedAnyLayer = true
            }
            if mapView.mapboxMap.layerExists(withId: Self.townhomeDividerStripLayerId) {
                try mapView.mapboxMap.updateLayer(withId: Self.townhomeDividerStripLayerId, type: FillExtrusionLayer.self) { layer in
                    layer.filter = Self.townhomeDividerStripFilter()
                }
                updatedAnyLayer = true
            }
            if mapView.mapboxMap.layerExists(withId: Self.townhomeLeadGlowLayerId) {
                try mapView.mapboxMap.updateLayer(withId: Self.townhomeLeadGlowLayerId, type: LineLayer.self) { layer in
                    layer.filter = Self.townhomeOverlayFilter(
                        showConversations: showConversations,
                        showTouched: showTouched,
                        showUntouched: showUntouched
                    )
                }
                updatedAnyLayer = true
            }
            guard updatedAnyLayer else { return }
            print(
                "✅ [MapLayer] Updated status filter " +
                "qr=\(showQrScanned) conversations=\(showConversations) " +
                "touched=\(showTouched) untouched=\(showUntouched)"
            )
        } catch {
            print("❌ [MapLayer] Error updating filter: \(error)")
        }
    }

    private static func buildingsStatusFilter(
        showQrScanned: Bool,
        showConversations: Bool,
        showTouched: Bool,
        showUntouched: Bool
    ) -> Exp {
        if showQrScanned, showConversations, showTouched, showUntouched {
            return polygonGeometryFilter()
        }

        return Exp(.all) {
            polygonGeometryFilter()
            Exp(.switchCase) {
                Exp(.gt) {
                    Exp(.coalesce) {
                        Exp(.featureState) { "scans_total" }
                        Exp(.get) { "scans_total" }
                        0
                    }
                    0
                }
                showQrScanned
                Exp(.match) {
                    Self.layerStatusExpression
                    "hot"
                    showConversations
                    "talked"
                    showConversations
                    "appointment"
                    showConversations
                    "lead"
                    showConversations
                    "hot_lead"
                    showConversations
                    "flyer_unvisited"
                    showUntouched
                    "untouched"
                    showUntouched
                    "unvisited"
                    showUntouched
                    "none"
                    showUntouched
                    "visited"
                    showTouched
                    "do_not_knock"
                    showTouched
                    "delivered"
                    showTouched
                    "no_answer"
                    showTouched
                    "future_seller"
                    showConversations
                    "follow_up"
                    showConversations
                    "not_visited"
                    showUntouched
                    showUntouched
                }
            }
        }
    }

    private static func townhomeOverlayFilter(
        showConversations: Bool,
        showTouched: Bool,
        showUntouched: Bool
    ) -> Exp {
        if showConversations, showTouched, showUntouched {
            return polygonGeometryFilter()
        }

        return Exp(.all) {
            polygonGeometryFilter()
            Exp(.match) {
                Exp(.get) { "segment_status" }
                "hot"
                showConversations
                "lead"
                showConversations
                "appointment"
                showConversations
                "hot_lead"
                showConversations
                "future_seller"
                showConversations
                "follow_up"
                showConversations
                "flyer_unvisited"
                showUntouched
                "visited"
                showTouched
                "do_not_knock"
                showTouched
                "no_answer"
                showTouched
                "not_visited"
                showUntouched
                showUntouched
            }
        }
    }

    private static func polygonGeometryFilter() -> Exp {
        Exp(.match) {
            Exp(.geometryType)
            "Polygon"
            true
            "MultiPolygon"
            true
            false
        }
    }

    private static func townhomeDividerFilter() -> Exp {
        Exp(.all) {
            Exp(.eq) {
                Exp(.geometryType)
                "LineString"
            }
            Exp(.eq) {
                Exp(.get) { "feature_kind" }
                "divider"
            }
        }
    }

    private static func townhomeDividerStripFilter() -> Exp {
        Exp(.all) {
            Exp(.eq) {
                Exp(.geometryType)
                "Polygon"
            }
            Exp(.eq) {
                Exp(.get) { "feature_kind" }
                "divider_strip"
            }
        }
    }

    private struct OverlayAddressContext {
        let id: UUID
        let buildingGersId: String
        let houseNumber: String?
        let unit: String?
        let streetName: String?
        let formatted: String?
        let coordinate: CLLocationCoordinate2D?
    }

    private enum TownhomeAddressResolutionSource: String {
        case explicitMap = "explicit_map"
        case embeddedFallback = "embedded_fallback"
    }

    private struct TownhomeAddressResolution {
        let addresses: [OverlayAddressContext]
        let linkedCount: Int
        let source: TownhomeAddressResolutionSource
    }

#if DEBUG
    private struct TownhomeOverlayAudit {
        let buildingId: String
        let source: TownhomeAddressResolutionSource
        let linkedCount: Int
        let renderedSliceCount: Int
    }
#endif

    private struct ProjectedPoint {
        let x: Double
        let y: Double
    }

    private struct RotatedPoint {
        let u: Double
        let v: Double
    }

    private struct TownhomeSliceAxis {
        let center: (lon: Double, lat: Double)
        let metersPerLat: Double
        let metersPerLon: Double
        let angle: Double
        let minU: Double
        let maxU: Double

        func rotatedPoint(for coordinate: CLLocationCoordinate2D) -> RotatedPoint {
            let x = (coordinate.longitude - center.lon) * metersPerLon
            let y = (coordinate.latitude - center.lat) * metersPerLat
            return RotatedPoint(
                u: x * cos(angle) + y * sin(angle),
                v: -x * sin(angle) + y * cos(angle)
            )
        }
    }

    private nonisolated static func orderedAddressResolutionForTownhome(
        buildingIdentifiers: [String],
        embeddedAddressIds: [UUID],
        fallbackAddressId: String?,
        addressesById: [UUID: OverlayAddressContext],
        addressesByBuilding: [String: [OverlayAddressContext]],
        orderedAddressIdsByBuilding: [String: [UUID]]
    ) -> TownhomeAddressResolution {
        if let mappedIds = explicitlyMappedAddressIds(
            for: buildingIdentifiers,
            orderedAddressIdsByBuilding: orderedAddressIdsByBuilding
        ) {
            let normalizedIds = dedupePreservingOrder(mappedIds)
            let addresses = deduplicatedOverlayAddressesForDisplay(
                normalizedIds.compactMap { addressesById[$0] }
            )
            return TownhomeAddressResolution(
                addresses: addresses,
                linkedCount: normalizedIds.count,
                source: .explicitMap
            )
        }

        let identifierSet = Set(buildingIdentifiers)
        let normalizedIds = dedupePreservingOrder(embeddedAddressIds)
        var ordered = normalizedIds.compactMap { addressesById[$0] }
        let seen = Set(ordered.map(\.id))

        let matchedAddresses = identifierSet
            .flatMap { addressesByBuilding[$0] ?? [] }
            .filter { !seen.contains($0.id) }
            .sorted(by: compareOverlayAddresses)

        ordered.append(contentsOf: matchedAddresses)
        ordered = deduplicatedOverlayAddressesForDisplay(ordered)
        if !ordered.isEmpty {
            return TownhomeAddressResolution(
                addresses: ordered,
                linkedCount: ordered.count,
                source: .embeddedFallback
            )
        }

        if let fallbackAddressId,
           let uuid = UUID(uuidString: fallbackAddressId),
           let address = addressesById[uuid] {
            return TownhomeAddressResolution(
                addresses: [address],
                linkedCount: 1,
                source: .embeddedFallback
            )
        }

        return TownhomeAddressResolution(
            addresses: [],
            linkedCount: 0,
            source: .embeddedFallback
        )
    }

    private nonisolated static func explicitlyMappedAddressIds(
        for buildingIdentifiers: [String],
        orderedAddressIdsByBuilding: [String: [UUID]]
    ) -> [UUID]? {
        let normalizedMap = orderedAddressIdsByBuilding
        guard !normalizedMap.isEmpty else { return nil }

        var foundExplicitEntry = false
        var mappedIds: [UUID] = []
        for identifier in buildingIdentifiers {
            let normalized = identifier.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            guard !normalized.isEmpty,
                  let ids = normalizedMap[normalized] else { continue }
            foundExplicitEntry = true
            mappedIds.append(contentsOf: ids)
        }

        return foundExplicitEntry ? dedupePreservingOrder(mappedIds) : nil
    }

    private nonisolated static func normalizedOrderedAddressIdsByBuilding(
        _ orderedAddressIdsByBuilding: [String: [UUID]]
    ) -> [String: [UUID]] {
        var normalized: [String: [UUID]] = [:]
        for (identifier, addressIds) in orderedAddressIdsByBuilding {
            let key = identifier.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            guard !key.isEmpty else { continue }
            normalized[key, default: []].append(contentsOf: addressIds)
        }

        for key in Array(normalized.keys) {
            normalized[key] = dedupePreservingOrder(normalized[key] ?? [])
        }
        return normalized
    }

    private nonisolated static func overlayAddressContextsById(_ addresses: [AddressFeature]) -> [UUID: OverlayAddressContext] {
        var contexts: [UUID: OverlayAddressContext] = [:]
        for feature in addresses {
            guard let idString = feature.properties.id ?? feature.id,
                  let id = UUID(uuidString: idString) else { continue }
            contexts[id] = OverlayAddressContext(
                id: id,
                buildingGersId: (feature.properties.buildingGersId ?? feature.properties.gersId ?? "")
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                    .lowercased(),
                houseNumber: feature.properties.houseNumber,
                unit: feature.properties.unit,
                streetName: feature.properties.streetName,
                formatted: feature.properties.formatted,
                coordinate: coordinate(for: feature.geometry)
            )
        }
        return contexts
    }

#if DEBUG
    private static func townhomeOverlayAuditCounts(
        buildings: [BuildingFeature],
        addresses: [AddressFeature],
        orderedAddressIdsByBuilding: [String: [UUID]]
    ) -> [TownhomeOverlayAudit] {
        let addressContextsById = overlayAddressContextsById(addresses)
        let addressesByBuilding = Dictionary(grouping: addressContextsById.values, by: \.buildingGersId)
        let normalizedLinks = normalizedOrderedAddressIdsByBuilding(orderedAddressIdsByBuilding)
        return buildings.compactMap { building in
            let buildingId = (building.properties.canonicalBuildingIdentifier ?? building.id ?? "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .lowercased()
            guard !buildingId.isEmpty else { return nil }
            let resolution = orderedAddressResolutionForTownhome(
                buildingIdentifiers: normalizedBuildingIdentifiers(for: building),
                embeddedAddressIds: building.properties.addressUUIDs,
                fallbackAddressId: building.properties.addressId,
                addressesById: addressContextsById,
                addressesByBuilding: addressesByBuilding,
                orderedAddressIdsByBuilding: normalizedLinks
            )
            return TownhomeOverlayAudit(
                buildingId: buildingId,
                source: resolution.source,
                linkedCount: resolution.linkedCount,
                renderedSliceCount: shouldRenderTownhomeOverlay(for: resolution.addresses)
                    ? resolution.addresses.count
                    : 0
            )
        }
    }
#endif

    private nonisolated static func shouldRenderTownhomeOverlay(for addresses: [OverlayAddressContext]) -> Bool {
        // Apartment units at one civic address are a shared building, not
        // side-by-side townhomes. Keep their separate records in the unit list.
        let hasUnits = addresses.contains { address in
            !(address.unit ?? "").isEmpty || BuildingUnitLabels.unit(in: address.formatted ?? "") != nil
        }
        let civicAddresses = Set(addresses.compactMap { address -> String? in
            guard let formatted = address.formatted, !formatted.isEmpty else { return nil }
            return BuildingUnitLabels.baseAddress(formatted).lowercased()
        })
        if hasUnits && civicAddresses.count == 1 { return false }
        return Set(addresses.map(\.id)).count >= Self.townhomeOverlayMinimumUnitCount
    }

    private nonisolated static func deduplicatedOverlayAddressesForDisplay(_ addresses: [OverlayAddressContext]) -> [OverlayAddressContext] {
        guard addresses.count > 1 else { return addresses }

        var orderedKeys: [String] = []
        var keyedAddresses: [String: OverlayAddressContext] = [:]
        for address in addresses {
            let key = normalizedAddressIdentity(for: address)
            guard keyedAddresses[key] == nil else { continue }
            orderedKeys.append(key)
            keyedAddresses[key] = address
        }
        return orderedKeys.compactMap { keyedAddresses[$0] }
    }

    private nonisolated static func normalizedBuildingIdentifiers(for building: BuildingFeature) -> [String] {
        let rawValues = building.properties.buildingIdentifierCandidates.map(Optional.some) + [
            building.id,
            building.properties.id,
            building.properties.gersId,
            building.properties.buildingId,
            building.properties.publicBuildingId,
            building.properties.canonicalBuildingId,
            building.properties.canonicalBuildingIdentifier
        ]

        var seen = Set<String>()
        return rawValues
            .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
            .filter { !$0.isEmpty && seen.insert($0).inserted }
    }

    private static func compareOverlayAddresses(_ lhs: OverlayAddressContext, _ rhs: OverlayAddressContext) -> Bool {
        let lhsStreet = normalizedStreetName(for: lhs)
        let rhsStreet = normalizedStreetName(for: rhs)
        if lhsStreet != rhsStreet {
            return lhsStreet.localizedStandardCompare(rhsStreet) == .orderedAscending
        }

        let lhsHouse = houseNumberSortParts(
            houseNumber: lhs.houseNumber,
            formatted: lhs.formatted
        )
        let rhsHouse = houseNumberSortParts(
            houseNumber: rhs.houseNumber,
            formatted: rhs.formatted
        )

        switch (lhsHouse.number, rhsHouse.number) {
        case let (left?, right?) where left != right:
            return left < right
        case (.some, nil):
            return true
        case (nil, .some):
            return false
        default:
            break
        }

        if lhsHouse.suffix != rhsHouse.suffix {
            return lhsHouse.suffix.localizedStandardCompare(rhsHouse.suffix) == .orderedAscending
        }

        let lhsFormatted = (lhs.formatted ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let rhsFormatted = (rhs.formatted ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return lhsFormatted.localizedStandardCompare(rhsFormatted) == .orderedAscending
    }

    private static func normalizedStreetName(for address: OverlayAddressContext) -> String {
        let explicitStreet = (address.streetName ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if !explicitStreet.isEmpty {
            return explicitStreet
        }

        let formatted = (address.formatted ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let streetOnly = formatted.split(separator: ",", maxSplits: 1, omittingEmptySubsequences: true).first.map(String.init) ?? formatted
        return streetOnly.replacingOccurrences(
            of: #"^\s*\d+[A-Za-z\-]*\s+"#,
            with: "",
            options: .regularExpression
        )
        .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private nonisolated static func normalizedAddressIdentity(for address: OverlayAddressContext) -> String {
        AddressMatcher.identity(
            houseNumber: address.houseNumber,
            streetName: address.streetName,
            formatted: address.formatted, unit: address.unit
        ) ?? address.id.uuidString.lowercased()
    }

    private static func isStreetOnlyOrdinalAddressLabel(_ value: String?) -> Bool {
        let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !trimmed.isEmpty else { return false }
        return trimmed.range(of: #"^\d+(?:st|nd|rd|th)$"#, options: [.regularExpression, .caseInsensitive]) != nil
    }

    private static func houseNumberSortParts(houseNumber: String?, formatted: String?) -> (number: Int?, suffix: String) {
        let rawHouseNumber = (houseNumber ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let rawValue: String
        if !rawHouseNumber.isEmpty, !isStreetOnlyOrdinalAddressLabel(rawHouseNumber) {
            rawValue = rawHouseNumber
        } else {
            let formatted = (formatted ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let streetOnly = formatted.split(separator: ",", maxSplits: 1, omittingEmptySubsequences: true).first.map(String.init) ?? formatted
            rawValue = streetOnly.split(separator: " ", maxSplits: 1, omittingEmptySubsequences: true).first.map(String.init) ?? ""
        }

        let normalized = rawValue.uppercased()
        if isStreetOnlyOrdinalAddressLabel(normalized) {
            return (nil, normalized)
        }
        guard let range = normalized.range(of: #"^\d+"#, options: .regularExpression) else {
            return (nil, normalized)
        }

        let number = Int(normalized[range])
        let suffix = normalized[range.upperBound...].trimmingCharacters(in: .whitespacesAndNewlines)
        return (number, suffix)
    }

    private nonisolated static func dedupePreservingOrder(_ ids: [UUID]) -> [UUID] {
        var seen = Set<UUID>()
        var result: [UUID] = []
        for id in ids where seen.insert(id).inserted {
            result.append(id)
        }
        return result
    }

    private nonisolated static func overlaySegmentStatus(for status: AddressStatus?) -> String {
        guard let status else { return "not_visited" }
        switch status {
        case .talked:
            return "hot"
        case .appointment:
            return "appointment"
        case .futureSeller:
            return "future_seller"
        case .hotLead:
            return "lead"
        case .doNotKnock:
            return "do_not_knock"
        case .noAnswer:
            return "no_answer"
        case .delivered:
            return "visited"
        case .none, .untouched:
            return "not_visited"
        }
    }

    private nonisolated static func overlayVisitOwner(
        for row: AddressStatusRow?,
        currentUserId: UUID?
    ) -> String {
        guard let row else { return "" }
        switch row.status {
        case .delivered:
            guard let actorUserId = row.lastActionBy else { return "" }
            if let currentUserId, actorUserId != currentUserId {
                return "teammate"
            }
            return "self"
        default:
            return ""
        }
    }

    private nonisolated static func polygonRings(from geometry: MapFeatureGeoJSONGeometry) -> [[[Double]]] {
        if let polygon = geometry.asPolygon, let outerRing = cleanedOuterRing(polygon.first) {
            return [outerRing]
        }

        if let multiPolygon = geometry.asMultiPolygon {
            return multiPolygon.compactMap { cleanedOuterRing($0.first) }
        }

        return []
    }

    private nonisolated static func cleanedOuterRing(_ ring: [[Double]]?) -> [[Double]]? {
        guard var ring, ring.count >= 4 else { return nil }
        if ring.first == ring.last {
            ring.removeLast()
        }
        guard ring.count >= 3 else { return nil }
        ring.append(ring[0])
        return ring
    }

    private nonisolated static func coordinate(for geometry: MapFeatureGeoJSONGeometry) -> CLLocationCoordinate2D? {
        if let point = geometry.asPoint, point.count >= 2 {
            return CLLocationCoordinate2D(latitude: point[1], longitude: point[0])
        }
        if let polygon = geometry.asPolygon,
           let ring = cleanedOuterRing(polygon.first) {
            return centroidCoordinate(for: [ring])
        }
        if let multiPolygon = geometry.asMultiPolygon {
            let rings = multiPolygon.compactMap { cleanedOuterRing($0.first) }
            return centroidCoordinate(for: rings)
        }
        return nil
    }

    /// A relationship list is not necessarily in roof order. Use each saved
    /// address position so its label, status and selection share the same slice.
    /// Coincident/partial pins retain the established ordering fallback.
    private nonisolated static func townhomeSliceIndices(
        polygons: [[[Double]]], addresses: [OverlayAddressContext]
    ) -> [UUID: Int] {
        let reverse = shouldReverseTownhomeSliceOrder(polygons: polygons, addresses: addresses)
        let fallback = Dictionary(uniqueKeysWithValues: addresses.enumerated().map {
            ($0.element.id, reverse ? addresses.count - $0.offset - 1 : $0.offset)
        })
        guard addresses.count > 1, let axis = townhomeSliceAxis(for: polygons) else { return fallback }
        let projected = addresses.compactMap { address -> (id: UUID, u: Double)? in
            guard let coordinate = address.coordinate else { return nil }
            let u = axis.rotatedPoint(for: coordinate).u
            return u.isFinite ? (address.id, u) : nil
        }.sorted { $0.u < $1.u }
        guard projected.count == addresses.count,
              zip(projected, projected.dropFirst()).allSatisfy({ abs($0.u - $1.u) > 0.05 }) else {
            return fallback
        }
        return Dictionary(uniqueKeysWithValues: projected.enumerated().map { ($0.element.id, $0.offset) })
    }

    private nonisolated static func shouldReverseTownhomeSliceOrder(
        polygons: [[[Double]]],
        addresses: [OverlayAddressContext]
    ) -> Bool {
        guard addresses.count > 1,
              let axis = townhomeSliceAxis(for: polygons) else {
            return false
        }

        let indexedProjections = addresses.enumerated().compactMap { index, address -> (index: Double, u: Double)? in
            guard let coordinate = address.coordinate else { return nil }
            let projected = axis.rotatedPoint(for: coordinate)
            guard projected.u.isFinite else { return nil }
            return (Double(index), projected.u)
        }
        guard indexedProjections.count >= 2 else { return false }

        let meanIndex = indexedProjections.map(\.index).reduce(0, +) / Double(indexedProjections.count)
        let meanU = indexedProjections.map(\.u).reduce(0, +) / Double(indexedProjections.count)
        let covariance = indexedProjections.reduce(0.0) { partial, projection in
            partial + ((projection.index - meanIndex) * (projection.u - meanU))
        }
        guard abs(covariance) > 0.000001 else { return false }
        return covariance < 0
    }

    // Clip the original footprint against each linked parcel. Accept the result
    // only when each address has one distinct parcel and the parcels
    // cover the footprint without overlap. Otherwise retain the established split.
    nonisolated static func parcelAlignedTownhomeSegments(
        buildingPolygons: [[[Double]]], addressIds: [UUID], parcels: [ParcelFeature],
        allowPartialSingleParcel: Bool = false
    ) -> [UUID: [[[Double]]]]? {
        guard !addressIds.isEmpty,
              Set(addressIds).count == addressIds.count,
              let origin = buildingPolygons.first?.first, origin.count >= 2 else { return nil }
        let targetIds = Set(addressIds)
        var parcelByAddress: [UUID: ParcelFeature] = [:]
        for parcel in parcels {
            let ids = Set(([parcel.properties.addressId].compactMap { $0 } + (parcel.properties.addressIds ?? []))
                .compactMap(UUID.init(uuidString:))).intersection(targetIds)
            guard ids.count <= 1 else { return nil }
            for id in ids {
                guard parcelByAddress[id] == nil else { return nil }
                parcelByAddress[id] = parcel
            }
        }
        guard parcelByAddress.count == addressIds.count else { return nil }
        struct Pt { let x: Double; let y: Double }
        func points(_ ring: [[Double]]) -> [Pt] {
            var result = ring.compactMap { $0.count >= 2 ? Pt(x: $0[0] - origin[0], y: $0[1] - origin[1]) : nil }
            if result.count > 1, result.first!.x == result.last!.x, result.first!.y == result.last!.y { result.removeLast() }
            return result
        }
        func cross(_ a: Pt, _ b: Pt, _ p: Pt) -> Double { (b.x-a.x)*(p.y-a.y) - (b.y-a.y)*(p.x-a.x) }
        func signedArea(_ p: [Pt]) -> Double {
            guard p.count >= 3 else { return 0 }
            return p.indices.reduce(0) { $0 + p[$1].x * p[($1+1)%p.count].y - p[($1+1)%p.count].x * p[$1].y } / 2
        }
        func convex(_ p: [Pt]) -> Bool {
            guard p.count >= 3, abs(signedArea(p)) > 1e-16 else { return false }
            var sign = 0
            for i in p.indices {
                let turn = cross(p[i], p[(i+1)%p.count], p[(i+2)%p.count])
                if abs(turn) <= 1e-16 { continue }
                let next = turn > 0 ? 1 : -1
                if sign != 0 && sign != next { return false }
                sign = next
            }
            return sign != 0
        }
        func clip(_ subject: [Pt], _ mask: [Pt]) -> [Pt] {
            var output = subject
            let orientation = signedArea(mask) >= 0 ? 1.0 : -1.0
            for i in mask.indices {
                let a = mask[i], b = mask[(i+1)%mask.count]
                let input = output
                output = []
                guard var previous = input.last else { break }
                for current in input {
                    let previousSide = orientation * cross(a, b, previous)
                    let currentSide = orientation * cross(a, b, current)
                    let currentInside = currentSide >= -1e-18
                    let previousInside = previousSide >= -1e-18
                    if currentInside != previousInside {
                        let denominator = previousSide - currentSide
                        if abs(denominator) > 1e-24 {
                            let t = previousSide / denominator
                            output.append(Pt(x: previous.x + t*(current.x-previous.x), y: previous.y + t*(current.y-previous.y)))
                        }
                    }
                    if currentInside { output.append(current) }
                    previous = current
                }
            }
            return output
        }
        // Ear clipping decomposes an irregular parcel into convex triangles so
        // each part can be intersected with the original building footprint.
        func triangulate(_ polygon: [Pt]) -> [[Pt]]? {
            guard polygon.count >= 3, abs(signedArea(polygon)) > 1e-16 else { return nil }
            let orientation = signedArea(polygon) >= 0 ? 1.0 : -1.0
            var indices = Array(polygon.indices)
            var triangles: [[Pt]] = []
            var attempts = 0
            while indices.count > 3 {
                var found = false
                for position in indices.indices {
                    let a = polygon[indices[(position + indices.count - 1) % indices.count]]
                    let b = polygon[indices[position]]
                    let c = polygon[indices[(position + 1) % indices.count]]
                    guard orientation * cross(a, b, c) > 1e-18 else { continue }
                    let containsOther = indices.enumerated().contains { candidatePosition, index in
                        if candidatePosition == position || candidatePosition == (position + indices.count - 1) % indices.count || candidatePosition == (position + 1) % indices.count { return false }
                        let p = polygon[index]
                        return orientation * cross(a, b, p) >= -1e-18 &&
                            orientation * cross(b, c, p) >= -1e-18 &&
                            orientation * cross(c, a, p) >= -1e-18
                    }
                    if containsOther { continue }
                    triangles.append([a, b, c])
                    indices.remove(at: position)
                    found = true
                    break
                }
                attempts += 1
                if !found || attempts > polygon.count { return nil }
            }
            let last = indices.map { polygon[$0] }
            guard abs(signedArea(last)) > 1e-18 else { return nil }
            triangles.append(last)
            return triangles
        }
        // Remove internal triangle edges before creating the extrusion. Mapbox
        // otherwise rounds and shades every triangle as a separate wall.
        func mergePieces(_ pieces: [[Pt]]) -> [[[Double]]]? {
            struct Node: Hashable {
                let x: Int64
                let y: Int64
                func precedes(_ other: Node) -> Bool { x == other.x ? y < other.y : x < other.x }
            }
            struct Edge: Hashable { let a: Node; let b: Node }
            let scale = 10_000_000_000.0
            func node(_ p: Pt) -> Node { Node(x: Int64((p.x * scale).rounded()), y: Int64((p.y * scale).rounded())) }
            func point(_ n: Node) -> Pt { Pt(x: Double(n.x) / scale, y: Double(n.y) / scale) }
            let normalized: [[Node]] = pieces.map { raw in
                let p = signedArea(raw) < 0 ? Array(raw.reversed()) : raw
                return p.map(node)
            }
            let vertices = Set(normalized.flatMap { $0 })
            var edgeCounts: [Edge: Int] = [:]
            for ring in normalized where ring.count >= 3 {
                for index in ring.indices {
                    let from = ring[index], to = ring[(index + 1) % ring.count]
                    guard from != to else { continue }
                    let a = point(from), b = point(to)
                    let dx = b.x - a.x, dy = b.y - a.y
                    let length2 = dx*dx + dy*dy
                    guard length2 > 0 else { continue }
                    var onEdge: [(Double, Node)] = []
                    for candidate in vertices {
                        let p = point(candidate)
                        let t = ((p.x-a.x)*dx + (p.y-a.y)*dy) / length2
                        if t < -1e-8 || t > 1.00000001 { continue }
                        let distance = abs((p.x-a.x)*dy - (p.y-a.y)*dx) / sqrt(length2)
                        if distance <= 2.5 / scale { onEdge.append((max(0, min(1, t)), candidate)) }
                    }
                    onEdge.sort { $0.0 == $1.0 ? $0.1.precedes($1.1) : $0.0 < $1.0 }
                    for i in 0..<max(0, onEdge.count - 1) {
                        let first = onEdge[i].1, second = onEdge[i+1].1
                        guard first != second else { continue }
                        let forward = first.precedes(second)
                        let edge = forward ? Edge(a: first, b: second) : Edge(a: second, b: first)
                        edgeCounts[edge, default: 0] += forward ? 1 : -1
                    }
                }
            }
            var next: [Node: Node] = [:]
            for (edge, count) in edgeCounts where count != 0 {
                guard abs(count) == 1 else { return nil }
                let from = count > 0 ? edge.a : edge.b
                let to = count > 0 ? edge.b : edge.a
                guard next[from] == nil else { return nil }
                next[from] = to
            }
            guard !next.isEmpty else { return nil }
            var rings: [[[Double]]] = []
            while let start = next.keys.min(by: { $0.precedes($1) }) {
                var current = start
                var ring: [Pt] = []
                repeat {
                    guard let following = next.removeValue(forKey: current), ring.count <= vertices.count else { return nil }
                    ring.append(point(current))
                    current = following
                } while current != start
                guard ring.count >= 3, signedArea(ring) > 1e-16 else { return nil }
                var coords = ring.map { [$0.x + origin[0], $0.y + origin[1]] }
                coords.append(coords[0])
                rings.append(coords)
            }
            return rings
        }
        let footprint = buildingPolygons.map(points)
        let footprintArea = footprint.reduce(0) { $0 + abs(signedArea($1)) }
        guard footprintArea > 1e-16 else { return nil }
        var masks: [[[Pt]]] = []
        var result: [UUID: [[[Double]]]] = [:]
        var totalArea = 0.0
        for id in addressIds {
            guard let parcel = parcelByAddress[id] else { return nil }
            let polygons: [[[[Double]]]]
            if let polygon = parcel.geometry.asPolygon { polygons = [polygon] }
            else if let multi = parcel.geometry.asMultiPolygon { polygons = multi }
            else { return nil }
            guard !polygons.isEmpty, polygons.allSatisfy({ $0.count == 1 }) else { return nil }
            var triangles: [[Pt]] = []
            for polygon in polygons {
                guard let ring = polygon.first else { return nil }
                let mask = points(ring)
                if convex(mask) { triangles.append(mask) }
                else if let parts = triangulate(mask) { triangles.append(contentsOf: parts) }
                else { return nil }
            }
            for existing in masks {
                let overlap = existing.reduce(0.0) { total, first in
                    total + triangles.reduce(0.0) { $0 + abs(signedArea(clip(first, $1))) }
                }
                if overlap > footprintArea * 0.001 { return nil }
            }
            masks.append(triangles)
            var pieces: [[Pt]] = []
            for building in footprint {
                for mask in triangles {
                    let clipped = clip(building, mask)
                    let area = abs(signedArea(clipped))
                    guard clipped.count >= 3, area > 1e-16 else { continue }
                    totalArea += area
                    pieces.append(clipped)
                }
            }
            guard let merged = mergePieces(pieces), !merged.isEmpty else {
                if allowPartialSingleParcel { continue }
                return nil
            }
            result[id] = merged
        }
        if !allowPartialSingleParcel {
            guard totalArea >= footprintArea * 0.98, totalArea <= footprintArea * 1.001 else { return nil }
        }
        return result.isEmpty ? nil : result
    }

    /// Return a point inside the roof portion on this parcel only when the
    /// parcel intersects exactly one footprint. Do not guess between buildings.
    static func parcelRoofPlacement(parcel: ParcelFeature, buildings: [BuildingFeature]) -> (BuildingFeature, CLLocationCoordinate2D)? {
        let parcelRings = polygonRings(from: parcel.geometry)
        let points = parcelRings.flatMap { $0 }.filter { $0.count >= 2 }
        guard let minX = points.map({ $0[0] }).min(), let maxX = points.map({ $0[0] }).max(),
              let minY = points.map({ $0[1] }).min(), let maxY = points.map({ $0[1] }).max() else { return nil }
        let temporaryID = UUID()
        let p = parcel.properties
        let mask = ParcelFeature(id: parcel.id, geometry: parcel.geometry,
            properties: .init(id: p.id, parcelId: p.parcelId, externalId: p.externalId,
                              source: p.source, areaSqm: p.areaSqm, addressId: temporaryID.uuidString))
        var result: (BuildingFeature, CLLocationCoordinate2D)?
        for building in buildings {
            let rings = polygonRings(from: building.geometry)
            let vertices = rings.flatMap { $0 }.filter { $0.count >= 2 }
            guard let bx0 = vertices.map({ $0[0] }).min(), let bx1 = vertices.map({ $0[0] }).max(),
                  let by0 = vertices.map({ $0[1] }).min(), let by1 = vertices.map({ $0[1] }).max(),
                  bx1 > minX, bx0 < maxX, by1 > minY, by0 < maxY,
                  let segments = parcelAlignedTownhomeSegments(buildingPolygons: rings, addressIds: [temporaryID],
                    parcels: [mask], allowPartialSingleParcel: true)?[temporaryID],
                  let center = centroidCoordinate(for: segments),
                  CampaignMapEditPlanner.contains(parcel.geometry, center) else { continue }
            if result != nil { return nil }
            result = (building, center)
        }
        return result
    }

    private nonisolated static func slicedPolygons(
        polygons: [[[Double]]],
        startFraction: Double,
        endFraction: Double
    ) -> [[[Double]]]? {
        guard !polygons.isEmpty, endFraction > startFraction else { return nil }
        guard let axis = townhomeSliceAxis(for: polygons) else { return nil }
        let projectedPolygons = projectedPolygons(for: polygons, axis: axis)
        guard !projectedPolygons.isEmpty else { return nil }
        let rotatedPolygons = projectedPolygons.map { polygon in
            polygon.map { point in
                RotatedPoint(
                    u: point.x * cos(axis.angle) + point.y * sin(axis.angle),
                    v: -point.x * sin(axis.angle) + point.y * cos(axis.angle)
                )
            }
        }

        let sliceStart = axis.minU + (axis.maxU - axis.minU) * startFraction
        let sliceEnd = axis.minU + (axis.maxU - axis.minU) * endFraction

        let clippedPolygons: [[[Double]]] = rotatedPolygons.compactMap { polygon in
            let clipped = clipPolygon(polygon, minU: sliceStart, maxU: sliceEnd)
            guard clipped.count >= 3 else { return nil }

            var ring: [[Double]] = clipped.map { point in
                let x = point.u * cos(axis.angle) - point.v * sin(axis.angle)
                let y = point.u * sin(axis.angle) + point.v * cos(axis.angle)
                let lon = axis.center.lon + (x / axis.metersPerLon)
                let lat = axis.center.lat + (y / axis.metersPerLat)
                return [lon, lat]
            }
            guard ring.count >= 3 else { return nil }
            ring.append(ring[0])
            return ring
        }

        return clippedPolygons.isEmpty ? nil : clippedPolygons
    }

    private nonisolated static func townhomeDividerLineStrings(
        polygons: [[[Double]]],
        unitCount: Int
    ) -> [[[Double]]] {
        guard unitCount > 1, !polygons.isEmpty else { return [] }
        guard let axis = townhomeSliceAxis(for: polygons) else { return [] }
        let projectedPolygons = projectedPolygons(for: polygons, axis: axis)
        guard !projectedPolygons.isEmpty else { return [] }
        let rotatedPolygons = projectedPolygons.map { polygon in
            polygon.map { point in
                RotatedPoint(
                    u: point.x * cos(axis.angle) + point.y * sin(axis.angle),
                    v: -point.x * sin(axis.angle) + point.y * cos(axis.angle)
                )
            }
        }

        func coordinate(from point: RotatedPoint) -> [Double] {
            let x = point.u * cos(axis.angle) - point.v * sin(axis.angle)
            let y = point.u * sin(axis.angle) + point.v * cos(axis.angle)
            return [
                axis.center.lon + (x / axis.metersPerLon),
                axis.center.lat + (y / axis.metersPerLat)
            ]
        }

        var lines: [[[Double]]] = []
        let epsilon = 0.000001
        for divider in 1..<unitCount {
            let boundaryU = axis.minU + (axis.maxU - axis.minU) * (Double(divider) / Double(unitCount))
            for polygon in rotatedPolygons {
                guard polygon.count >= 3 else { continue }
                var intersections: [RotatedPoint] = []

                for index in polygon.indices {
                    let current = polygon[index]
                    let next = polygon[(index + 1) % polygon.count]
                    let currentDelta = current.u - boundaryU
                    let nextDelta = next.u - boundaryU
                    if abs(currentDelta) < epsilon && abs(nextDelta) < epsilon {
                        continue
                    }
                    guard (currentDelta <= epsilon && nextDelta >= -epsilon)
                            || (nextDelta <= epsilon && currentDelta >= -epsilon) else {
                        continue
                    }
                    let deltaU = next.u - current.u
                    guard abs(deltaU) > epsilon else { continue }
                    let t = (boundaryU - current.u) / deltaU
                    guard t >= -epsilon, t <= 1 + epsilon else { continue }
                    intersections.append(
                        RotatedPoint(
                            u: boundaryU,
                            v: current.v + (next.v - current.v) * t
                        )
                    )
                }

                intersections.sort { $0.v < $1.v }
                intersections = intersections.reduce(into: []) { result, point in
                    if let last = result.last, abs(last.v - point.v) < 0.01 {
                        return
                    }
                    result.append(point)
                }

                var index = 0
                while index + 1 < intersections.count {
                    let start = intersections[index]
                    let end = intersections[index + 1]
                    if abs(end.v - start.v) > 0.05 {
                        lines.append([coordinate(from: start), coordinate(from: end)])
                    }
                    index += 2
                }
            }
        }
        return lines
    }

    private nonisolated static func townhomeSliceAxis(for polygons: [[[Double]]]) -> TownhomeSliceAxis? {
        let center = projectedCenter(for: polygons)
        let metersPerLat = 111_320.0
        let metersPerLon = max(cos(center.lat * .pi / 180.0) * metersPerLat, 0.0001)

        let projectedPolygons: [[ProjectedPoint]] = polygons.compactMap { polygon in
            let openRing = polygon.dropLast()
            guard openRing.count >= 3 else { return nil }
            return openRing.map { point in
                ProjectedPoint(
                    x: (point[0] - center.lon) * metersPerLon,
                    y: (point[1] - center.lat) * metersPerLat
                )
            }
        }
        let allPoints = projectedPolygons.flatMap { $0 }
        guard allPoints.count >= 3 else { return nil }

        let angle = principalAxisAngle(for: allPoints)
        let rotatedUValues = allPoints.map { point in
            point.x * cos(angle) + point.y * sin(angle)
        }
        guard let minU = rotatedUValues.min(),
              let maxU = rotatedUValues.max(),
              maxU - minU > 0.01 else {
            return nil
        }

        return TownhomeSliceAxis(
            center: center,
            metersPerLat: metersPerLat,
            metersPerLon: metersPerLon,
            angle: angle,
            minU: minU,
            maxU: maxU
        )
    }

    private nonisolated static func projectedPolygons(
        for polygons: [[[Double]]],
        axis: TownhomeSliceAxis
    ) -> [[ProjectedPoint]] {
        polygons.compactMap { polygon in
            let openRing = polygon.dropLast()
            guard openRing.count >= 3 else { return nil }
            return openRing.map { point in
                ProjectedPoint(
                    x: (point[0] - axis.center.lon) * axis.metersPerLon,
                    y: (point[1] - axis.center.lat) * axis.metersPerLat
                )
            }
        }
    }

    private static func dividerStripRing(from line: [[Double]], widthMeters: Double) -> [[Double]]? {
        guard line.count >= 2, widthMeters > 0 else { return nil }
        guard let start = line.first, let end = line.last, start.count >= 2, end.count >= 2 else {
            return nil
        }

        let startLon = start[0]
        let startLat = start[1]
        let endLon = end[0]
        let endLat = end[1]
        let midpointLat = (startLat + endLat) / 2.0
        let metersPerDegreeLat = 111_320.0
        let metersPerDegreeLon = max(cos(midpointLat * .pi / 180.0) * metersPerDegreeLat, 1.0)
        let dxMeters = (endLon - startLon) * metersPerDegreeLon
        let dyMeters = (endLat - startLat) * metersPerDegreeLat
        let lengthMeters = hypot(dxMeters, dyMeters)
        guard lengthMeters.isFinite, lengthMeters > 0.05 else { return nil }

        let halfWidth = widthMeters / 2.0
        let normalXMeters = (-dyMeters / lengthMeters) * halfWidth
        let normalYMeters = (dxMeters / lengthMeters) * halfWidth
        let deltaLon = normalXMeters / metersPerDegreeLon
        let deltaLat = normalYMeters / metersPerDegreeLat

        return [
            [startLon + deltaLon, startLat + deltaLat],
            [endLon + deltaLon, endLat + deltaLat],
            [endLon - deltaLon, endLat - deltaLat],
            [startLon - deltaLon, startLat - deltaLat],
            [startLon + deltaLon, startLat + deltaLat]
        ]
    }

    private static func insetPolygonRing(_ ring: [[Double]], insetMeters: Double) -> [[Double]]? {
        guard ring.count >= 4, insetMeters > 0 else { return nil }

        let openRing = ring.first == ring.last ? Array(ring.dropLast()) : ring
        guard openRing.count >= 3 else { return nil }

        let center = projectedCenter(for: [ring])
        let metersPerLat = 111_320.0
        let metersPerLon = max(cos(center.lat * .pi / 180.0) * metersPerLat, 0.0001)
        let projectedPoints = openRing.map { point in
            ProjectedPoint(
                x: (point[0] - center.lon) * metersPerLon,
                y: (point[1] - center.lat) * metersPerLat
            )
        }

        let centroidX = projectedPoints.map(\.x).reduce(0, +) / Double(projectedPoints.count)
        let centroidY = projectedPoints.map(\.y).reduce(0, +) / Double(projectedPoints.count)

        var insetRing: [[Double]] = []
        insetRing.reserveCapacity(openRing.count + 1)

        for point in projectedPoints {
            let dx = centroidX - point.x
            let dy = centroidY - point.y
            let distance = hypot(dx, dy)
            guard distance.isFinite, distance > 0.001 else { return nil }

            let offset = min(insetMeters, distance * 0.35)
            let unitX = dx / distance
            let unitY = dy / distance
            let insetX = point.x + unitX * offset
            let insetY = point.y + unitY * offset
            insetRing.append([
                center.lon + insetX / metersPerLon,
                center.lat + insetY / metersPerLat
            ])
        }

        guard insetRing.count >= 3 else { return nil }
        insetRing.append(insetRing[0])
        return insetRing
    }

    /// Compute in local coordinates to avoid catastrophic cancellation on small roofs.
    /// Rings are exterior components (not holes), matching the townhome slice contract.
    nonisolated static func centroidCoordinate(for polygons: [[[Double]]]) -> CLLocationCoordinate2D? {
        let rings = polygons.compactMap { polygon -> [[Double]]? in
            let ring = polygon.first == polygon.last ? Array(polygon.dropLast()) : polygon
            guard ring.count >= 3,
                  ring.allSatisfy({ $0.count >= 2 && $0[0].isFinite && $0[1].isFinite }) else { return nil }
            return ring
        }
        guard let origin = rings.first?.first else { return nil }
        var weightedLongitude = 0.0
        var weightedLatitude = 0.0
        var totalWeight = 0.0

        for ring in rings {
            var doubleArea = 0.0
            var longitudeMoment = 0.0
            var latitudeMoment = 0.0
            for index in ring.indices {
                let current = ring[index]
                let next = ring[(index + 1) % ring.count]
                let x = current[0] - origin[0]
                let y = current[1] - origin[1]
                let nextX = next[0] - origin[0]
                let nextY = next[1] - origin[1]
                let cross = x * nextY - nextX * y
                doubleArea += cross
                longitudeMoment += (x + nextX) * cross
                latitudeMoment += (y + nextY) * cross
            }
            guard abs(doubleArea) > 1e-18 else { continue }
            let weight = abs(doubleArea)
            weightedLongitude += longitudeMoment / (3 * doubleArea) * weight
            weightedLatitude += latitudeMoment / (3 * doubleArea) * weight
            totalWeight += weight
        }

        if totalWeight > 0 {
            let longitude = origin[0] + weightedLongitude / totalWeight
            let latitude = origin[1] + weightedLatitude / totalWeight
            if rings.contains(where: { pointInPolygon(longitude: longitude, latitude: latitude, ring: $0) }) {
                return CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
            }
        }

        // Concave or disconnected roofs can have an exterior centroid. Choose the
        // midpoint of the widest interior scanline interval, never an arbitrary vertex.
        var bestCoordinate: CLLocationCoordinate2D?
        var bestWidth = 0.0
        for ring in rings {
            let latitudes = Array(Set(ring.map { $0[1] })).sorted()
            for (lower, upper) in zip(latitudes, latitudes.dropFirst()) {
                let latitude = lower + (upper - lower) / 2
                var intersections: [Double] = []
                for index in ring.indices {
                    let current = ring[index]
                    let next = ring[(index + 1) % ring.count]
                    guard (current[1] > latitude) != (next[1] > latitude) else { continue }
                    intersections.append(current[0] + (latitude - current[1])
                        * (next[0] - current[0]) / (next[1] - current[1]))
                }
                intersections.sort()
                for index in stride(from: 0, to: intersections.count - 1, by: 2) {
                    let width = intersections[index + 1] - intersections[index]
                    let longitude = intersections[index] + width / 2
                    guard width > bestWidth,
                          pointInPolygon(longitude: longitude, latitude: latitude, ring: ring) else { continue }
                    bestWidth = width
                    bestCoordinate = CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
                }
            }
        }
        return bestCoordinate
    }

    private nonisolated static func projectedCenter(for polygons: [[[Double]]]) -> (lon: Double, lat: Double) {
        let points = polygons.flatMap { $0 }
        let lon = points.map { $0[0] }.reduce(0, +) / Double(max(points.count, 1))
        let lat = points.map { $0[1] }.reduce(0, +) / Double(max(points.count, 1))
        return (lon, lat)
    }

    private nonisolated static func principalAxisAngle(for points: [ProjectedPoint]) -> Double {
        let meanX = points.map(\.x).reduce(0, +) / Double(points.count)
        let meanY = points.map(\.y).reduce(0, +) / Double(points.count)

        var sxx = 0.0
        var syy = 0.0
        var sxy = 0.0
        for point in points {
            let dx = point.x - meanX
            let dy = point.y - meanY
            sxx += dx * dx
            syy += dy * dy
            sxy += dx * dy
        }

        return 0.5 * atan2(2 * sxy, sxx - syy)
    }

    private nonisolated static func clipPolygon(_ polygon: [RotatedPoint], minU: Double, maxU: Double) -> [RotatedPoint] {
        let afterMin = clipAgainstBoundary(
            polygon,
            isInside: { $0.u >= minU },
            intersection: { previous, current in
                intersect(previous: previous, current: current, boundaryU: minU)
            }
        )
        return clipAgainstBoundary(
            afterMin,
            isInside: { $0.u <= maxU },
            intersection: { previous, current in
                intersect(previous: previous, current: current, boundaryU: maxU)
            }
        )
    }

    private nonisolated static func clipAgainstBoundary(
        _ polygon: [RotatedPoint],
        isInside: (RotatedPoint) -> Bool,
        intersection: (RotatedPoint, RotatedPoint) -> RotatedPoint
    ) -> [RotatedPoint] {
        guard !polygon.isEmpty else { return [] }

        var output: [RotatedPoint] = []
        var previous = polygon[polygon.count - 1]

        for current in polygon {
            let previousInside = isInside(previous)
            let currentInside = isInside(current)

            if currentInside {
                if !previousInside {
                    output.append(intersection(previous, current))
                }
                output.append(current)
            } else if previousInside {
                output.append(intersection(previous, current))
            }

            previous = current
        }

        return removeAdjacentDuplicatePoints(output)
    }

    private nonisolated static func intersect(previous: RotatedPoint, current: RotatedPoint, boundaryU: Double) -> RotatedPoint {
        let deltaU = current.u - previous.u
        guard abs(deltaU) > 0.000001 else {
            return RotatedPoint(u: boundaryU, v: current.v)
        }

        let t = (boundaryU - previous.u) / deltaU
        return RotatedPoint(
            u: boundaryU,
            v: previous.v + (current.v - previous.v) * t
        )
    }

    private nonisolated static func removeAdjacentDuplicatePoints(_ points: [RotatedPoint]) -> [RotatedPoint] {
        var cleaned: [RotatedPoint] = []
        for point in points {
            if let last = cleaned.last,
               abs(last.u - point.u) < 0.000001,
               abs(last.v - point.v) < 0.000001 {
                continue
            }
            cleaned.append(point)
        }
        return cleaned
    }
    
    // MARK: - Address Tap Result
    
    /// Result of tapping the addresses layer. Decodes from feature properties.
    struct AddressTapResult: Decodable {
        let addressId: UUID
        let formatted: String
        let gersId: String?
        let buildingGersId: String?
        let houseNumber: String?
        let streetName: String?
        let source: String?
        let parcelId: String?
        let campaignParcelId: String?
        let hasParcelLink: Bool?
        
        init(
            addressId: UUID,
            formatted: String,
            gersId: String?,
            buildingGersId: String?,
            houseNumber: String?,
            streetName: String?,
            source: String?,
            parcelId: String? = nil,
            campaignParcelId: String? = nil,
            hasParcelLink: Bool? = nil
        ) {
            let sanitizedHouseNumber = Self.sanitizedHouseNumber(houseNumber)
            let sanitizedStreetName = Self.sanitizedStreetName(
                streetName,
                formatted: formatted,
                houseNumber: sanitizedHouseNumber
            )
            self.addressId = addressId
            self.formatted = Self.sanitizedFormatted(
                formatted,
                houseNumber: sanitizedHouseNumber,
                streetName: sanitizedStreetName
            )
            self.gersId = gersId
            self.buildingGersId = buildingGersId
            self.houseNumber = sanitizedHouseNumber
            self.streetName = sanitizedStreetName
            self.source = source
            self.parcelId = parcelId
            self.campaignParcelId = campaignParcelId
            self.hasParcelLink = hasParcelLink
        }

        private static func trimmed(_ value: String?) -> String? {
            let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            return trimmed.isEmpty ? nil : trimmed
        }

        private static func isStreetOnlyOrdinalLabel(_ value: String?) -> Bool {
            guard let trimmed = trimmed(value) else { return false }
            return trimmed.range(of: #"^\d+(?:st|nd|rd|th)$"#, options: [.regularExpression, .caseInsensitive]) != nil
        }

        private static func sanitizedHouseNumber(_ value: String?) -> String? {
            guard let trimmed = trimmed(value), !isStreetOnlyOrdinalLabel(trimmed) else { return nil }
            return trimmed
        }

        private static func sanitizedStreetName(
            _ value: String?,
            formatted: String,
            houseNumber: String?
        ) -> String? {
            guard let trimmed = trimmed(value) else { return nil }
            if houseNumber == nil,
               isStreetOnlyOrdinalLabel(trimmed),
               (formatted.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isStreetOnlyOrdinalLabel(formatted)) {
                return nil
            }
            return trimmed
        }

        private static func sanitizedFormatted(
            _ value: String,
            houseNumber: String?,
            streetName: String?
        ) -> String {
            let trimmedFormatted = value.trimmingCharacters(in: .whitespacesAndNewlines)
            let combined = [houseNumber, streetName]
                .compactMap { Self.trimmed($0) }
                .joined(separator: " ")
                .trimmingCharacters(in: .whitespacesAndNewlines)

            if isStreetOnlyOrdinalLabel(trimmedFormatted) {
                return combined.isEmpty ? "Address" : combined
            }
            if !trimmedFormatted.isEmpty {
                return trimmedFormatted
            }
            return combined.isEmpty ? "Address" : combined
        }
        
        enum CodingKeys: String, CodingKey {
            case addressId = "id"
            case addressIdAlt = "address_id"
            case formatted
            case gersId = "gers_id"
            case buildingGersId = "building_gers_id"
            case houseNumber = "house_number"
            case streetName = "street_name"
            case source
            case parcelId = "parcel_id"
            case campaignParcelId = "campaign_parcel_id"
            case hasParcelLink = "has_parcel_link"
        }
        
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            let idFromId = try c.decodeIfPresent(String.self, forKey: .addressId)
            let idFromAddressId = try c.decodeIfPresent(String.self, forKey: .addressIdAlt)
            let idString = idFromId ?? idFromAddressId ?? ""
            guard let uuid = UUID(uuidString: idString) else {
                throw DecodingError.dataCorruptedError(forKey: .addressId, in: c, debugDescription: "Invalid UUID string: \(idString)")
            }
            addressId = uuid
            let decodedFormatted = try c.decodeIfPresent(String.self, forKey: .formatted) ?? ""
            gersId = try c.decodeIfPresent(String.self, forKey: .gersId)
            buildingGersId = try c.decodeIfPresent(String.self, forKey: .buildingGersId)
            let decodedHouseNumber = try c.decodeIfPresent(String.self, forKey: .houseNumber)
            houseNumber = Self.sanitizedHouseNumber(decodedHouseNumber)
            let decodedStreetName = try c.decodeIfPresent(String.self, forKey: .streetName)
            streetName = Self.sanitizedStreetName(
                decodedStreetName,
                formatted: decodedFormatted,
                houseNumber: houseNumber
            )
            formatted = Self.sanitizedFormatted(
                decodedFormatted,
                houseNumber: houseNumber,
                streetName: streetName
            )
            source = try c.decodeIfPresent(String.self, forKey: .source)
            parcelId = try c.decodeIfPresent(String.self, forKey: .parcelId)
            campaignParcelId = try c.decodeIfPresent(String.self, forKey: .campaignParcelId)
            hasParcelLink = try c.decodeIfPresent(Bool.self, forKey: .hasParcelLink)
        }
    }

    struct ParcelLinkedAddressTapResult {
        let addressIds: [UUID]
        let preferredAddress: AddressTapResult?
        let parcelFeatureIds: [String]
    }
    
    // MARK: - Click Handling
    
    /// Unwrap Turf JSONValue properties to [String: Any] so SafeJSON/JSONDecoder get real types (not description strings).
    private func unwrapTurfProperties(_ properties: [String: JSONValue?]) -> [String: Any] {
        var result: [String: Any] = [:]
        for (key, val) in properties {
            if let j = val {
                result[key] = unwrapTurfValue(j)
            } else {
                result[key] = NSNull()
            }
        }
        return result
    }
    
    private func unwrapTurfValue(_ value: JSONValue) -> Any {
        switch value {
        case .string(let s): return s
        case .number(let n): return n
        case .boolean(let b): return b
        case .object(let o): return unwrapTurfProperties(o)
        case .array(let a): return a.map { elem in elem.map { unwrapTurfValue($0) } ?? NSNull() }
        @unknown default: return NSNull()
        }
    }

    private func normalizedStringProperty(_ value: Any?) -> String? {
        if let string = value as? String {
            let trimmed = string.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? nil : trimmed
        }
        if let number = value as? NSNumber {
            let string = number.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
            return string.isEmpty ? nil : string
        }
        if let int = value as? Int {
            return String(int)
        }
        if let double = value as? Double, double.isFinite {
            let rounded = double.rounded()
            return abs(double - rounded) < .ulpOfOne ? String(Int64(rounded)) : String(double)
        }
        return nil
    }

    private func firstNonEmptyProperty(in properties: [String: Any], keys: [String]) -> String? {
        keys.compactMap { normalizedStringProperty(properties[$0]) }.first
    }

    private func normalizeAddressPropertyAliases(_ properties: inout [String: Any]) {
        if normalizedStringProperty(properties["house_number"]) == nil,
           let houseNumber = firstNonEmptyProperty(
            in: properties,
            keys: [
                "house_number_label", "houseNumber", "street_number", "street_no",
                "address_number", "number_first", "NUMBER_FIRST", "number",
                "addr:housenumber"
            ]
           ) {
            properties["house_number"] = houseNumber
        }

        if normalizedStringProperty(properties["street_name"]) == nil,
           let streetName = firstNonEmptyProperty(
            in: properties,
            keys: [
                "streetName", "primary_street_name", "street", "road_name", "road",
                "STREET_NAME", "addr:street"
            ]
           ) {
            let streetType = firstNonEmptyProperty(
                in: properties,
                keys: ["street_type", "street_type_code", "STREET_TYPE", "STREET_TYPE_CODE"]
            )
            if let streetType,
               !streetName.uppercased().hasSuffix(" \(streetType.uppercased())") {
                properties["street_name"] = "\(streetName) \(streetType)"
            } else {
                properties["street_name"] = streetName
            }
        }

        if normalizedStringProperty(properties["formatted"]) == nil,
           let formatted = firstNonEmptyProperty(
            in: properties,
            keys: ["address_text", "formatted_address", "full_address", "display_address", "label", "address"]
           ) {
            properties["formatted"] = formatted
        }

        if normalizedStringProperty(properties["address_text"]) == nil,
           let addressText = firstNonEmptyProperty(
            in: properties,
            keys: ["formatted", "formatted_address", "full_address", "display_address", "label", "address"]
           ) {
            properties["address_text"] = addressText
        }
    }
    
    /// Result of tapping either the buildings or addresses layer
    enum BuildingOrAddressTapResult {
        case building(BuildingProperties)
        case address(AddressTapResult)
    }

    func flyerProximityAddress(at coordinate: CLLocationCoordinate2D, searchMeters: Double) async -> FlyerAddress? {
        guard let mapView = mapView else { return nil }
        let point = mapView.mapboxMap.point(for: coordinate)
        let pixelRadius = flyerProximityPixelRadius(
            searchMeters: searchMeters,
            coordinate: coordinate,
            mapView: mapView
        )
        let searchBox = CGRect(
            x: point.x - pixelRadius,
            y: point.y - pixelRadius,
            width: pixelRadius * 2,
            height: pixelRadius * 2
        )

        if let address = await queryFlyerAddress(
            in: searchBox,
            layerIds: [
                VectorTileDiamondGeometryProvider.selectedAddressCircleLayerId,
                VectorTileDiamondGeometryProvider.addressOverviewLayerId,
                VectorTileDiamondGeometryProvider.addressCircleLayerId,
                Self.manualPinBaseLayerId,
                Self.manualPinLayerId,
                Self.addressHouseIconLayerId,
                Self.selectedAddressesLayerId,
                Self.addressesLayerId
            ],
            fallbackCoordinate: coordinate,
            preferFallbackCoordinate: false,
            allowRootAddressFallback: true,
            includeFeatureIdAsAddress: true
        ) {
            return address
        }

        if let buildingAddress = await queryFlyerAddress(
            in: searchBox,
            layerIds: [
                VectorTileDiamondGeometryProvider.buildingFillLayerId,
                Self.buildingsLayerId
            ],
            fallbackCoordinate: coordinate,
            preferFallbackCoordinate: false,
            allowRootAddressFallback: false,
            includeFeatureIdAsAddress: false
        ) {
            return buildingAddress
        }

        return await queryFlyerAddress(
            at: point,
            layerIds: [
                VectorTileDiamondGeometryProvider.parcelFillLayerId,
                Self.parcelsFillLayerId
            ],
            fallbackCoordinate: coordinate,
            preferFallbackCoordinate: true,
            allowRootAddressFallback: false,
            includeFeatureIdAsAddress: false
        )
    }

    private func queryFlyerAddress(
        at point: CGPoint,
        layerIds: [String],
        fallbackCoordinate: CLLocationCoordinate2D,
        preferFallbackCoordinate: Bool,
        allowRootAddressFallback: Bool,
        includeFeatureIdAsAddress: Bool
    ) async -> FlyerAddress? {
        guard let mapView = mapView else { return nil }
        let availableLayerIds = availableRenderedLayerIds(from: layerIds)
        guard !availableLayerIds.isEmpty else { return nil }

        return await withCheckedContinuation { continuation in
            mapView.mapboxMap.queryRenderedFeatures(
                with: point,
                options: RenderedQueryOptions(layerIds: availableLayerIds, filter: nil)
            ) { [weak self] result in
                guard let self else {
                    continuation.resume(returning: nil)
                    return
                }
                continuation.resume(
                    returning: self.firstFlyerAddress(
                        from: result,
                        fallbackCoordinate: fallbackCoordinate,
                        preferFallbackCoordinate: preferFallbackCoordinate,
                        allowRootAddressFallback: allowRootAddressFallback,
                        includeFeatureIdAsAddress: includeFeatureIdAsAddress
                    )
                )
            }
        }
    }

    private func queryFlyerAddress(
        in box: CGRect,
        layerIds: [String],
        fallbackCoordinate: CLLocationCoordinate2D,
        preferFallbackCoordinate: Bool,
        allowRootAddressFallback: Bool,
        includeFeatureIdAsAddress: Bool
    ) async -> FlyerAddress? {
        guard let mapView = mapView else { return nil }
        let availableLayerIds = availableRenderedLayerIds(from: layerIds)
        guard !availableLayerIds.isEmpty else { return nil }

        return await withCheckedContinuation { continuation in
            mapView.mapboxMap.queryRenderedFeatures(
                with: box,
                options: RenderedQueryOptions(layerIds: availableLayerIds, filter: nil)
            ) { [weak self] result in
                guard let self else {
                    continuation.resume(returning: nil)
                    return
                }
                continuation.resume(
                    returning: self.firstFlyerAddress(
                        from: result,
                        fallbackCoordinate: fallbackCoordinate,
                        preferFallbackCoordinate: preferFallbackCoordinate,
                        allowRootAddressFallback: allowRootAddressFallback,
                        includeFeatureIdAsAddress: includeFeatureIdAsAddress
                    )
                )
            }
        }
    }

    private func firstFlyerAddress(
        from result: Result<[QueriedRenderedFeature], Error>,
        fallbackCoordinate: CLLocationCoordinate2D,
        preferFallbackCoordinate: Bool,
        allowRootAddressFallback: Bool,
        includeFeatureIdAsAddress: Bool
    ) -> FlyerAddress? {
        guard case .success(let features) = result else { return nil }
        let origin = CLLocation(latitude: fallbackCoordinate.latitude, longitude: fallbackCoordinate.longitude)
        var nearest: FlyerAddress?
        var nearestDistance = CLLocationDistance.infinity
        for renderedFeature in features {
            if let address = flyerAddress(
                from: renderedFeature.queriedFeature.feature,
                fallbackCoordinate: fallbackCoordinate,
                preferFallbackCoordinate: preferFallbackCoordinate,
                allowRootAddressFallback: allowRootAddressFallback,
                includeFeatureIdAsAddress: includeFeatureIdAsAddress
            ) {
                let distance = CLLocation(latitude: address.coordinate.latitude, longitude: address.coordinate.longitude)
                    .distance(from: origin)
                if distance < nearestDistance {
                    nearest = address
                    nearestDistance = distance
                }
            }
        }
        return nearest
    }

    private func flyerAddress(
        from feature: Feature,
        fallbackCoordinate: CLLocationCoordinate2D,
        preferFallbackCoordinate: Bool,
        allowRootAddressFallback: Bool,
        includeFeatureIdAsAddress: Bool
    ) -> FlyerAddress? {
        var converted = feature.properties.map(unwrapTurfProperties) ?? [:]
        if let rootId = rootFeatureId(from: feature), !rootId.isEmpty {
            converted["id"] = converted["id"] ?? rootId
            if allowRootAddressFallback {
                converted["address_id"] = converted["address_id"] ?? rootId
            }
        }
        var identityKeys = [
            "address_id",
            "campaign_address_id",
            "campaignAddressId"
        ]
        if includeFeatureIdAsAddress {
            identityKeys.append("id")
        }
        guard let addressId = firstUUIDString(in: converted, keys: identityKeys),
              let uuid = UUID(uuidString: addressId) else {
            return nil
        }

        let coordinate = preferFallbackCoordinate
            ? fallbackCoordinate
            : (mapFeatureGeometry(from: feature).flatMap(CampaignTargetResolver.coordinate(for:)) ?? fallbackCoordinate)
        return FlyerAddress(
            id: uuid,
            formatted: flyerAddressLabel(from: converted),
            coordinate: coordinate
        )
    }

    private func availableRenderedLayerIds(from layerIds: [String]) -> [String] {
        guard let mapView = mapView else { return [] }
        let existing = Set(mapView.mapboxMap.allLayerIdentifiers.map(\.id))
        return layerIds.filter { existing.contains($0) }
    }

    private func flyerProximityPixelRadius(
        searchMeters: Double,
        coordinate: CLLocationCoordinate2D,
        mapView: MapView
    ) -> CGFloat {
        let clampedMeters = min(30, max(8, searchMeters))
        let latitudeDelta = clampedMeters / 111_320.0
        let nearby = CLLocationCoordinate2D(
            latitude: coordinate.latitude + latitudeDelta,
            longitude: coordinate.longitude
        )
        let originPoint = mapView.mapboxMap.point(for: coordinate)
        let nearbyPoint = mapView.mapboxMap.point(for: nearby)
        let radius = hypot(originPoint.x - nearbyPoint.x, originPoint.y - nearbyPoint.y)
        guard radius.isFinite, radius > 0 else { return 24 }
        return min(56, max(12, radius))
    }

    private func firstUUIDString(in properties: [String: Any], keys: [String]) -> String? {
        for key in keys {
            if let uuid = uuidString(from: properties[key]) {
                return uuid
            }
        }
        return nil
    }

    private func uuidString(from value: Any?) -> String? {
        if let string = value as? String, let uuid = UUID(uuidString: string.trimmingCharacters(in: .whitespacesAndNewlines)) {
            return uuid.uuidString.lowercased()
        }
        if let values = value as? [Any] {
            for nested in values {
                if let uuid = uuidString(from: nested) {
                    return uuid
                }
            }
        }
        return nil
    }

    private func uuidStrings(from value: Any?) -> [String] {
        if let string = value as? String {
            let trimmed = string.trimmingCharacters(in: .whitespacesAndNewlines)
            if let uuid = UUID(uuidString: trimmed) {
                return [uuid.uuidString.lowercased()]
            }
            return trimmed
                .split { $0 == "," || $0 == " " || $0 == ";" }
                .compactMap { UUID(uuidString: String($0))?.uuidString.lowercased() }
        }
        if let values = value as? [Any] {
            var seen: Set<String> = []
            var uuids: [String] = []
            for nested in values {
                for uuid in uuidStrings(from: nested) where !seen.contains(uuid) {
                    seen.insert(uuid)
                    uuids.append(uuid)
                }
            }
            return uuids
        }
        return []
    }

    private func flyerAddressLabel(from properties: [String: Any]) -> String {
        let rawHouse = firstNonEmptyProperty(
            in: properties,
            keys: [
                "house_number_label", "house_number", "houseNumber", "street_number",
                "street_no", "address_number", "number_first", "NUMBER_FIRST", "number",
                "addr:housenumber"
            ]
        )
        let rawStreet = firstNonEmptyProperty(
            in: properties,
            keys: [
                "street_name", "streetName", "primary_street_name", "street", "road_name",
                "road", "STREET_NAME", "addr:street"
            ]
        )
        let rawStreetType = firstNonEmptyProperty(
            in: properties,
            keys: ["street_type", "street_type_code", "STREET_TYPE", "STREET_TYPE_CODE"]
        )
        let rawStreetWithType: String? = {
            guard let rawStreet else { return nil }
            guard let rawStreetType,
                  !rawStreet.uppercased().hasSuffix(" \(rawStreetType.uppercased())") else {
                return rawStreet
            }
            return "\(rawStreet) \(rawStreetType)"
        }()
        let house = rawHouse.flatMap { Self.isStreetOnlyOrdinalAddressLabel($0) ? nil : $0 }
        let formattedOrdinalOnly = ["formatted", "address_text", "full_address", "label"]
            .compactMap { normalizedStringProperty(properties[$0]) }
            .first
            .map(Self.isStreetOnlyOrdinalAddressLabel) ?? false
        let street = (house == nil && formattedOrdinalOnly && Self.isStreetOnlyOrdinalAddressLabel(rawStreet))
            ? nil
            : rawStreetWithType
        let combined = "\(house ?? "") \(street ?? "")".trimmingCharacters(in: .whitespacesAndNewlines)

        for key in ["formatted", "address_text", "full_address", "label"] {
            if let trimmed = normalizedStringProperty(properties[key]) {
                if Self.isStreetOnlyOrdinalAddressLabel(trimmed) {
                    return combined.isEmpty ? "Address" : combined
                }
                if !combined.isEmpty,
                   street?.isEmpty == false,
                   (trimmed.caseInsensitiveCompare(house ?? "") == .orderedSame
                    || trimmed.range(of: "[A-Za-z]", options: .regularExpression) == nil) {
                    return combined
                }
                return trimmed
            }
        }

        return combined.isEmpty ? "Address" : combined
    }

    /// Get building or address at tap location. Query direct address layers first, then buildings,
    /// then parcel fallback only when the parcel has explicit address metadata.
    func getBuildingOrAddressAt(point: CGPoint, completion: @escaping (BuildingOrAddressTapResult?) -> Void) {
        queryAddressHitbox(at: point, mode: .broad) { [weak self] address in
            guard let self else { return }
            if let address {
                completion(.address(address))
                return
            }

            self.queryBuildingTap(at: point) { [weak self] building in
                guard let self else { return }
                if let building {
                    completion(.building(building))
                    return
                }

                self.queryParcelAddressFallback(at: point) { address in
                    if let address {
                        completion(.address(address))
                    } else {
                        completion(nil)
                    }
                }
            }
        }
    }

    /// Samples a small grid of points across the visible viewport to see whether any building extrusions have painted.
    func hasRenderedBuildings(completion: @escaping (Bool) -> Void) {
        guard let mapView = mapView else {
            DispatchQueue.main.async { completion(false) }
            return
        }

        let size = mapView.bounds.size
        guard size.width > 0, size.height > 0 else {
            DispatchQueue.main.async { completion(false) }
            return
        }

        let layerIds = availableRenderedLayerIds(from: [
            VectorTileDiamondGeometryProvider.buildingFillLayerId,
            Self.buildingsLayerId, Self.townhomeOverlayLayerId
        ])
        guard !layerIds.isEmpty else { completion(false); return }
        // Sampling twenty isolated points misses small roofs at overview zoom.
        // Query the visible viewport once so the readiness check detects any
        // actually rendered building instead of waiting for its timeout.
        let viewport = CGRect(origin: .zero, size: size).insetBy(dx: size.width * 0.05, dy: size.height * 0.05)
        let options = RenderedQueryOptions(layerIds: layerIds, filter: nil)
        mapView.mapboxMap.queryRenderedFeatures(with: viewport, options: options) { result in
            let rendered: Bool
            switch result {
            case .success(let features): rendered = !features.isEmpty
            case .failure: rendered = false
            }
            DispatchQueue.main.async { completion(rendered) }
        }
    }

    /// Get building at tap location (async via completion)
    func getBuildingAt(point: CGPoint, completion: @escaping (BuildingProperties?) -> Void) {
        getBuildingFeatureAt(point: point) { feature in
            completion(feature?.properties)
        }
    }

    /// Get the full building feature at tap location. PMTiles-backed buildings need the queried
    /// geometry and promoted feature id for move/delete tools because they are not in the local GeoJSON source.
    func getBuildingFeatureAt(point: CGPoint, completion: @escaping (BuildingFeature?) -> Void) {
        guard let mapView = mapView else { completion(nil); return }

        let layerIds = availableRenderedLayerIds(from: buildingTapLayerIds)
        guard !layerIds.isEmpty else {
            DispatchQueue.main.async { completion(nil) }
            return
        }

        let options = RenderedQueryOptions(layerIds: layerIds, filter: nil)
        mapView.mapboxMap.queryRenderedFeatures(with: point, options: options) { result in
            switch result {
            case .success(let features):
                for renderedFeature in features {
                    if let feature = self.buildingFeature(from: renderedFeature.queriedFeature.feature) {
                        DispatchQueue.main.async { completion(feature) }
                        return
                    }
                }
                self.getBuildingFeatureInHitbox(at: point, layerIds: layerIds, completion: completion)
            case .failure(let error):
                print("❌ [MapLayer] Error querying features: \(error)")
                self.getBuildingFeatureInHitbox(at: point, layerIds: layerIds, completion: completion)
            }
        }
    }

    private func getBuildingFeatureInHitbox(
        at point: CGPoint,
        layerIds: [String],
        completion: @escaping (BuildingFeature?) -> Void
    ) {
        guard let mapView = mapView else {
            DispatchQueue.main.async { completion(nil) }
            return
        }

        let radius = Self.buildingTapHitboxRadius
        let hitbox = CGRect(
            x: point.x - radius,
            y: point.y - radius,
            width: radius * 2,
            height: radius * 2
        )

        let options = RenderedQueryOptions(layerIds: layerIds, filter: nil)
        mapView.mapboxMap.queryRenderedFeatures(with: hitbox, options: options) { result in
            switch result {
            case .success(let features):
                for renderedFeature in features {
                    if let feature = self.buildingFeature(from: renderedFeature.queriedFeature.feature) {
                        DispatchQueue.main.async { completion(feature) }
                        return
                    }
                }
                DispatchQueue.main.async { completion(nil) }
            case .failure(let error):
                print("❌ [MapLayer] Error querying building hitbox: \(error)")
                DispatchQueue.main.async { completion(nil) }
            }
        }
    }

    func renderedBuildingFeatures(
        near coordinate: CLLocationCoordinate2D,
        searchMeters: Double
    ) async -> [BuildingFeature] {
        guard let mapView = mapView else { return [] }

        let point = mapView.mapboxMap.point(for: coordinate)
        let pixelRadius = renderedFeaturePixelRadius(
            searchMeters: searchMeters,
            coordinate: coordinate,
            mapView: mapView
        )
        let searchBox = CGRect(
            x: point.x - pixelRadius,
            y: point.y - pixelRadius,
            width: pixelRadius * 2,
            height: pixelRadius * 2
        )
        let layerIds = availableRenderedLayerIds(from: buildingTapLayerIds)
        guard !layerIds.isEmpty else { return [] }

        return await withCheckedContinuation { continuation in
            mapView.mapboxMap.queryRenderedFeatures(
                with: searchBox,
                options: RenderedQueryOptions(layerIds: layerIds, filter: nil)
            ) { [weak self] result in
                guard let self else {
                    continuation.resume(returning: [])
                    return
                }

                switch result {
                case .success(let features):
                    continuation.resume(
                        returning: features.compactMap { self.buildingFeature(from: $0.queriedFeature.feature) }
                    )
                case .failure(let error):
                    print("❌ [MapLayer] Error querying nearby building features: \(error)")
                    continuation.resume(returning: [])
                }
            }
        }
    }

    private func renderedFeaturePixelRadius(
        searchMeters: Double,
        coordinate: CLLocationCoordinate2D,
        mapView: MapView
    ) -> CGFloat {
        let clampedMeters = min(50, max(8, searchMeters))
        let latitudeDelta = clampedMeters / 111_320.0
        let nearby = CLLocationCoordinate2D(
            latitude: coordinate.latitude + latitudeDelta,
            longitude: coordinate.longitude
        )
        let originPoint = mapView.mapboxMap.point(for: coordinate)
        let nearbyPoint = mapView.mapboxMap.point(for: nearby)
        let radius = hypot(originPoint.x - nearbyPoint.x, originPoint.y - nearbyPoint.y)
        guard radius.isFinite, radius > 0 else { return 28 }
        return min(72, max(12, radius))
    }

    private func buildingFeature(from feature: Feature) -> BuildingFeature? {
        guard let properties = feature.properties else { return nil }

        var converted = unwrapTurfProperties(properties)
        // A rendered vector fragment supplies identity, never editing geometry.
        // Resolve the original canonical footprint for moves, links and splits.
        if let canonicalId = converted["canonical_id"] as? String,
           let campaignId = installedDiamondManifest?.campaignId {
            let canonical = MapFeaturesService.shared.buildings(for: campaignId)?.features.first(where: {
                $0.properties.buildingIdentifierCandidates.contains(canonicalId) || $0.id == canonicalId
            })
            if let index = MapFeaturesService.shared.compactFieldIndex(for: campaignId),
               index.campaign.tiles.geometryRevision == installedDiamondManifest?.geometryEtag,
               let exact = try? index.exactBuildingFeature(id: canonicalId) {
                // Existing field data can include local/manual link edits that
                // take precedence over the immutable compact metadata.
                return BuildingFeature(id: canonical?.id ?? exact.id, geometry: canonical?.geometry ?? exact.geometry,
                    properties: canonical?.properties ?? exact.properties)
            }
            if let canonical { return canonical }
        }
        guard let geometry = mapFeatureGeometry(from: feature) else { return nil }
        normalizeAddressPropertyAliases(&converted)
        if let rootId = rootFeatureId(from: feature), !rootId.isEmpty {
            if converted["id"] == nil {
                converted["id"] = rootId
            }
            if converted["address_id"] == nil,
               installedDiamondManifest?.promoteIds?.buildings == "address_id",
               UUID(uuidString: rootId) != nil {
                converted["address_id"] = rootId
            }
        }

        let sanitized = SafeJSON.sanitize(converted)
        guard JSONSerialization.isValidJSONObject(sanitized),
              let data = SafeJSON.data(from: sanitized) else {
            print("❌ [MapLayer] Failed to serialize queried building properties")
            return nil
        }

        do {
            let building = try JSONDecoder().decode(BuildingProperties.self, from: data)
            return BuildingFeature(
                type: "Feature",
                id: rootFeatureId(from: feature),
                geometry: geometry,
                properties: building
            )
        } catch {
            print("❌ [MapLayer] Failed to decode BuildingProperties: \(error)")
            print("🔍 [MapLayer] JSON data: \(String(data: data, encoding: .utf8) ?? "invalid UTF-8")")
            return nil
        }
    }

    private func rootFeatureId(from feature: Feature) -> String? {
        guard let object = encodedFeatureDictionary(feature),
              let rawId = object["id"] else {
            return nil
        }
        if let stringId = rawId as? String {
            return stringId.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if let numberId = rawId as? NSNumber {
            return numberId.stringValue
        }
        return nil
    }

    private func mapFeatureGeometry(from feature: Feature) -> MapFeatureGeoJSONGeometry? {
        guard let object = encodedFeatureDictionary(feature),
              let geometry = object["geometry"] as? [String: Any],
              JSONSerialization.isValidJSONObject(geometry),
              let data = try? JSONSerialization.data(withJSONObject: geometry) else {
            return nil
        }
        return try? JSONDecoder().decode(MapFeatureGeoJSONGeometry.self, from: data)
    }

    private func encodedFeatureDictionary(_ feature: Feature) -> [String: Any]? {
        guard let data = try? JSONEncoder().encode(feature),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }
        return object
    }

    private func queryRenderedBuildings(
        at points: [CGPoint],
        index: Int,
        completion: @escaping (Bool) -> Void
    ) {
        guard let mapView = mapView else {
            DispatchQueue.main.async { completion(false) }
            return
        }

        guard index < points.count else {
            DispatchQueue.main.async { completion(false) }
            return
        }

        let options = RenderedQueryOptions(
            layerIds: [
                VectorTileDiamondGeometryProvider.buildingFillLayerId,
                Self.buildingsLayerId,
                Self.townhomeOverlayLayerId,
                Self.townhomeSliceOutlineLayerId,
                Self.townhomeDividerLayerId,
                Self.townhomeDividerStripLayerId,
                Self.townhomeOutlineLayerId
            ],
            filter: nil
        )

        mapView.mapboxMap.queryRenderedFeatures(with: points[index], options: options) { [weak self] result in
            switch result {
            case .success(let features):
                if !features.isEmpty {
                    DispatchQueue.main.async { completion(true) }
                } else {
                    self?.queryRenderedBuildings(at: points, index: index + 1, completion: completion)
                        ?? DispatchQueue.main.async { completion(false) }
                }
            case .failure:
                self?.queryRenderedBuildings(at: points, index: index + 1, completion: completion)
                    ?? DispatchQueue.main.async { completion(false) }
            }
        }
    }

    private static func buildingRenderProbePoints(for size: CGSize) -> [CGPoint] {
        let horizontalFractions: [CGFloat] = [0.18, 0.35, 0.5, 0.65, 0.82]
        let verticalFractions: [CGFloat] = [0.2, 0.38, 0.56, 0.74]

        return verticalFractions.flatMap { yFraction in
            horizontalFractions.map { xFraction in
                CGPoint(x: size.width * xFraction, y: size.height * yFraction)
            }
        }
    }
    
    /// Get address at tap location (async via completion). Use when display mode is Addresses.
    func getAddressAt(point: CGPoint, completion: @escaping (AddressTapResult?) -> Void) {
        queryAddressHitbox(at: point, mode: .broad, completion: completion)
    }

    /// Smaller address target for building mode so building geometry wins unless the user taps
    /// directly on an address dot/number.
    func getStrictAddressAt(point: CGPoint, completion: @escaping (AddressTapResult?) -> Void) {
        queryAddressHitbox(at: point, mode: .strict, completion: completion)
    }

    func getParcelLinkedAddressAt(point: CGPoint, completion: @escaping (AddressTapResult?) -> Void) {
        queryParcelAddressFallback(at: point, completion: completion)
    }

    func getParcelLinkedAddressesAt(point: CGPoint, completion: @escaping (ParcelLinkedAddressTapResult?) -> Void) {
        queryParcelLinkedAddressesFallback(at: point, completion: completion)
    }

    private enum AddressHitMode {
        case strict
        case broad

        var radius: CGFloat {
            switch self {
            case .strict: return 12
            case .broad: return 22
            }
        }
    }

    private var strictAddressTapLayerIds: [String] {
        [
            VectorTileDiamondGeometryProvider.selectedAddressCircleLayerId,
            VectorTileDiamondGeometryProvider.addressOverviewLayerId,
            VectorTileDiamondGeometryProvider.addressCircleLayerId,
            VectorTileDiamondGeometryProvider.addressNumberLayerId,
            Self.manualPinBaseLayerId,
            Self.manualPinLayerId,
            Self.addressLabelHitboxLayerId,
            Self.addressNumbersLayerId,
            Self.addressHouseIconLayerId,
            Self.selectedAddressesLayerId,
            Self.addressesLayerId
        ]
    }

    private var broadAddressTapLayerIds: [String] {
        [
            VectorTileDiamondGeometryProvider.selectedAddressCircleLayerId,
            VectorTileDiamondGeometryProvider.addressOverviewLayerId,
            VectorTileDiamondGeometryProvider.addressCircleLayerId,
            VectorTileDiamondGeometryProvider.addressNumberLayerId,
            Self.manualPinBaseLayerId,
            Self.manualPinLayerId,
            Self.addressLabelHitboxLayerId,
            Self.addressNumbersLayerId,
            Self.addressHouseIconLayerId,
            Self.selectedAddressesLayerId,
            Self.addressesLayerId
        ]
    }

    private var buildingTapLayerIds: [String] {
        [
            Self.townhomeOverlayLayerId,
            Self.townhomeSliceOutlineLayerId,
            Self.townhomeDividerStripLayerId,
            Self.townhomeDividerLayerId,
            Self.townhomeOutlineLayerId,
            VectorTileDiamondGeometryProvider.buildingFillLayerId,
            Self.buildingsLayerId
        ]
    }

    private static let buildingTapHitboxRadius: CGFloat = 14

    private func queryAddressHitbox(
        at point: CGPoint,
        mode: AddressHitMode,
        completion: @escaping (AddressTapResult?) -> Void
    ) {
        guard let mapView = mapView else { completion(nil); return }

        let requestedLayerIds: [String] = {
            switch mode {
            case .strict: return strictAddressTapLayerIds
            case .broad: return broadAddressTapLayerIds
            }
        }()
        let layerIds = availableRenderedLayerIds(from: requestedLayerIds)
        guard !layerIds.isEmpty else {
            completion(nil)
            return
        }
        let radius = mode.radius
        let hitbox = CGRect(x: point.x - radius, y: point.y - radius, width: radius * 2, height: radius * 2)
        let options = RenderedQueryOptions(layerIds: layerIds, filter: nil)
        mapView.mapboxMap.queryRenderedFeatures(with: hitbox, options: options) { [weak self] result in
            guard let self = self else { return }
            switch result {
            case .success(let features):
                for renderedFeature in features {
                    if let address = self.addressTapResult(from: renderedFeature.queriedFeature.feature) {
                        DispatchQueue.main.async { completion(address) }
                        return
                    }
                }
                DispatchQueue.main.async { completion(nil) }
            case .failure(let error):
                print("❌ [MapLayer] Error querying address features: \(error)")
                DispatchQueue.main.async { completion(nil) }
            }
        }
    }

    private func addressTapResult(from feature: Feature) -> AddressTapResult? {
        guard let data = decodedFeaturePropertiesData(from: feature, includeRootAddressFallback: true) else {
            return nil
        }
        return try? JSONDecoder().decode(AddressTapResult.self, from: data)
    }

    private func buildingProperties(from feature: Feature) -> BuildingProperties? {
        guard let data = decodedFeaturePropertiesData(from: feature, includeRootAddressFallback: false) else {
            return nil
        }
        return try? JSONDecoder().decode(BuildingProperties.self, from: data)
    }

    private func decodedFeaturePropertiesData(
        from feature: Feature,
        includeRootAddressFallback: Bool
    ) -> Data? {
        guard let properties = feature.properties else {
            return nil
        }
        var converted = unwrapTurfProperties(properties)
        normalizeAddressPropertyAliases(&converted)
        if let rootId = rootFeatureId(from: feature), !rootId.isEmpty {
            converted["id"] = converted["id"] ?? rootId
            if includeRootAddressFallback {
                converted["address_id"] = converted["address_id"] ?? rootId
            }
        }
        let sanitized = SafeJSON.sanitize(converted)
        guard JSONSerialization.isValidJSONObject(sanitized) else {
            return nil
        }
        return SafeJSON.data(from: sanitized)
    }

    private func queryBuildingTap(at point: CGPoint, completion: @escaping (BuildingProperties?) -> Void) {
        getBuildingFeatureAt(point: point) { feature in
            completion(feature?.properties)
        }
    }

    private func queryParcelAddressFallback(at point: CGPoint, completion: @escaping (AddressTapResult?) -> Void) {
        queryParcelLinkedAddressesFallback(at: point) { result in
            completion(result?.preferredAddress)
        }
    }

    private func queryParcelLinkedAddressesFallback(
        at point: CGPoint,
        completion: @escaping (ParcelLinkedAddressTapResult?) -> Void
    ) {
        guard let mapView = mapView else { completion(nil); return }

        let layerIds = availableRenderedLayerIds(from: [
            VectorTileDiamondGeometryProvider.parcelFillLayerId,
            Self.parcelsFillLayerId
        ])
        guard !layerIds.isEmpty else {
            completion(nil)
            return
        }

        mapView.mapboxMap.queryRenderedFeatures(
            with: point,
            options: RenderedQueryOptions(layerIds: layerIds, filter: nil)
        ) { [weak self] result in
            guard let self else { return }
            switch result {
            case .success(let features):
                for renderedFeature in features {
                    if let result = self.parcelLinkedAddressTapResult(from: renderedFeature.queriedFeature.feature) {
                        DispatchQueue.main.async { completion(result) }
                        return
                    }
                }
                DispatchQueue.main.async { completion(nil) }
            case .failure(let error):
                print("❌ [MapLayer] Error querying parcel fallback features: \(error)")
                DispatchQueue.main.async { completion(nil) }
            }
        }
    }

    private func parcelAddressTapResult(from feature: Feature) -> AddressTapResult? {
        parcelLinkedAddressTapResult(from: feature)?.preferredAddress
    }

    private func parcelLinkedAddressTapResult(from feature: Feature) -> ParcelLinkedAddressTapResult? {
        guard let properties = feature.properties else { return nil }
        var converted = unwrapTurfProperties(properties)
        normalizeAddressPropertyAliases(&converted)

        let primaryAddressId = firstUUIDString(in: converted, keys: [
            "address_id",
            "campaign_address_id",
            "campaignAddressId"
        ])
        let rawAddressIds = [primaryAddressId].compactMap { $0 }
            + uuidStrings(from: converted["linked_address_ids"])
            + uuidStrings(from: converted["address_ids"])
        var seen = Set<UUID>()
        let parcelIDs = parcelSelectionFeatureIds(from: converted, feature: feature, rawAddressIds: rawAddressIds)
        let addressIds: [UUID]
        if let currentAddressIDsByParcel {
            addressIds = Set(parcelIDs.flatMap {
                currentAddressIDsByParcel[Self.normalizedParcelTapID($0)] ?? []
            }).sorted { $0.uuidString < $1.uuidString }
        } else {
            addressIds = rawAddressIds.compactMap { UUID(uuidString: $0) }.filter { seen.insert($0).inserted }
        }
        guard !addressIds.isEmpty else { return nil }

        let preferredId: UUID?
        if let primaryAddressId, let primaryUUID = UUID(uuidString: primaryAddressId), addressIds.contains(primaryUUID) {
            preferredId = primaryUUID
        } else if addressIds.count == 1 {
            preferredId = addressIds[0]
        } else {
            preferredId = nil
        }

        let preferredAddress = preferredId.map {
            AddressTapResult(
                addressId: $0,
                formatted: flyerAddressLabel(from: converted),
                gersId: converted["gers_id"] as? String,
                buildingGersId: converted["building_gers_id"] as? String,
                houseNumber: converted["house_number"] as? String,
                streetName: converted["street_name"] as? String,
                source: converted["source"] as? String,
                parcelId: normalizedStringProperty(converted["parcel_id"]),
                campaignParcelId: normalizedStringProperty(converted["campaign_parcel_id"]),
                hasParcelLink: (converted["has_parcel_link"] as? Bool) ?? true
            )
        }

        return ParcelLinkedAddressTapResult(
            addressIds: addressIds,
            preferredAddress: preferredAddress,
            parcelFeatureIds: parcelSelectionFeatureIds(
                from: converted,
                feature: feature,
                rawAddressIds: rawAddressIds
            )
        )
    }

    private func parcelSelectionFeatureIds(
        from properties: [String: Any],
        feature: Feature,
        rawAddressIds _: [String]
    ) -> [String] {
        let propertyKeys = [
            "id",
            "parcel_id",
            "campaign_parcel_id",
            "external_id",
            "address_detail_pid",
            "join_key",
            "parcel_join_key"
        ]

        let candidates = [rootFeatureId(from: feature)].compactMap { $0 }
            + propertyKeys.compactMap { normalizedStringProperty(properties[$0]) }

        var seen = Set<String>()
        return candidates
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty && seen.insert($0).inserted }
    }
    
    // MARK: - Cleanup
    
    /// Remove all layers and sources
    func cleanup() {
        guard let mapView = mapView else { return }
        
        // Remove layers
        try? mapView.mapboxMap.removeLayer(withId: Self.buildingsSelectedGlowLayerId)
        try? mapView.mapboxMap.removeLayer(withId: Self.buildingsLayerId)
        try? mapView.mapboxMap.removeLayer(withId: Self.buildingsLeadGlowLayerId)
        try? mapView.mapboxMap.removeLayer(withId: Self.townhomeDividerLayerId)
        try? mapView.mapboxMap.removeLayer(withId: Self.townhomeDividerStripLayerId)
        try? mapView.mapboxMap.removeLayer(withId: Self.townhomeSliceOutlineLayerId)
        try? mapView.mapboxMap.removeLayer(withId: Self.townhomeOutlineLayerId)
        try? mapView.mapboxMap.removeLayer(withId: Self.townhomeOverlayLayerId)
        try? mapView.mapboxMap.removeLayer(withId: Self.townhomeLeadGlowLayerId)
        try? mapView.mapboxMap.removeLayer(withId: Self.manualPinLayerId)
        try? mapView.mapboxMap.removeLayer(withId: Self.manualPinBaseLayerId)
        try? mapView.mapboxMap.removeLayer(withId: Self.selectedAddressesLayerId)
        try? mapView.mapboxMap.removeLayer(withId: Self.addressesLayerId)
        try? mapView.mapboxMap.removeLayer(withId: Self.addressesLeadGlowLayerId)
        try? mapView.mapboxMap.removeLayer(withId: Self.addressHouseIconLayerId)
        try? mapView.mapboxMap.removeLayer(withId: Self.addressLabelHitboxLayerId)
        try? mapView.mapboxMap.removeLayer(withId: Self.addressNumbersLayerId)
        try? mapView.mapboxMap.removeLayer(withId: Self.addressNumbersLayerId + "-shadow")
        try? mapView.mapboxMap.removeLayer(withId: Self.manualAddressPreviewLayerId)
        try? mapView.mapboxMap.removeLayer(withId: Self.teammatePresenceCircleLayerId)
        try? mapView.mapboxMap.removeLayer(withId: Self.teammatePresenceLabelLayerId)
        try? mapView.mapboxMap.removeLayer(withId: Self.teammatePresenceNameLayerId)
        for (id, renderer) in teammateWolfRenderers {
            renderer.setVisible(false)
            try? mapView.mapboxMap.removeLayer(withId: "campaign-peer-wolf-\(id.uuidString.lowercased())")
        }
        teammateWolfRenderers.removeAll()
        try? mapView.mapboxMap.removeLayer(withId: Self.parcelsLineLayerId)
        try? mapView.mapboxMap.removeLayer(withId: Self.parcelsFillLayerId)
        try? mapView.mapboxMap.removeLayer(withId: Self.roadsLayerId)
        
        // Remove sources
        try? mapView.mapboxMap.removeSource(withId: Self.buildingsSourceId)
        try? mapView.mapboxMap.removeSource(withId: Self.townhomeOverlaySourceId)
        try? mapView.mapboxMap.removeSource(withId: Self.addressesSourceId)
        try? mapView.mapboxMap.removeSource(withId: Self.addressNumbersSourceId)
        try? mapView.mapboxMap.removeSource(withId: Self.manualAddressPreviewSourceId)
        try? mapView.mapboxMap.removeSource(withId: Self.teammatePresenceSourceId)
        try? mapView.mapboxMap.removeSource(withId: Self.parcelsSourceId)
        try? mapView.mapboxMap.removeSource(withId: Self.roadsSourceId)
        
        print("✅ [MapLayer] Cleaned up all layers and sources")
    }
}

// MARK: - UIColor Hex Extension

extension UIColor {
    convenience init?(hex: String) {
        var hexSanitized = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        hexSanitized = hexSanitized.replacingOccurrences(of: "#", with: "")
        
        var rgb: UInt64 = 0
        guard Scanner(string: hexSanitized).scanHexInt64(&rgb) else { return nil }
        
        let r = CGFloat((rgb & 0xFF0000) >> 16) / 255.0
        let g = CGFloat((rgb & 0x00FF00) >> 8) / 255.0
        let b = CGFloat(rgb & 0x0000FF) / 255.0
        
        self.init(red: r, green: g, blue: b, alpha: 1.0)
    }
}
