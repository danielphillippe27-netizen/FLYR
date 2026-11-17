import Foundation
import CoreLocation

/// Conservative geographic bounds. Exact geometry/distance checks still decide
/// identity; this index only removes candidates that cannot possibly match.
struct SessionMapBounds: Equatable, Sendable {
    let west: Double
    let south: Double
    let east: Double
    let north: Double

    init?(west: Double, south: Double, east: Double, north: Double) {
        guard [west, south, east, north].allSatisfy(\.isFinite),
              west >= -180, east <= 180, south >= -90, north <= 90,
              west <= east, south <= north else { return nil }
        self.west = west; self.south = south; self.east = east; self.north = north
    }

    init?(coordinates: [CLLocationCoordinate2D]) {
        guard !coordinates.isEmpty, coordinates.allSatisfy(CLLocationCoordinate2DIsValid),
              let west = coordinates.map(\.longitude).min(), let east = coordinates.map(\.longitude).max(),
              let south = coordinates.map(\.latitude).min(), let north = coordinates.map(\.latitude).max() else { return nil }
        self.init(west: west, south: south, east: east, north: north)
    }

    init?(geometry: MapFeatureGeoJSONGeometry) {
        let points: [[Double]]
        if let point = geometry.asPoint { points = [point] }
        else if let polygon = geometry.asPolygon { points = polygon.flatMap { $0 } }
        else if let multi = geometry.asMultiPolygon { points = multi.flatMap { $0.flatMap { $0 } } }
        else { return nil }
        guard !points.isEmpty, points.allSatisfy({ $0.count >= 2 && $0[0].isFinite && $0[1].isFinite }) else { return nil }
        self.init(west: points.map { $0[0] }.min()!, south: points.map { $0[1] }.min()!,
            east: points.map { $0[0] }.max()!, north: points.map { $0[1] }.max()!)
    }

    static func around(_ point: CLLocationCoordinate2D, meters: Double) -> Self? {
        guard CLLocationCoordinate2DIsValid(point), meters.isFinite, meters >= 0 else { return nil }
        let dy = meters / 110_000
        let latitude = min(90, abs(point.latitude) + dy)
        let dx = latitude >= 89.9 ? 180 : min(180, dy / cos(latitude * .pi / 180))
        // A search crossing the date line includes both sides, without wrapping
        // a valid candidate out of the broad-phase query.
        let crossesDateLine = point.longitude - dx < -180 || point.longitude + dx > 180
        return Self(west: crossesDateLine ? -180 : point.longitude - dx,
            south: max(-90, point.latitude - dy), east: crossesDateLine ? 180 : point.longitude + dx,
            north: min(90, point.latitude + dy))
    }

    func intersects(_ other: Self) -> Bool {
        west <= other.east && east >= other.west && south <= other.north && north >= other.south
    }

    func contains(_ other: Self) -> Bool {
        west <= other.west && east >= other.east && south <= other.south && north >= other.north
    }

    func padded(fraction: Double) -> Self {
        let x = max(0.00015, (east - west) * fraction), y = max(0.00015, (north - south) * fraction)
        return Self(west: max(-180, west - x), south: max(-90, south - y),
            east: min(180, east + x), north: min(90, north + y)) ?? self
    }
}

/// Stable ordered queries over an immutable snapshot. Oversized shapes stay in
/// a bounded fallback list; no geometry is dropped to keep the grid small.
struct SessionMapSpatialIndex<Element> {
    private struct Cell: Hashable { let x: Int; let y: Int }
    private let elements: [Element]
    private let bounds: [SessionMapBounds?]
    private var cells: [Cell: [Int]] = [:]
    private var large: [Int] = []
    private let cellSize = 0.002

