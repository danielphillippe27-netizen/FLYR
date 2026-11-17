import CoreLocation
import Foundation

/// Retains the existing LineString API contract and adds a GeoJSON foreign member
/// describing real recording gaps. Old saved sessions decode as one segment.
enum SessionRouteGeometry {
    private struct StoredPath: Codable {
        let type: String
        let coordinates: [[Double]]
        let segmentBreakIndices: [Int]?
    }

    static func encode(_ coordinates: [CLLocationCoordinate2D], breaks: Set<Int>) -> String {
        let path = StoredPath(type: "LineString", coordinates: coordinates.map { [$0.longitude, $0.latitude] },
                              segmentBreakIndices: breaks.filter { $0 > 0 && $0 < coordinates.count }.sorted())
        guard let data = try? JSONEncoder().encode(path), let json = String(data: data, encoding: .utf8) else {
            return "{\"type\":\"LineString\",\"coordinates\":[]}"
        }
        return json
    }

    static func decode(_ json: String?) -> (coordinates: [CLLocationCoordinate2D], breaks: Set<Int>)? {
        guard let data = json?.data(using: .utf8),
              let path = try? JSONDecoder().decode(StoredPath.self, from: data),
              path.type.lowercased() == "linestring" else { return nil }
        // Fail a malformed path rather than shifting segment indices by dropping pairs.
        let coordinates = path.coordinates.compactMap { pair -> CLLocationCoordinate2D? in
            guard pair.count >= 2, pair[0].isFinite, pair[1].isFinite else { return nil }
            let coordinate = CLLocationCoordinate2D(latitude: pair[1], longitude: pair[0])
            return CLLocationCoordinate2DIsValid(coordinate) ? coordinate : nil
        }
        guard coordinates.count == path.coordinates.count else { return nil }
        return (coordinates, Set((path.segmentBreakIndices ?? []).filter { $0 > 0 && $0 < coordinates.count }))
    }

    static func segments(_ coordinates: [CLLocationCoordinate2D], breaks: Set<Int>) -> [[CLLocationCoordinate2D]] {
        guard !coordinates.isEmpty else { return [] }
        let boundaries = [0] + breaks.filter { $0 > 0 && $0 < coordinates.count }.sorted() + [coordinates.count]
        return zip(boundaries, boundaries.dropFirst()).map { Array(coordinates[$0..<$1]) }
    }
}
