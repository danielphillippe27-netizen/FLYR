import SwiftUI

struct LocationQualityBanner: View {
    @ObservedObject var sessionManager: SessionManager

    var body: some View {
        if sessionManager.gpsEnabled, !sessionManager.isDemoSession,
           !sessionManager.isPaused, let message = sessionManager.locationError {
            HStack(spacing: 8) {
                Image(systemName: "location.circle")
                    .accessibilityHidden(true)
                Text(message)
                    .font(.caption)
                if sessionManager.locationQuality == .reducedAccuracy {
                    Button("Enable Precise") { sessionManager.requestPreciseLocation() }
                        .font(.caption.weight(.semibold))
                        .buttonStyle(.bordered)
                }
            }
            .padding(10)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("session-location-quality")
        }
    }
}