    init(_ elements: [Element], bounds: (Element) -> SessionMapBounds?) {
        self.elements = elements
        self.bounds = elements.map(bounds)
        for (index, box) in self.bounds.enumerated() {
            guard let box else { large.append(index); continue }
            let x0 = Int(floor(box.west / cellSize)), x1 = Int(floor(box.east / cellSize))
            let y0 = Int(floor(box.south / cellSize)), y1 = Int(floor(box.north / cellSize))
            guard (x1 - x0 + 1) * (y1 - y0 + 1) <= 256 else { large.append(index); continue }
            for x in x0...x1 { for y in y0...y1 { cells[Cell(x: x, y: y), default: []].append(index) } }
        }
    }

    func matching(_ query: SessionMapBounds) -> [Element] {
        let x0 = Int(floor(query.west / cellSize)), x1 = Int(floor(query.east / cellSize))
        let y0 = Int(floor(query.south / cellSize)), y1 = Int(floor(query.north / cellSize))
        // Overview/world searches stay bounded by snapshot size, not map area.
        guard (x1 - x0 + 1) * (y1 - y0 + 1) <= 4096 else {
            return elements.indices.filter { bounds[$0]?.intersects(query) != false }.map { elements[$0] }
        }
        var candidates = Set(large)
        for x in x0...x1 { for y in y0...y1 { candidates.formUnion(cells[Cell(x: x, y: y)] ?? []) } }
        return candidates.sorted().filter { bounds[$0]?.intersects(query) != false }.map { elements[$0] }
    }
}

/// Reuses derived geometry until its caller's complete source key changes.
final class SessionMapGeometryCache {
    private var key: String?
    private var values: [String: Any] = [:]

    func cachedValue<T>(for name: String, key: String) -> T? {
        guard self.key == key else { return nil }
        return values[name] as? T
    }

    /// A worker can prepare the next corrected arrays before an address edit is
    /// published. Discard other derived values; only these explicit replacements
    /// are known to reflect the new relationships.
    @discardableResult
    func advance(from oldKey: String, to newKey: String, replacements: [String: Any]) -> Bool {
        guard key == oldKey else { return false }
        key = newKey
        values = replacements
        return true
    }

    func value<T>(for name: String, key: String, compute: () -> T) -> T {
        if self.key != key {
            self.key = key
            values.removeAll(keepingCapacity: true)
        }
        if let cached = values[name] as? T { return cached }
        let result = compute()
        values[name] = result
        return result
    }
}

/// A synchronous preparation pass sees one snapshot. Nothing survives the pass,
/// so feature/link edits are always visible to the next pass. Never hold across await.
final class SessionMapPreparationCache {
    private var depth = 0
    private var values: [String: Any] = [:]

    func withSnapshot<T>(_ work: () throws -> T) rethrows -> T {
        depth += 1
        defer {
            depth -= 1
            if depth == 0 { values.removeAll(keepingCapacity: true) }
        }
        return try work()
    }

    func value<T>(for key: String, compute: () -> T) -> T {
        guard depth > 0 else { return compute() }
        if let stored = values[key], let cached = stored as? T { return cached }
        let result = compute()
        values[key] = result as Any
        return result
    }
}

/// Ordered alias lookup: build once, then touch only matching features per home.
struct SessionMapFeatureIndex<Element> {
    private let elements: [Element]
    private let positions: [String: [Int]]

    init(_ elements: [Element], identifiers: (Element) -> [String]) {
        self.elements = elements
        var positions: [String: [Int]] = [:]
        for (position, element) in elements.enumerated() {
            for identifier in Set(identifiers(element)) {
                positions[identifier, default: []].append(position)
            }
        }
        self.positions = positions
    }

    func matching(_ identifiers: Set<String>) -> [Element] {
        Set(identifiers.flatMap { positions[$0] ?? [] }).sorted().map { elements[$0] }
    }
}

/// A farm cycle has a default appearance, plus sparse outcomes. Scope the paint
/// expressions instead of sending one reset to every feature in the territory.
struct FarmCycleStyleScope: Equatable {
    let id: String
    let defaultStatus: String
    static let stateKeys = ["status", "scans_total", "qr_scanned", "visit_owner", "suppress_selected_highlight"]

