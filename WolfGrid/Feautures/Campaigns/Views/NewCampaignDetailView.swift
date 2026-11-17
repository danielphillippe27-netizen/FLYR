import SwiftUI
import CoreLocation

/// Detail view for CampaignV2
struct NewCampaignDetailView: View {
    let campaignID: UUID
    @ObservedObject var store: CampaignV2Store
    @Environment(\.colorScheme) private var colorScheme
    @EnvironmentObject private var uiState: AppUIState
    @EnvironmentObject private var offlineSyncCoordinator: OfflineSyncCoordinator
    @EnvironmentObject private var campaignDownloadService: CampaignDownloadService
    @ObservedObject private var authManager = AuthManager.shared
    @ObservedObject private var sessionManager = SessionManager.shared
    @StateObject private var onboardingDemo = OnboardingDemoViewModel.shared
    @StateObject private var hook = UseCampaignV2()
    @StateObject private var model: CampaignDetailModel
    @State private var isMapFullscreen = false
    @State private var showShareCardView = false
    @State private var selectedAddressId: String? = nil
    @State private var selectedAddressLabel: String = ""
    @State private var isStatusSheetPresented = false
    @State private var isAddressesExpanded = false
    @State private var showFullAddressesSheet = false
    @State private var isLeadsExpanded = false
    @State private var selectedLead: FieldLead?
    @State private var campaignOutreachMode: ContactOutreachMode?
    @State private var isActivityExpanded = false
    /// When set, share card is shown for this specific activity (tapped from Activity list).
    @State private var selectedSessionForShare: SessionRecord? = nil
    @State private var supportFeedbackRoute: CampaignSupportFeedbackRoute?
    @AppStorage("showCampaignDemoController") private var showCampaignDemoController = false
    @State private var showDemoConfigSheet = false
    @State private var replayRequested = false
    @State private var demoSaveVideo = false
    @State private var replaySourceSessionID: UUID?
    @State private var demoAccessMessage: String?
    @State private var pendingDemoLaunchConfiguration: DemoSessionLaunchConfiguration?
    @State private var demoPresentationSnapshot: CampaignDetailPresentation?
    @State private var activeDemoLaunchConfiguration: DemoSessionLaunchConfiguration?
    @State private var awaitingDemoSummary = false
    @State private var demoSummaryItem: EndSessionSummaryItem?
    @State private var pendingDemoSummaryItem: EndSessionSummaryItem?
    @Namespace private var mapNamespace

    init(campaignID: UUID, store: CampaignV2Store) {
        self.campaignID = campaignID
        self.store = store
        _model = StateObject(wrappedValue: CampaignDetailModel(campaignID: campaignID))
    }

    private static let campaignFeedbackQuickSuggestions: [String] = [
        "Bad data quality",
        "Houses not showing",
        "Houses not saving",
        "Polygon/bbox mismatch"
    ]

    private var presentation: CampaignDetailPresentation? {
        if activeDemoLaunchConfiguration != nil, let demoPresentationSnapshot {
            return demoPresentationSnapshot
        }
        guard let campaign = hook.item else { return nil }
        return CampaignDetailPresentation(
            campaign: campaign,
            sessions: model.campaignActivities,
            fieldLeads: model.campaignLeads,
            addressStatuses: effectiveAddressStatuses,
            currentHomeCount: model.campaignHomeCount
        )
    }

    private var effectiveAddressStatuses: [String: AddressStatus] {
        guard let campaign = hook.item else { return model.addressStatuses }
        return CampaignCompletionShowcase.completedAddressStatuses(
            for: campaign,
            overlaidOn: model.addressStatuses
        )
    }

