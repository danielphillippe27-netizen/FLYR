import SwiftUI
import UIKit
import Supabase

struct SettingsView: View {
    @AppStorage("sessionMilestonesEnabled") private var sessionMilestonesEnabled = true
    @AppStorage("stormMapsEnabled") private var stormMapsEnabled = false
    @AppStorage("farmsEnabled") private var farmsEnabled = false
    @AppStorage("showCampaignDemoController") private var showCampaignDemoController = false
    @StateObject private var vm = SettingsViewModel()
    @StateObject private var auth = AuthManager.shared
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject var uiState: AppUIState
    @EnvironmentObject var entitlementsService: EntitlementsService

    @State private var showPaywall = false
    @State private var followUpBossKey: String = ""
    @State private var excludeWeekends: Bool = false
    @State private var darkMode: Bool = true
    @State private var showDeleteAccountConfirm = false
    @State private var isDeletingAccount = false
    @State private var deleteAccountError: String?
    @State private var calendarMessage: String?
    @State private var showMapInfoSheet = false

    private func betaLabel(_ title: String) -> some View {
        HStack(spacing: 8) {
            Text(title)
            Text("BETA")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.orange)
                .padding(.horizontal, 6)
                .padding(.vertical, 3)
                .background(.orange.opacity(0.12), in: Capsule())
        }
        .accessibilityElement(children: .combine)
    }

    private var appVersionText: String {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "1"
        return "\(version) (\(build))"
    }
    
    var body: some View {
        NavigationStack {
            Form {
                if let user = auth.user {
                    // Profile Section
                    profileSection(user: user)
                    FieldSalesWorkspaceSettings()
                    Section("Business Card") {
                        NavigationLink { BusinessCardEditorView() } label: {
                            Label("My Business Card", systemImage: "person.crop.rectangle")
                        }
                    }
                    
                    Section("Activity") {
                        NavigationLink { YouStatsView() } label: {
                            Label("Stats", systemImage: "chart.bar.fill")
                        }
                    }

                    // Integrations Section
                    integrationsSection

                    // Challenges
                    challengesSection

                    // Calendar
                    calendarSection
                    
                    // Streak Settings
                    streakSettingsSection
                    
                    WorkspaceCoverageSettingsSection()
                    FieldSalesWorkspaceSettings()

                    Section {
                        Toggle(isOn: $farmsEnabled) {
                            betaLabel("Farm")
                        }
                    }

                    Section {
                        Toggle(isOn: $stormMapsEnabled) {
                            betaLabel("Storms")
                        }
                    } header: {
                        Text("Campaign Maps")
                    } footer: {
                        Text("Show the Storms button when creating a campaign. Find recent hail storms, select a weather area, or draw your own. Workspace Storm Maps access is required.")
                    }

                    Section {
                        Toggle("Milestone Celebrations", isOn: $sessionMilestonesEnabled)
                    } header: {
                        Text("Session Goals")
                    } footer: {
                        Text("Celebrate 25%, 50%, 75%, 90%, and completion of your session target. Respects Reduce Motion. No sound.")
                    }

                    // Appearance
                    appearanceSection

                    // Apple Health
                    appleHealthSection
                    
                    Section {
                        Toggle("Show Demo Controller", isOn: $showCampaignDemoController)
                    } header: {
                        Text("Demo Videos")
                    } footer: {
                        Text("Show a small Demo Controller button at the bottom of campaign details to create demo videos.")
                    }

                    // App Info
                    appInfoSection
                } else {
                    Section {
                        Text("Please sign in to view settings")
                            .foregroundColor(.muted)
                    }
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .task {
                if let userID = auth.user?.id {
                    await vm.loadSettings(for: userID)
                    // Initialize local state from loaded settings
                    if let settings = vm.settings {
                        followUpBossKey = settings.follow_up_boss_key ?? ""
                        excludeWeekends = settings.exclude_weekends
                        darkMode = settings.dark_mode
                    }
                    vm.refreshStepsIfEnabled()
                }
            }
            .onChange(of: vm.settings) { _, newSettings in
                if let settings = newSettings {
                    followUpBossKey = settings.follow_up_boss_key ?? ""
                    excludeWeekends = settings.exclude_weekends
                    darkMode = settings.dark_mode
                }
            }
            .onAppear {
                if let userID = auth.user?.id {
                    Task { await vm.loadProfile(userID: userID) }
                }
            }
            .sheet(isPresented: $showPaywall) {
                PaywallView()
            }
            .sheet(isPresented: $showMapInfoSheet) {
                MapGestureInfoSheet()
            }
            .confirmationDialog(
                "Delete Account?",
                isPresented: $showDeleteAccountConfirm,
                titleVisibility: .visible
            ) {
                Button("Delete Account", role: .destructive) {
                    Task { await deleteAccount() }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("This permanently removes your WolfGrid account from Supabase and cannot be undone.")
            }
            .alert(
                "Delete Account Failed",
                isPresented: Binding(
                    get: { deleteAccountError != nil },
                    set: { if !$0 { deleteAccountError = nil } }
                )
            ) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(deleteAccountError ?? "")
            }
            .alert(
                "Calendar",
                isPresented: Binding(
                    get: { calendarMessage != nil },
                    set: { if !$0 { calendarMessage = nil } }
                )
            ) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(calendarMessage ?? "")
            }
        }
    }
    
    // MARK: - Profile Section

    private func profileSection(user: AppUser) -> some View {
        Section {
            NavigationLink(destination: ProfileView()) {
                HStack(spacing: 16) {
                    Group {
                        if let photoURL = user.photoURL {
                            AsyncImage(url: photoURL) { phase in
                                switch phase {
                                case .success(let image):
                                    image
                                        .resizable()
                                        .scaledToFill()
                                case .failure, .empty:
                                    Image(systemName: "person.circle.fill")
                                        .font(.system(size: 50))
                                        .foregroundColor(.muted)
                                @unknown default:
                                    Image(systemName: "person.circle.fill")
                                        .font(.system(size: 50))
                                        .foregroundColor(.muted)
                                }
                            }
                            .frame(width: 60, height: 60)
                            .clipShape(Circle())
                        } else {
                            Circle()
                                .fill(Color.bgSecondary)
                                .frame(width: 60, height: 60)
                                .overlay(
                                    Image(systemName: "person.circle.fill")
                                        .font(.system(size: 50))
                                        .foregroundColor(.muted)
                                )
                        }
                    }

                    VStack(alignment: .leading, spacing: 4) {
                        Text(vm.profile?.displayName ?? user.displayName ?? user.email)
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundColor(.text)

                        Text("WolfGrid™ Pro")
                            .font(.system(size: 13))
                            .foregroundColor(.info)

                        if let settings = vm.settings,
                           let memberSince = settings.formattedMemberSince {
                            Text("Member for \(memberSince)")
                                .font(.system(size: 12))
                                .foregroundColor(.muted)
                        }
                    }

                    Spacer()
                }
                .padding(.vertical, 8)
            }
        } header: {
            Text("Profile")
        }
    }
    
    // MARK: - Integrations Section
    
    private var integrationsSection: some View {
        Section {
            if entitlementsService.canUsePro {
                NavigationLink(destination: IntegrationsView()) {
                    integrationsRowContent
                }
            } else {
                Button {
                    showPaywall = true
                } label: {
                    integrationsRowContent
                }
                .foregroundColor(.text)
            }
        } header: {
            Text("Integrations")
        } footer: {
            Text("Connect your CRM to automatically sync leads from WolfGrid")
        }
    }

    private var integrationsRowContent: some View {
        HStack {
            Image(systemName: "link.circle.fill")
                .foregroundColor(.info)
            Text("CRM Integrations")
        }
    }

    // MARK: - Challenges Section

    private var challengesSection: some View {
        Section {
            NavigationLink(destination: ChallengesHomeView()) {
                HStack {
                    Image(systemName: "flag.fill")
                        .foregroundColor(.info)
                    Text("Challenges")
                        .foregroundColor(.text)
                }
            }
        } header: {
            Text("Challenges")
        }
    }

    // MARK: - Calendar Section

    private var calendarSection: some View {
        Section {
            Button {
                openAppleCalendar()
            } label: {
                HStack {
                    Image(systemName: "apple.logo")
                        .foregroundColor(.text)
                    Text("Apple Calendar")
                        .foregroundColor(.text)
                }
            }

            Button {
                openGoogleCalendar()
            } label: {
                HStack {
                    Image(systemName: "calendar")
                        .foregroundColor(.info)
                    Text("Google Calendar")
                        .foregroundColor(.text)
                }
            }
        } header: {
            Text("Calendar")
        } footer: {
            Text("Open your preferred calendar app here instead of from the contact card.")
        }
    }

    private func openAppleCalendar() {
        guard let url = URL(string: "calshow:\(Date().timeIntervalSinceReferenceDate)") else {
            calendarMessage = "Unable to open Apple Calendar."
            return
        }
        UIApplication.shared.open(url)
    }

    private func openGoogleCalendar() {
        let appURL = URL(string: "googlecalendar://")
        let webURL = URL(string: "https://calendar.google.com/calendar/u/0/r")

        if let appURL, UIApplication.shared.canOpenURL(appURL) {
            UIApplication.shared.open(appURL)
            return
        }

        if let webURL {
            UIApplication.shared.open(webURL)
            return
        }

        calendarMessage = "Unable to open Google Calendar."
    }
    
    // MARK: - Streak Settings Section
    
    private var streakSettingsSection: some View {
        Section {
            Toggle("Exclude Weekends from Streak", isOn: $excludeWeekends)
                .onChange(of: excludeWeekends) { _, newValue in
                    saveExcludeWeekends(newValue)
                }
        } header: {
            Text("Streak Settings")
        }
    }
    
    // MARK: - Appearance Section
    
    private var appearanceSection: some View {
        Section {
            Picker("Appearance", selection: $darkMode) {
                Label("Light", systemImage: "sun.max.fill")
                    .tag(false)
                Label("Dark", systemImage: "moon.fill")
                    .tag(true)
            }
            .pickerStyle(.segmented)
            .onChange(of: darkMode) { _, newValue in
                saveDarkMode(newValue)
            }
        } header: {
            Text("Appearance")
        }
    }

    // MARK: - Apple Health Section

    private var appleHealthSection: some View {
        Section {
            Toggle(isOn: Binding(
                get: { vm.syncSteps },
                set: { newValue in
                    vm.syncSteps = newValue
                    vm.toggleHealthSync(newValue)
                }
            )) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Sync Steps")
                    Text("Show today's steps in the app.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            if vm.syncSteps {
                HStack {
                    Text("Today")
                    Spacer()
                    if vm.isLoadingSteps {
                        ProgressView()
                    } else if let steps = vm.todaySteps {
                        Text("\(steps)")
                            .monospacedDigit()
                    } else {
                        Text("—")
                            .foregroundStyle(.secondary)
                    }
                }

                Button("Refresh Steps") {
                    vm.refreshStepsIfEnabled()
                }
            }

            if let err = vm.healthError {
                Text(err)
                    .font(.caption)
                    .foregroundStyle(.red)
            }
        } header: {
            Text("Apple Health")
        }
    }
    
    // MARK: - App Info Section
    
    private var appInfoSection: some View {
        Section {
            HStack {
                Text("Version")
                Spacer()
                Text(appVersionText)
                    .foregroundColor(.muted)
            }

            Button("Terms of Use (EULA)") {
                openExternalURL("https://www.apple.com/legal/internet-services/itunes/dev/stdeula/")
            }

            Button("Privacy Policy") {
                openExternalURL("https://wolfgrid.app/privacy")
            }

            Button("Info / how to use map") {
                showMapInfoSheet = true
            }

            NavigationLink("Feedback", destination: SupportChatView())

            Button(role: .destructive) {
                showDeleteAccountConfirm = true
            } label: {
                if isDeletingAccount {
                    HStack(spacing: 8) {
                        ProgressView()
                            .controlSize(.small)
                        Text("Deleting Account...")
                    }
                } else {
                    Text("Delete Account")
                }
            }
            .disabled(isDeletingAccount)
            
            Button(role: .destructive) {
                Task {
                    await auth.signOut()
                    dismiss()
                }
            } label: {
                Text("Log Out")
            }
        } header: {
            Text("App Info")
        }
    }
    
    // MARK: - Save Methods
    
    private func saveFollowUpBossKey() {
        guard let userID = auth.user?.id else { return }
        Task {
            await vm.updateSetting(userID: userID, key: "follow_up_boss_key", value: followUpBossKey.isEmpty ? NSNull() : followUpBossKey)
        }
    }
    
    private func saveExcludeWeekends(_ value: Bool) {
        guard let userID = auth.user?.id else { return }
        Task {
            await vm.updateSetting(userID: userID, key: "exclude_weekends", value: value)
        }
    }
    
    private func saveDarkMode(_ value: Bool) {
        guard let userID = auth.user?.id else { return }
        Task {
            // Update the app's appearance immediately
            await uiState.updateAppearancePreference(userID: userID, isDarkMode: value)
            // Also save via view model (for consistency)
            await vm.updateSetting(userID: userID, key: "dark_mode", value: value)
        }
    }

    private func openExternalURL(_ raw: String) {
        guard let url = URL(string: raw) else { return }
        Task {
            await UIApplication.shared.open(url)
        }
    }

    @MainActor
    private func deleteAccount() async {
        guard !isDeletingAccount else { return }
        isDeletingAccount = true
        deleteAccountError = nil
        defer { isDeletingAccount = false }

        do {
            try await AccessAPI.shared.deleteCurrentAccount()
            await auth.signOut()
            dismiss()
        } catch {
            deleteAccountError = error.localizedDescription
        }
    }
}


