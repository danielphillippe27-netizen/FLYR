import SwiftUI
import Supabase

struct FieldSalesWorkspaceSetting: Decodable {
    let enabled: Bool
    let can_manage: Bool
    let needs_setup: Bool
    let roofing_default: Bool

    var offersRoofingTypes: Bool { enabled && roofing_default }

    private static func cacheKey(user: UUID, workspace: UUID) -> String {
        "roofingAppointmentTypes.\(user).\(workspace)"
    }

    static func cachedRoofingTypes(user: UUID, workspace: UUID) -> Bool {
        UserDefaults.standard.bool(forKey: cacheKey(user: user, workspace: workspace))
    }

    static func load(user: UUID, workspace: UUID, enabled: Bool? = nil) async throws -> Self {
        struct Params: Encodable {
            let p_workspace: UUID
            let p_enabled: Bool?
        }
        let setting: Self = try await SupabaseManager.shared.client.rpc("field_sales_workspace_command",
            params: Params(p_workspace: workspace, p_enabled: enabled)).execute().value
        try Task.checkCancellation()
        UserDefaults.standard.set(setting.offersRoofingTypes, forKey: cacheKey(user: user, workspace: workspace))
        return setting
    }
}

struct FieldSalesWorkspaceSettings: View {
    @ObservedObject private var context = WorkspaceContext.shared
    @ObservedObject private var auth = AuthManager.shared

    var body: some View {
        if let workspace = context.workspaceId, let user = auth.user?.id {
            FieldSalesWorkspaceSettingContent(user: user, workspace: workspace).id("\(user):\(workspace)")
        }
    }
}

private struct FieldSalesWorkspaceSettingContent: View {
    let user: UUID
    let workspace: UUID
    @Environment(\.scenePhase) private var scene
    @State private var setting: FieldSalesWorkspaceSetting?
    @State private var saving = false
    @State private var requestID = UUID()
    @State private var error: String?

    var body: some View {
        Section("Workspace features") {
            if let setting {
                Toggle("Sales", isOn: Binding(
                    get: { setting.enabled },
                    set: { enabled in Task { await load(enabled) } }
                ))
                .disabled(saving || !setting.can_manage)

                if !setting.can_manage {
                    Text("A workspace owner or admin can change this setting.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                } else if setting.needs_setup {
                    NavigationLink("Set reporting currency and timezone") { FieldSalesRootView() }
                }
            } else if error == nil {
                ProgressView("Loading Sales setting…")
            }

            if let error {
                Text(error).font(.footnote).foregroundStyle(.secondary)
                Button("Retry Sales setting") { Task { await load() } }
            }
        }
        .task(id: scene) {
            if scene == .active || setting == nil { await load() }
        }
        .onReceive(NotificationCenter.default.publisher(for: .fieldSalesChanged)) { _ in
            Task { await load() }
        }
    }

    private func load(_ enabled: Bool? = nil) async {
        guard !saving, enabled == nil || setting?.can_manage == true else { return }
        let request = UUID()
        requestID = request
        let isSaving = enabled != nil
        if isSaving { saving = true }
        defer { if isSaving { saving = false } }
        error = nil
        do {
            let updated = try await FieldSalesWorkspaceSetting.load(user: user, workspace: workspace, enabled: enabled)
            guard requestID == request, !Task.isCancelled else { return }
            setting = updated
            if isSaving { NotificationCenter.default.post(name: .fieldSalesChanged, object: nil) }
        } catch {
            guard requestID == request, !Task.isCancelled else { return }
            self.error = isSaving ? "Couldn’t save the Sales setting." : "Couldn’t load the Sales setting."
        }
    }
}

struct FieldSessionSales: View {
    let sessionID: UUID
    @ObservedObject private var context = WorkspaceContext.shared
    @ObservedObject private var auth = AuthManager.shared

    var body: some View {
        if let workspace = context.workspaceId, let user = auth.user?.id {
            FieldSessionSalesContent(workspace: workspace, sessionID: sessionID)
                .id("\(user):\(workspace):\(sessionID)")
        }
    }
}

private struct FieldSessionSalesContent: View {
    let workspace: UUID
    let sessionID: UUID
    @Environment(\.scenePhase) private var scene
    @State private var revision = 0
    @State private var summary: Summary?

    private struct Summary: Decodable {
        let enabled: Bool
        let verified_sales: Int?
        let appointments_set: Int?
        let appointments_closed: Int?
        let currency: String?
        let value_minor: String?
        let value_scope: String?
    }

    private struct Params: Encodable {
        let p_workspace: UUID
        let p_session: UUID
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let summary, summary.enabled {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Session Sales").font(.headline)
                    LabeledContent("Appointments set", value: String(summary.appointments_set ?? 0))
                    LabeledContent("Appointments closed", value: String(summary.appointments_closed ?? 0))
                    LabeledContent("Verified sales", value: String(summary.verified_sales ?? 0))
                    if let value = summary.value_minor, let currency = summary.currency {
                        LabeledContent(summary.value_scope == "self" ? "Credited contract value" : "Verified contract value",
                                       value: FieldSalesService.money(value, currency: currency))
                    }
                }
                .font(.subheadline)
                .padding(16)
                .background(.quaternary, in: RoundedRectangle(cornerRadius: 16))
            }
        }
        .task(id: revision) {
            let updated: Summary? = try? await SupabaseManager.shared.client
                .rpc("field_sales_session_summary", params: Params(p_workspace: workspace, p_session: sessionID))
                .execute().value
            if !Task.isCancelled { summary = updated }
        }
        .onReceive(NotificationCenter.default.publisher(for: .fieldSalesChanged)) { _ in revision += 1 }
        .onChange(of: scene) { _, phase in if phase == .active { revision += 1 } }
    }
}
