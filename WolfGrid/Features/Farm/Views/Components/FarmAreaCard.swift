import SwiftUI
import CoreLocation

struct FarmAreaCard: View {
    let campaignId: UUID?
    let mapCenter: CLLocationCoordinate2D?
    let polygon: [CLLocationCoordinate2D]?
    let isLoading: Bool
    @Environment(\.colorScheme) private var colorScheme
    let isMapFullscreen: Bool
    let mapNamespace: Namespace.ID
    let onOpenMap: () -> Void

    var body: some View {
        Group {
            if campaignId != nil {
                ZStack(alignment: .bottomTrailing) {
                    TerritoryPreviewMapView(
                        center: mapCenter,
                        polygon: polygon,
                        useDarkStyle: colorScheme == .dark,
                        height: 260,
                        showsCenterMarker: false
                    )
                    .frame(height: 260)
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .matchedGeometryEffect(id: "map", in: mapNamespace, isSource: !isMapFullscreen)

                    Button(action: onOpenMap) {
                        Color.clear
                            .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Open farm area map")
                    .zIndex(1)

                    Button(action: onOpenMap) {
                        Image(systemName: "arrow.up.left.and.arrow.down.right")
                            .font(.flyrCaption)
                            .foregroundStyle(.white)
                            .padding(8)
                            .background(Color.black.opacity(0.55))
                            .clipShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .padding(10)
                    .accessibilityLabel("Expand farm area map")
                    .zIndex(2)
                }
                .background(Color.black)
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            } else if isLoading {
                ProgressView("Loading farm area...")
                    .frame(maxWidth: .infinity, minHeight: 180)
            } else {
                FarmAreaUnavailableCard()
            }
        }
        .frame(maxWidth: .infinity)
    }
}

private struct FarmAreaUnavailableCard: View {
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color.black)

            VStack(spacing: 10) {
                Image(systemName: "map")
                    .font(.flyrTitle2)
                    .foregroundStyle(Color.muted)

                Text("Farm area unavailable")
                    .font(.flyrHeadline)
                    .foregroundStyle(.white)

                Text("Link a campaign to preview the selected area and building footprints.")
                    .font(.flyrCaption)
                    .foregroundStyle(Color.white.opacity(0.62))
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 28)
            }
        }
        .frame(height: 220)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}