    private var effectiveProgressValue: Double? {
        guard let campaign = hook.item else { return nil }
        if CampaignCompletionShowcase.isJustSoldLivingCourt(campaign.name) ||
            presentation?.isJustListedMearnsDemo == true {
            return presentation?.progressValue
        }
        return CampaignDetailPresentation.verifiedProgress(
            homeCount: model.campaignHomeCount, statuses: model.addressStatuses,
            statusesLoaded: model.addressStatusesLoaded, activitiesLoaded: model.activityDataVerified,
            hasRecordedDoors: model.campaignActivities.contains { $0.doorsCount > 0 })
    }

    private var effectiveCampaignLeads: [FieldLead] {
        if CampaignCompletionShowcase.isJustSoldLivingCourt(hook.item?.name ?? ""),
           let syntheticLeads = presentation?.syntheticLeads,
           !syntheticLeads.isEmpty {
            return syntheticLeads
        }
        return model.campaignLeads
    }

    private var effectiveCampaignLeadsCount: Int {
        if CampaignCompletionShowcase.isJustSoldLivingCourt(hook.item?.name ?? "") {
            return presentation?.leads ?? 12
        }
        return model.campaignLeadsCount
    }

    private var shouldShowFullDemoStatsCard: Bool {
        presentation?.isJustListedMearnsDemo == true
    }

    private func openDemoController() {
        guard showCampaignDemoController else { return }
        guard sessionManager.sessionId == nil, !sessionManager.isEndingSession else {
            demoAccessMessage = "End your current session before starting a demo recording."
            return
        }
        guard hook.item != nil else {
            demoAccessMessage = "This campaign is still loading. \(hook.error ?? "Try again once the campaign name appears.")"
            return
        }
        HapticManager.medium()
        demoSaveVideo = false
        replaySourceSessionID = nil
        showDemoConfigSheet = true
    }

    private var demoCampaignOptions: [CampaignV2] {
        let combined = store.campaigns + (hook.item.map { [$0] } ?? [])
        var seen = Set<UUID>()
        return combined.filter { seen.insert($0.id).inserted }
    }

    private var sessionBoundaryCoordinates: [CLLocationCoordinate2D] {
        let validBoundary = model.territoryBoundary.filter(CLLocationCoordinate2DIsValid)
        if !validBoundary.isEmpty {
            return validBoundary
        }
        return model.mapCenter.map { [$0] } ?? []
    }

    /// Placeholder for share card when no session has ended yet (e.g. opened from Campaign Details).
    private var placeholderShareCardData: SessionSummaryData {
        SessionSummaryData(
            distance: 0,
            time: 0,
            goalType: .knocks,
            goalAmount: 0,
            pathCoordinates: [],
            renderedPathSegments: nil,
            completedCount: 0,
            conversationsCount: 0,
            startTime: nil
        )
    }
    
    private var campaignContent: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                // Header
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Text(hook.item?.name ?? "Loading...")
                            .font(.heading)
                            .foregroundColor(.text)
                            .padding(.vertical, 8)
                            .contentShape(Rectangle())
                            .onTapGesture(count: 3) {
                                openDemoController()
                            }
                        
                        Spacer()

                        if hook.item != nil {
                            Button {
                                HapticManager.light()
                                guard let campaign = hook.item else { return }
                                let leads = model.campaignLeadsCount
                                let sessions = model.activityCount
                                Task { @MainActor in
                                    let feedbackRoute = await CampaignFeedbackDiagnostics.build(
                                        campaign: campaign,
                                        leadsCount: leads,
                                        activitySessionsCount: sessions
                                    )
                                    supportFeedbackRoute = feedbackRoute
                                }
                            } label: {
                                Text("Feedback")
                                    .font(.label)
                                    .fontWeight(.medium)
                                    .foregroundColor(.accent)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 6)
                                    .background(
                                        Capsule()
                                            .fill(Color.bgSecondary)
                                    )
                                    .overlay(
                                        Capsule()
                                            .stroke(
                                                Color.accent.opacity(colorScheme == .dark ? 0.6 : 0.35),
                                                lineWidth: 1
                                            )
                                    )
                                    .clipShape(Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                    }


                    
                    if let campaign = hook.item {
                        Text("Created \(campaign.createdAt, formatter: dateFormatter)")
                            .font(.flyrCaption)
                            .foregroundColor(.muted)
                    }
                }

