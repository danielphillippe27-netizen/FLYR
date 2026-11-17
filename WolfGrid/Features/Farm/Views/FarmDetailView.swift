import SwiftUI
import CoreLocation

struct FarmDetailView: View {
    @EnvironmentObject private var uiState: AppUIState
    @StateObject private var viewModel: FarmDetailViewModel
    @State private var showAnalytics = false
    @State private var showRoundSettings = false
    @State private var showTouchPlanner = false
    @State private var isMapFullscreen = false
    @Namespace private var mapNamespace
    @State private var isLeadsExpanded = false
    @State private var isActivityExpanded = false
    @State private var isPlanExpanded = false
    @State private var showAllLeads = false

    let farmId: UUID

    init(farmId: UUID) {
        self.farmId = farmId
        _viewModel = StateObject(wrappedValue: FarmDetailViewModel(farmId: farmId))
    }

    private var farmMapCenter: CLLocationCoordinate2D? {
        averageCoordinate(viewModel.farm?.polygonCoordinates ?? [])
    }

    private func openFarmMap() {
        guard let campaignId = viewModel.primaryCampaignIdForMap else { return }
        HapticManager.medium()
        MapOpenTrace.begin(campaign: campaignId.uuidString)
        isMapFullscreen = true
    }

    private func makeMapSessionContext(for type: FarmTouchType, campaignId: UUID) async throws -> FarmExecutionContext? {
        guard let context = await viewModel.ensureSessionExecutionContext(type: type, campaignId: campaignId) else {
            throw NSError(domain: "FarmSessionStart", code: 1, userInfo: [
                NSLocalizedDescriptionKey: viewModel.errorMessage ?? "Could not prepare the Farm session. Please try again."
            ])
        }
        return context
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 24) {
                if let farm = viewModel.farm {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            Text(farm.name).font(.heading).foregroundColor(.text)
                            Spacer()
                            Badge(text: farm.isActive ? "Active" : "Completed")
                        }
                        Text("Created \(farm.createdAt.formatted(date: .abbreviated, time: .omitted))")
                            .font(.flyrCaption).foregroundColor(.muted)
                    }

                    FarmDetailSectionHeader(title: "Farm Area")
                    FarmAreaCard(
                        campaignId: viewModel.primaryCampaignIdForMap,
                        mapCenter: farmMapCenter,
                        polygon: farm.polygonCoordinates,
                        isLoading: viewModel.isLoadingFarmArea,
                        isMapFullscreen: isMapFullscreen,
                        mapNamespace: mapNamespace,
                        onOpenMap: openFarmMap
                    )

                    FarmStartSessionCard(onStart: openFarmMap)
                        .disabled(viewModel.primaryCampaignIdForMap == nil || farm.activeCycleNumber == nil)

                    if let campaignId = viewModel.primaryCampaignIdForMap {
                        FarmDetailSectionHeader(title: "Offline")
                        FarmOfflineCard(campaignId: campaignId)
                    }

                    FarmDetailSectionHeader(title: "Analytics")
                    HStack(spacing: 10) {
                        FarmHeroStatPill(value: farm.addressCount.map(String.init) ?? "—", label: "Homes")
                        FarmHeroStatPill(value: viewModel.leadsLoadFailed || viewModel.activityLoadFailed || viewModel.isLoading ? "—" : "\(viewModel.totalLeadCount)", label: "Farm leads")
                        FarmHeroStatPill(value: viewModel.isLoading || viewModel.activityLoadFailed ? "—" : "\(viewModel.conversationCount)", label: "Conversations")
                    }

                    FarmLeadsSection(viewModel: viewModel, isLeadsExpanded: $isLeadsExpanded, showAllLeads: $showAllLeads)

                    FarmActivitySection(viewModel: viewModel, isActivityExpanded: $isActivityExpanded)

