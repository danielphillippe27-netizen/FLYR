import SwiftUI
import CoreLocation

// MARK: - Fullscreen Map View

struct FullscreenMapView: View {
    let campaignID: UUID
    let namespace: Namespace.ID
    /// When true, this view is the geometry source for the matched effect (inline map uses isSource: false when fullscreen).
    let isSource: Bool
    var initialCenter: CLLocationCoordinate2D? = nil
    var showPreSessionStartButton: Bool = true
    var farmCycleNumber: Int? = nil
    var farmExecutionContext: FarmExecutionContext? = nil
    var initialFarmSessionType: FarmTouchType? = nil
    var farmSessionStartContextProvider: ((FarmTouchType) async throws -> FarmExecutionContext?)? = nil
    let onClose: () -> Void
    @EnvironmentObject private var uiState: AppUIState
    @State private var mapOwnerToken = UUID()
    @ObservedObject private var sessionManager = SessionManager.shared

    var body: some View {
        CampaignMapView(
            campaignId: campaignID.uuidString,
            farmCycleNumber: farmCycleNumber,
            farmExecutionContext: farmExecutionContext,
            initialFarmSessionType: initialFarmSessionType,
            farmSessionStartContextProvider: farmSessionStartContextProvider,
            initialCenter: initialCenter,
            showPreSessionStartButton: showPreSessionStartButton,
            onDismissFromMap: sessionManager.sessionId == nil
                ? {
                    let impactFeedback = UIImpactFeedbackGenerator(style: .light)
                    impactFeedback.impactOccurred()
                    onClose()
                }
                : nil
        )
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .ignoresSafeArea()
        .matchedGeometryEffect(id: "map", in: namespace, isSource: isSource)
        .onAppear { uiState.fullscreenMapOwners.insert(mapOwnerToken) }
        .onDisappear { uiState.fullscreenMapOwners.remove(mapOwnerToken) }
        .onReceive(NotificationCenter.default.publisher(for: .sessionEnded)) { _ in
            // If a session ends while this fullscreen map is presented, dismiss it so
            // MainTabView can present the global Share Activity full-screen cover.
            onClose()
        }
    }
}