                if shouldShowOnboardingDemoNudge {
                    onboardingDemoNudge
                }
                
                CampaignProgressSection(progress: effectiveProgressValue)

                // Map Section - 3D Campaign Map (MapFeaturesService + MapLayerManager)
                VStack(alignment: .leading, spacing: 12) {
                    Text("Campaign Area")
                        .font(.subheading)
                        .foregroundColor(.text)
                    
                    ZStack {
                        CampaignAreaPreview(
                            campaign: hook.item,
                            center: model.mapCenter,
                            territoryBoundary: model.territoryBoundary
                        )
                        .frame(height: 260)
                        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                        .matchedGeometryEffect(id: "map", in: mapNamespace, isSource: !isMapFullscreen)
                        
                        // Fullscreen trigger
                        Button(action: {
                            HapticManager.medium()
                            MapOpenTrace.begin(campaign: campaignID.uuidString)
                            isMapFullscreen = true
                        }) {
                            Color.clear
                                .contentShape(Rectangle())
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .disabled(!CampaignAreaPreview.hasMapData(campaign: hook.item, center: model.mapCenter, territoryBoundary: model.territoryBoundary))
                        
                        if CampaignAreaPreview.hasMapData(campaign: hook.item, center: model.mapCenter, territoryBoundary: model.territoryBoundary) {
                            VStack {
                                Spacer()
                                HStack {
                                    Spacer()
                                    Image(systemName: "arrow.up.left.and.arrow.down.right")
                                        .font(.flyrCaption)
                                        .foregroundColor(.white)
                                        .padding(8)
                                        .background(Color.black.opacity(0.5))
                                        .clipShape(Circle())
                                }
                                .padding(8)
                            }
                        }
                    }
                }
                .fullScreenCover(isPresented: $isMapFullscreen) {
                    FullscreenMapView(
                        campaignID: campaignID,
                        namespace: mapNamespace,
                        isSource: true,
                        onClose: { isMapFullscreen = false }
                    )
                }
                
                if hook.item != nil {
                    CampaignAnalyticsSection(
                        activitiesLoaded: model.activitiesLoaded,
                        presentation: presentation,
                        shouldShowFullDemoStatsCard: shouldShowFullDemoStatsCard,
                        hasNoActivities: model.campaignActivities.isEmpty
                    )
                }

                CampaignOfflineAvailabilitySection(campaignID: campaignID)
                
                CampaignLeadsSection(
                    effectiveCampaignLeads: effectiveCampaignLeads,
                    effectiveCampaignLeadsCount: effectiveCampaignLeadsCount,
                    leadsLoaded: model.leadsLoaded,
                    isLeadsExpanded: $isLeadsExpanded,
                    campaignOutreachMode: $campaignOutreachMode,
                    selectedLead: $selectedLead
                )
                .onChange(of: isLeadsExpanded) { _, expanded in
                    if expanded {
                        Task { await model.loadLeadsIfNeeded() }
                    }
                }

                CampaignAddressesSection(
                    campaign: hook.item,
                    isAddressesExpanded: $isAddressesExpanded,
                    showFullAddressesSheet: $showFullAddressesSheet
                )

                CampaignActivitySection(
                    campaignActivities: model.campaignActivities,
                    activityCount: model.activityCount,
                    activitiesLoaded: model.activitiesLoaded,
                    isActivityExpanded: $isActivityExpanded,
                    selectedSessionForShare: $selectedSessionForShare
                )
                .onChange(of: isActivityExpanded) { _, expanded in
                    if expanded && !model.activitiesLoaded {
                        Task {
                            await model.refreshCampaignActivities()
                        }
                    }
                }

                // Session Share Card (underneath Addresses)
                Button(action: { showShareCardView = true }) {
                    Label("Session Share Card", systemImage: "square.and.arrow.up")
                        .font(.label)
                        .fontWeight(.medium)
                        .foregroundColor(.flyrPrimary)
                        .frame(maxWidth: .infinity)
                        .frame(height: 48)
                        .background(Color.bgSecondary)
                        .cornerRadius(12)
                }
                .buttonStyle(.plain)
                .padding(.top, 16)
                
                    if showCampaignDemoController {
                        Button {
                            openDemoController()
                        } label: {
                            Label("Demo Controller", systemImage: "video.fill")
                                .font(.caption.weight(.semibold))
                                .foregroundColor(.muted)
                                .padding(.horizontal, 14)
                                .padding(.vertical, 10)
                                .background(Color.bgSecondary, in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .accessibilityHint("Configure and start a demo recording")
                    }

                Spacer(minLength: 100) // Space for button
            }
            .padding()
        }
    }