    func expression(_ value: Any) -> Any {
        guard let values = value as? [Any], let op = values.first as? String else { return value }
        // Literal arrays are data, never expression trees.
        if op == "literal" { return value }
        if values.count == 2, let key = values[1] as? String {
            let fallback: Any
            switch key {
            case "status", "address_status", "building_status", "home_status": fallback = defaultStatus
            case "scans_total": fallback = 0
            case "qr_scanned", "suppress_selected_highlight": fallback = false
            case "visit_owner": fallback = ""
            default: return values.map { expression($0) }
            }
            if op == "get" { return fallback }
            if op == "feature-state" {
                return ["case", ["==", ["feature-state", "farm_cycle"], id],
                        ["coalesce", ["feature-state", "farm_" + key], fallback], fallback] as [Any]
            }
        }
        return values.map { expression($0) }
    }

    func stamp(_ state: [String: Any]) -> [String: Any] {
        var result = state
        result["farm_cycle"] = id
        for key in Self.stateKeys { result["farm_" + key] = state[key] }
        return result
    }

    static func renderedState(_ state: [String: Any]) -> [String: Any] {
        guard state["farm_cycle"] != nil else { return state }
        // Keep historical, non-cycle feature state intact in the renderer.
        return state.filter { !stateKeys.contains($0.key) }
    }
}

/// Keep optional discovery off the interaction path, including pinch/rotation,
/// camera inertia and GPS-follow animations. Monotonic time survives clock changes.
struct SessionMapInteractionGate {
    private var lastInteraction: TimeInterval = -.infinity
    static let quietInterval: TimeInterval = 0.35
    static let maintenanceQuietInterval: TimeInterval = 2

    var allowsMaintenance: Bool { allowsMaintenance(at: ProcessInfo.processInfo.systemUptime) }

    func allowsMaintenance(at time: TimeInterval) -> Bool {
        time - lastInteraction >= Self.maintenanceQuietInterval
    }

    mutating func recordInteraction(at time: TimeInterval = ProcessInfo.processInfo.systemUptime) {
        lastInteraction = time
    }

    var allowsBackgroundWork: Bool { allowsBackgroundWork(at: ProcessInfo.processInfo.systemUptime) }

    func allowsBackgroundWork(at time: TimeInterval) -> Bool {
        time - lastInteraction >= Self.quietInterval
    }
}