private struct WorkspaceCoverageSettingsSection: View {
    @ObservedObject private var workspace = WorkspaceContext.shared
    @State private var settings: WorkspaceCoverageSettings?
    @State private var saving = false
    @State private var message: String?

    var body: some View {
        Group {
            if workspace.role == "owner" || workspace.role == "admin" {
                Section {
                    Toggle("Prevent duplicate visits", isOn: Binding(
                        get: { settings?.enabled ?? false },
                        set: { enabled in Task { await save(enabled) } }
                    ))
                    .disabled(settings?.canManage != true || saving)
                    if let message { Text(message).font(.caption).foregroundStyle(.secondary) }
                } header: { Text("Shared team coverage") }
                footer: { Text("Off by default. Share visited homes across this workspace’s campaigns. Only owners and managers can change this or override a visited home.") }
            }
        }
        .task(id: workspace.workspaceId) {
            settings = nil
            message = nil
            guard let id = workspace.workspaceId else { return }
            do {
                let loaded: WorkspaceCoverageSettings = try await SupabaseManager.shared.client
                    .rpc("get_workspace_coverage_settings", params: ["p_workspace_id": id.uuidString]).execute().value
                guard workspace.workspaceId == id, !Task.isCancelled else { return }
                settings = loaded
            } catch { if workspace.workspaceId == id { message = "Shared coverage settings are unavailable." } }
        }
    }

    @MainActor private func save(_ enabled: Bool) async {
        guard let id = workspace.workspaceId, settings?.canManage == true, !saving else { return }
        saving = true
        defer { saving = false }
        do {
            let result: WorkspaceCoverageSettings = try await SupabaseManager.shared.client.rpc(
                "set_workspace_coverage", params: ["p_workspace_id": AnyCodable(id.uuidString), "p_enabled": AnyCodable(enabled)]
            ).execute().value
            guard workspace.workspaceId == id else { return }
            settings = result
            message = nil
        } catch { if workspace.workspaceId == id { message = "Could not save shared coverage. Please try again." } }
    }
}