    private var campaignNavigation: some View {
        campaignContent
        .navigationTitle("Campaign Details")
        .navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: 0) {
                Divider()
                Button(action: {
                    HapticManager.medium()
                    uiState.selectCampaign(
                        id: campaignID,
                        name: hook.item?.name,
                        boundaryCoordinates: sessionBoundaryCoordinates
                    )
                    uiState.selectedTabIndex = 1
                }) {
                    Text("Start Session")
                        .font(.label)
                        .fontWeight(.medium)
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity)
                        .frame(height: 50)
                        .background(Color.accent)
                        .cornerRadius(12)
                }
                .padding()
            }
            .background(Color.bg)
        }
    }

    private var campaignPresentations: some View {
        campaignNavigation
        .fullScreenCover(isPresented: Binding(
            get: { showShareCardView || selectedSessionForShare != nil },
            set: { if !$0 { showShareCardView = false; selectedSessionForShare = nil } }
        ), onDismiss: {
            if replayRequested {
                replayRequested = false
                demoSaveVideo = true
                showDemoConfigSheet = true
            }
        }) {
            ShareActivityGateView(
                data: effectiveShareCardData(selectedSession: selectedSessionForShare),
                sessionID: selectedSessionForShare?.id,
                campaignMapSnapshot: nil,
                onCreateReplay: hook.item == nil || sessionManager.sessionId != nil || sessionManager.isEndingSession ? nil : {
                    replayRequested = true
                    replaySourceSessionID = selectedSessionForShare?.id
                    showShareCardView = false
                    selectedSessionForShare = nil
                },
                onDismiss: {
                    showShareCardView = false
                    selectedSessionForShare = nil
                }
            )
        }
        .sheet(item: $campaignOutreachMode) { mode in
            ContactCallQueueView(leads: effectiveCampaignLeads, mode: mode)
        }
        .sheet(isPresented: $showFullAddressesSheet) {
            if let campaign = hook.item {
                FullAddressesSheet(addresses: campaign.addresses)
            }
        }
        .alert("Demo Controller", isPresented: Binding(
            get: { demoAccessMessage != nil },
            set: { if !$0 { demoAccessMessage = nil } }
        )) {
            Button("OK", role: .cancel) { demoAccessMessage = nil }
        } message: {
            Text(demoAccessMessage ?? "")
        }
        .sheet(isPresented: $showDemoConfigSheet, onDismiss: {
            guard let configuration = pendingDemoLaunchConfiguration else { return }
            pendingDemoLaunchConfiguration = nil
            awaitingDemoSummary = true
            demoPresentationSnapshot = presentation
            activeDemoLaunchConfiguration = configuration
        }) {
            DemoSessionConfigSheet(
                campaigns: demoCampaignOptions,
                defaultCampaignID: hook.item?.id ?? campaignID,
                saveVideo: demoSaveVideo,
                recordedSessionID: replaySourceSessionID,
                onStart: { configuration in
                    pendingDemoLaunchConfiguration = configuration
                    showDemoConfigSheet = false
                }
            )
        }
        .fullScreenCover(item: $activeDemoLaunchConfiguration, onDismiss: {
            guard let summary = pendingDemoSummaryItem else { return }
            pendingDemoSummaryItem = nil
            demoSummaryItem = summary
        }) { configuration in
            CampaignMapView(
                campaignId: configuration.campaign.id.uuidString,
                showPreSessionStartButton: false,
                demoLaunchConfiguration: configuration,
                onDismissFromMap: { activeDemoLaunchConfiguration = nil }
            )
        }
        .fullScreenCover(item: $demoSummaryItem) { item in
            ShareActivityGateView(
                data: item.data,
                sessionID: item.sessionID,
                campaignMapSnapshot: item.campaignMapSnapshot
            ) {
                demoSummaryItem = nil
                awaitingDemoSummary = false
                sessionManager.pendingSessionSummary = nil
                sessionManager.pendingSessionSummarySessionId = nil
            }
        }
        .sheet(isPresented: $isStatusSheetPresented) {
            if let addressId = selectedAddressId {
                StatusPickerSheet(
                    addressLabel: selectedAddressLabel,
                    currentStatus: effectiveAddressStatuses[addressId] ?? .none,
                    onSelect: { status in
                        handleStatusSelected(addressId: addressId, newStatus: status)
                    }
                )
            }
        }
    }

    var body: some View {
        campaignPresentations
        .onAppear {
            print("📱 [DETAIL DEBUG] NewCampaignDetailView appeared for campaign ID: \(campaignID)")
            hook.load(id: campaignID, store: store)
            OfflinePreloadCoordinator.shared.pauseForForegroundWork(
                reason: "campaign_details", campaignId: campaignID.uuidString, resumeDelaySeconds: 10
            )
            OfflinePreloadCoordinator.shared.requireLocalCampaigns([campaignID])
            Task {
                await onboardingDemo.load()
                await campaignDownloadService.refreshState(campaignId: campaignID.uuidString)
                await model.refreshCampaignDetailData()
            }
        }
        .onChange(of: hook.item) { _, campaign in
            if let campaign = campaign {
                print("📱 [DETAIL DEBUG] Campaign loaded: '\(campaign.name)'")
                print("📱 [DETAIL DEBUG] Campaign progress: \(Int(campaign.progress * 100))%")
                print("📱 [DETAIL DEBUG] Campaign addresses: \(campaign.addresses.count)")
                model.prepareMap(for: campaign)
                Task {
                    await model.refreshTerritoryBoundary(for: campaign.id)
                }
                Task {
                    await campaignDownloadService.refreshState(campaignId: campaignID.uuidString)
                    await model.refreshCampaignDetailData()
                }
            }
        }
        .onChange(of: sessionManager.pendingSessionSummary) { _, summary in
            guard awaitingDemoSummary, let summary else { return }
            let sessionID = sessionManager.pendingSessionSummarySessionId
            pendingDemoSummaryItem = EndSessionSummaryItem(
                data: summary,
                sessionID: sessionID,
                campaignMapSnapshot: SessionManager.lastEndedSummaryMapSnapshot
            )
            activeDemoLaunchConfiguration = nil
            sessionManager.pendingSessionSummary = nil
            sessionManager.pendingSessionSummarySessionId = nil
        }
        .onChange(of: sessionManager.sessionId) { _, _ in
            routeActiveCampaignSessionToRecordTabIfNeeded()
        }
        .onChange(of: sessionManager.campaignId) { _, _ in
            routeActiveCampaignSessionToRecordTabIfNeeded()
        }
        .onReceive(NotificationCenter.default.publisher(for: .sessionEnded)) { _ in
            Task { await model.refreshCampaignDetailData() }
        }
        .onReceive(NotificationCenter.default.publisher(for: .leadSavedFromSession)) { _ in
            Task { await model.refreshCampaignDetailData() }
        }
        .navigationDestination(item: $supportFeedbackRoute) { route in
            SupportChatView(
                initialDraftMessage: route.draft,
                quickSuggestions: Self.campaignFeedbackQuickSuggestions,
                hiddenAttachmentPayload: route.hiddenAttachmentPayload
            )
        }
        .navigationDestination(item: $selectedLead) { lead in
            LeadDetailView(
                lead: lead,
                onConnectCRM: {},
                onLeadUpdated: { updated in
                    handleLeadUpdated(updated)
                }
            )
        }
    }
    
    private var dateFormatter: DateFormatter {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        return formatter
    }

    private var shouldShowOnboardingDemoNudge: Bool {
        onboardingDemo.shouldShowPanel && onboardingDemo.state?.seededCampaignId == campaignID
    }

    private var onboardingDemoNudge: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "map.fill")
                .font(.system(size: 16, weight: .bold))
                .foregroundStyle(Color.red)
                .frame(width: 22)

            VStack(alignment: .leading, spacing: 4) {
                Text("Starter campaign")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(Color.text)
                Text("Tap homes to see status colors, check sample leads, then start a session when you are ready.")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Color.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer()

            Button("Got it") {
                Task { await onboardingDemo.markComplete("open_starter_campaign") }
            }
            .font(.system(size: 13, weight: .bold))
            .foregroundStyle(Color.red)
        }
        .padding(14)
        .background(Color.red.opacity(0.09))
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    // MARK: - Status Picker Handlers
    
    private func handleAddressTapped(addressId: String) {
        if let address = hook.item?.addresses.first(where: { $0.id.uuidString == addressId }) {
            selectedAddressId = addressId
            selectedAddressLabel = address.address
            isStatusSheetPresented = true
            print("📋 [STATUS] Address tapped: \(address.address) (ID: \(addressId))")
        } else {
            print("⚠️ [STATUS] Address not found: \(addressId)")
        }
    }
    
    private func handleStatusSelected(addressId: String, newStatus: AddressStatus) {
        guard let addressUUID = UUID(uuidString: addressId) else {
            print("❌ [STATUS] Invalid address ID: \(addressId)")
            return
        }
        
        Task {
            do {
                try await model.updateStatus(addressID: addressUUID, status: newStatus)
                print("✅ [STATUS] Status updated: \(addressId) -> \(newStatus.rawValue)")
            } catch {
                print("❌ [STATUS] Error updating status: \(error)")
            }
        }
    }

    private func handleLeadUpdated(_ updatedLead: FieldLead) {
        model.updateLead(updatedLead)
        selectedLead = updatedLead
    }

    private func effectiveShareCardData(selectedSession: SessionRecord?) -> SessionSummaryData {
        if let selectedSession, let presentation {
            return presentation.shareCardData(for: selectedSession)
        }
        if let presentation {
            return presentation.defaultShareCardData
        }
        return placeholderShareCardData
    }

    private func routeActiveCampaignSessionToRecordTabIfNeeded() {
        // The fullscreen map already owns this session. Switching tabs here
        // constructs a second map beneath it during activation.
        guard !isMapFullscreen,
              sessionManager.sessionId != nil,
              !sessionManager.isDemoSession,
              sessionManager.campaignId == campaignID else {
            return
        }

        uiState.selectCampaign(
            id: campaignID,
            name: hook.item?.name,
            boundaryCoordinates: sessionBoundaryCoordinates
        )
        uiState.selectedTabIndex = 1
    }
    
}

// MARK: - Preview

#Preview {
    let store = CampaignV2Store.shared
    let mockCampaign = CampaignV2.mockCampaigns[0]
    store.append(mockCampaign)
    
    return NavigationStack {
        NewCampaignDetailView(campaignID: mockCampaign.id, store: store)
    }
}