/// Pure relationship preparation; safe to run away from map gestures.
enum SessionMapParcelLinkIndex {
    static func make(parcels: [ParcelFeature], addresses: [AddressFeature]) -> [String: [String]] {
        var parcelLinks: [String: [String]] = [:]
        for parcel in parcels {
            let ids = [parcel.properties.parcelId, parcel.properties.externalId, parcel.id, parcel.properties.id]
                .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
                .filter { !$0.isEmpty }
            for addressId in Set(([parcel.properties.addressId].compactMap { $0 } + (parcel.properties.addressIds ?? [])).compactMap(UUID.init(uuidString:))) {
                parcelLinks[addressId.uuidString.lowercased(), default: []].append(contentsOf: ids)
            }
        }
        // Newly linked homes carry parcel IDs before the parcel tiles are refreshed.
        // Include building-linked addresses as well as standalone manual pins.
        var parcelAliases: [String: Set<String>] = [:]
        for parcel in parcels {
            let aliases = Set([parcel.properties.parcelId, parcel.properties.externalId, parcel.id, parcel.properties.id]
                .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
                .filter { !$0.isEmpty })
            for alias in aliases { parcelAliases[alias, default: []].formUnion(aliases) }
        }
        for address in addresses where address.properties.hasParcelLink == true {
            guard let id = address.properties.id ?? address.id else { continue }
            let ids = [address.properties.parcelId, address.properties.campaignParcelId]
                .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
                .filter { !$0.isEmpty }
            // Prefer the same canonical owner used by parcel annotation. An old
            // campaign-parcel ID must not attach this home to a second lot.
            let aliases = ids.first.flatMap { parcelAliases[$0] } ?? Set(ids)
            // The address's current owner supersedes stale parcel-tile metadata.
            if !aliases.isEmpty { parcelLinks[id.lowercased()] = aliases.sorted() }
        }
        // Older field pins may have a coordinate but no saved parcel ID. Match
        // only one unoccupied parcel with exactly one candidate home.
        let index = SessionMapSpatialIndex(Array(parcels.indices)) { SessionMapBounds(geometry: parcels[$0].geometry) }
        let occupied = Set(parcelLinks.values.joined())
        var candidates: [Int: [String]] = [:]
        for address in addresses {
            guard address.properties.hasParcelLink != false,
                  let id = address.properties.id ?? address.id, parcelLinks[id.lowercased()] == nil,
                  let point = address.geometry.asPoint, point.count >= 2,
                  let bounds = SessionMapBounds(geometry: address.geometry) else { continue }
            let matches = index.matching(bounds).filter { i in
                guard let geometry = parcels[i].geometry.nativeGeometry else { return false }
                return CanonicalParcelFieldGeometry.contains(point, in: geometry)
            }
            guard matches.count == 1, let i = matches.first else { continue }
            candidates[i, default: []].append(id.lowercased())
        }
        for (i, ids) in candidates where Set(ids).count == 1 {
            let p = parcels[i]
            let aliases = Set([p.id, p.properties.id, p.properties.parcelId, p.properties.externalId].compactMap { $0?.lowercased() })
            guard aliases.isDisjoint(with: occupied), let id = ids.first else { continue }
            parcelLinks[id] = aliases.sorted()
        }
        return parcelLinks
    }
}

extension SessionMapParcelLinkIndex {
    static func autoCompleteTargets(
        parcels: [ParcelFeature],
        index: CanonicalCompactFieldIndex?,
        targets: [ResolvedCampaignTarget],
        addressIdsByTargetId: [String: [UUID]],
        buildingIdsByTargetId: [String: String]
    ) -> [SessionParcelAutoCompleteTarget] {
        func uniqueIDs(_ values: [UUID]) -> [UUID] {
            var seen = Set<UUID>()
            return values.filter { seen.insert($0).inserted }
        }
        var targetIdsByAddressId: [UUID: Set<String>] = [:]
        for target in targets {
            let targetAddressIds = uniqueIDs(addressIdsByTargetId[target.id] ?? [])
            guard !targetAddressIds.isEmpty else { continue }
            for addressId in targetAddressIds {
                targetIdsByAddressId[addressId, default: []].insert(target.id)
            }
        }

        return parcels.compactMap { parcel -> SessionParcelAutoCompleteTarget? in
            let parcelAddressIds = Set(([parcel.properties.addressId].compactMap { $0 } + (parcel.properties.addressIds ?? [])).compactMap(UUID.init(uuidString:)))
            guard !parcelAddressIds.isEmpty else { return nil }

            let matchedTargetIds = Set(parcelAddressIds.flatMap { addressId in
                targetIdsByAddressId[addressId] ?? []
            })
            guard matchedTargetIds.count == 1, let targetId = matchedTargetIds.first else {
                return nil
            }

            let targetAddressIds = uniqueIDs(addressIdsByTargetId[targetId] ?? [])
            guard !targetAddressIds.isEmpty else { return nil }

            // Effective field geometry includes parcel corrections; the binary
            // package is only a fallback when a field shape is unavailable.
            let rings = CanonicalParcelFieldGeometry.rings(for: parcel, index: index)
            return SessionParcelAutoCompleteTarget(
                targetId: targetId,
                buildingId: buildingIdsByTargetId[targetId],
                addressIds: targetAddressIds,
                rings: rings
            )
        }
    }

}
