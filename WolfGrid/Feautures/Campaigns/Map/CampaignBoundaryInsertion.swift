import CoreLocation
import MapKit

enum CampaignBoundaryInsertion {
    /// Insert into the nearest edge of the displayed polygon, including its closing edge.
    static func index(for coordinate: CLLocationCoordinate2D, in vertices: [CLLocationCoordinate2D]) -> Int {
        guard vertices.count >= 3 else { return vertices.count }
        let point = MKMapPoint(coordinate)
        var closestIndex = vertices.count
        var closestDistance = Double.infinity

        for index in vertices.indices {
            let start = MKMapPoint(vertices[index])
            let end = MKMapPoint(vertices[(index + 1) % vertices.count])
            let dx = end.x - start.x
            let dy = end.y - start.y
            let lengthSquared = dx * dx + dy * dy
            let fraction = lengthSquared > 0
                ? max(0, min(1, ((point.x - start.x) * dx + (point.y - start.y) * dy) / lengthSquared))
                : 0
            let offsetX = point.x - (start.x + fraction * dx)
            let offsetY = point.y - (start.y + fraction * dy)
            let distanceSquared = offsetX * offsetX + offsetY * offsetY
            if distanceSquared < closestDistance {
                closestDistance = distanceSquared
                closestIndex = index + 1
            }
        }
        return closestIndex
    }
}
