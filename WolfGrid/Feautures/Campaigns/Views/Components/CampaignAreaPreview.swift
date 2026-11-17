import SwiftUI
import CoreLocation

struct CampaignAreaPreview: View {
    let campaign: CampaignV2?
    let center: CLLocationCoordinate2D?
    let territoryBoundary: [CLLocationCoordinate2D]
    @Environment(\.colorScheme) private var colorScheme

    static func hasMapData(
        campaign: CampaignV2?,
        center: CLLocationCoordinate2D?,
        territoryBoundary: [CLLocationCoordinate2D]
    ) -> Bool {
        !territoryBoundary.filter(CLLocationCoordinate2DIsValid).isEmpty
            || !(campaign?.addresses.compactMap(\.coordinate).filter(CLLocationCoordinate2DIsValid).isEmpty ?? true)
            || (center.map(CLLocationCoordinate2DIsValid) ?? false)
    }

    @Environment(\.accessibilityReduceMotion) private var reduceSkeletonMotion

    private var coordinates: [CLLocationCoordinate2D] {
        let validBoundary = territoryBoundary.filter(CLLocationCoordinate2DIsValid)
        if !validBoundary.isEmpty {
            return validBoundary
        }
        let addressCoordinates = campaign?.addresses
            .compactMap(\.coordinate)
            .filter(CLLocationCoordinate2DIsValid) ?? []
        if !addressCoordinates.isEmpty {
            return addressCoordinates
        }
        if let center, CLLocationCoordinate2DIsValid(center) {
            return [center]
        }
        return []
    }

    var body: some View {
        ZStack {
            if Self.hasMapData(campaign: campaign, center: center, territoryBoundary: territoryBoundary) {
                TerritoryPreviewMapView(
                    center: center,
                    polygon: previewPolygon,
                    useDarkStyle: colorScheme == .dark,
                    height: 260,
                    showsCenterMarker: false
                )
            } else {
                loadingMapSkeleton
            }

            if Self.hasMapData(campaign: campaign, center: center, territoryBoundary: territoryBoundary) {
                VStack {
                    Spacer()
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(campaign?.name ?? "Campaign Area")
                                .font(.caption.weight(.semibold))
                                .foregroundColor(.white)
                                .lineLimit(1)
                            Text(previewSubtitle)
                                .font(.caption2)
                                .foregroundColor(.white.opacity(0.82))
                        }
                        Spacer()
                    }
                    .padding(12)
                    .background(
                        LinearGradient(
                            colors: [.black.opacity(0), .black.opacity(0.68)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                }
            }
        }
        .background(Color.bgSecondary)
    }

    private var loadingMapSkeleton: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: reduceSkeletonMotion)) { timeline in
            let phase = reduceSkeletonMotion ? 0.5 : timeline.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1.6) / 1.6
            let pulse = reduceSkeletonMotion ? 1.0 : 0.72 + 0.28 * (0.5 + 0.5 * sin(phase * 2 * .pi))
            GeometryReader { geometry in
                ZStack {
                    Color(colorScheme == .dark ? .systemGray5 : .systemGray6)

                    // Soft placeholder blocks with a continuous shimmer.
                    ForEach(0..<12, id: \.self) { index in
                        let column = index % 4
                        let row = index / 4
                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                            .fill(Color.primary.opacity((colorScheme == .dark ? 0.16 : 0.10) * pulse))
                            .frame(width: geometry.size.width * 0.15, height: geometry.size.height * 0.16)
                            .position(
                                x: geometry.size.width * (0.12 + CGFloat(column) * 0.25),
                                y: geometry.size.height * (0.16 + CGFloat(row) * 0.34)
                            )
                    }

                    LinearGradient(
                        colors: [.clear, Color.white.opacity(colorScheme == .dark ? 0.22 : 0.65), .clear],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                    .frame(width: geometry.size.width * 0.72)
                    .rotationEffect(.degrees(-18))
                    .offset(x: CGFloat(phase * 2.4 - 1.2) * geometry.size.width)
                    .opacity(reduceSkeletonMotion ? 0 : 1)
                    .blendMode(.screen)
                }
                .clipped()
            }
        }
        .accessibilityLabel("Loading campaign map")
        .accessibilityAddTraits(.updatesFrequently)
    }


    private var previewSubtitle: String {
        let count = campaign?.addresses.count ?? 0
        guard count > 0 else { return "Map bundle ready preview" }
        return "\(count) address\(count == 1 ? "" : "es")"
    }

    private func convexHull(_ coordinates: [CLLocationCoordinate2D]) -> [CLLocationCoordinate2D] {
        let unique = Dictionary(grouping: coordinates) {
            "\(String(format: "%.6f", $0.latitude)),\(String(format: "%.6f", $0.longitude))"
        }
        .compactMap(\.value.first)
        .sorted {
            if abs($0.longitude - $1.longitude) < 0.000001 {
                return $0.latitude < $1.latitude
            }
            return $0.longitude < $1.longitude
        }

        guard unique.count > 2 else { return unique }

        func cross(
            _ origin: CLLocationCoordinate2D,
            _ a: CLLocationCoordinate2D,
            _ b: CLLocationCoordinate2D
        ) -> Double {
            (a.longitude - origin.longitude) * (b.latitude - origin.latitude)
                - (a.latitude - origin.latitude) * (b.longitude - origin.longitude)
        }

        var lower: [CLLocationCoordinate2D] = []
        for point in unique {
            while lower.count >= 2,
                  cross(lower[lower.count - 2], lower[lower.count - 1], point) <= 0 {
                lower.removeLast()
            }
            lower.append(point)
        }

        var upper: [CLLocationCoordinate2D] = []
        for point in unique.reversed() {
            while upper.count >= 2,
                  cross(upper[upper.count - 2], upper[upper.count - 1], point) <= 0 {
                upper.removeLast()
            }
            upper.append(point)
        }

        lower.removeLast()
        upper.removeLast()
        return lower + upper
    }

    private var previewPolygon: [CLLocationCoordinate2D]? {
        let validBoundary = territoryBoundary.filter(CLLocationCoordinate2DIsValid)
        if validBoundary.count >= 3 {
            return validBoundary
        }
        guard coordinates.count >= 3 else { return nil }
        return convexHull(coordinates)
    }
}