                    FarmPlanCard(
                        expanded: $isPlanExpanded,
                        round: farm.activeCycleNumber,
                        homeCount: farm.addressCount,
                        visitedCount: viewModel.visitedHomeCount,
                        isLoading: viewModel.isLoadingRoundProgress,
                        onManageRound: { showRoundSettings = true },
                        onOpenPlanner: { showTouchPlanner = true }
                    )
                } else if viewModel.isLoadingFarmArea {
                    ProgressView()
                        .frame(maxWidth: .infinity)
                        .padding(.top, 100)
                } else if let error = viewModel.errorMessage {
                    VStack(spacing: 12) {
                        Text(error).foregroundColor(.muted).multilineTextAlignment(.center)
                        Button("Try Again") { Task { await viewModel.loadFarmData() } }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.top, 60)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 16)
        }
        .background(Color.bg.ignoresSafeArea())
        .navigationTitle("Farm Details")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Button { showRoundSettings = true } label: { Image(systemName: "gearshape") }
                    .accessibilityLabel("Farm Settings")
            }
            ToolbarItem(placement: .navigationBarTrailing) {
                Button {
                    showAnalytics = true
                } label: {
                    Image(systemName: "chart.bar")
                }
                .accessibilityLabel("Farm analytics")
            }
        }
        .onChange(of: uiState.selectedTabIndex) { _, index in
            if index == 1 { Task { await viewModel.loadFarmData() } }
        }
        .fullScreenCover(isPresented: $isMapFullscreen, onDismiss: {
            Task { await viewModel.loadFarmData() }
        }) {
            if let campaignId = viewModel.primaryCampaignIdForMap {
                FullscreenMapView(
                    campaignID: campaignId,
                    namespace: mapNamespace,
                    isSource: true,
                    initialCenter: farmMapCenter,
                    farmCycleNumber: viewModel.farm?.activeCycleNumber,
                    initialFarmSessionType: .doorKnock,
                    farmSessionStartContextProvider: { type in
                        try await makeMapSessionContext(for: type, campaignId: campaignId)
                    },
                    onClose: { isMapFullscreen = false }
                )
            }
        }
        .sheet(isPresented: $showAllLeads) {
            FarmLeadsSheet(viewModel: viewModel, showAllLeads: $showAllLeads)
        }
        .sheet(isPresented: $showRoundSettings) {
            FarmRoundSettingsView(viewModel: viewModel)
        }
        .sheet(isPresented: $showAnalytics) {
            if let farm = viewModel.farm {
                FarmAnalyticsView(farmId: farm.id)
            }
        }
        .sheet(isPresented: $showTouchPlanner, onDismiss: {
            Task {
                await viewModel.refreshAnalytics()
            }
        }) {
            NavigationStack {
                FarmTouchPlannerView(
                    farmId: farmId,
                    onStartSession: { context in
                        showTouchPlanner = false
                        uiState.beginPlannedFarmExecution(context)
                        uiState.selectedTabIndex = 1
                    }
                )
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Done") { showTouchPlanner = false }
                    }
                }
            }
        }
        .task {
            await viewModel.loadFarmData()
        }
        .task(id: viewModel.primaryCampaignIdForMap) {
            guard let campaignId = viewModel.primaryCampaignIdForMap else { return }
            // Warm the revision-checked local records while the details are
            // visible. This does not switch the active Campaign or need internet.
            async let records = CampaignRepository.shared.getCampaignMapBundle(campaignId: campaignId.uuidString)
            if let user = AuthManager.shared.user?.id {
                _ = try? await CanonicalCompactCampaignStore.shared.load(campaignId: campaignId.uuidString,
                    userId: user.uuidString, workspaceId: WorkspaceContext.shared.workspaceId?.uuidString)
            }
            _ = await records
        }
        .refreshable {
            await viewModel.loadFarmData()
        }
    }
}

private func averageCoordinate(_ coordinates: [CLLocationCoordinate2D]) -> CLLocationCoordinate2D? {
    let valid = coordinates.filter(CLLocationCoordinate2DIsValid)
    guard !valid.isEmpty else { return nil }
    let latitude = valid.map(\.latitude).reduce(0, +) / Double(valid.count)
    let longitude = valid.map(\.longitude).reduce(0, +) / Double(valid.count)
    return CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
}

#Preview {
    NavigationStack {
        FarmDetailView(farmId: UUID())
    }
}
