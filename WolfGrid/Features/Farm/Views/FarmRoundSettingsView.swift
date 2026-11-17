import SwiftUI

struct FarmRoundSettingsView: View {
    @ObservedObject var viewModel: FarmDetailViewModel
    @Environment(\.dismiss) private var dismiss
    @State private var rounds: [FarmRoundRecord] = []
    @State private var error: String?
    @State private var loading = true
    @State private var saving = false
    @State private var confirmStart = false
    @State private var confirmUndo = false
    private var active: Int? { viewModel.farm?.activeCycleNumber }

    var body: some View {
        NavigationStack {
            List {
                Section("Round progress") {
                    if let active { Text("Current Round · \(active)").font(.headline) }
                    Text("Your home colours stay as you left them. Starting or ending a session never resets progress.")
                    if loading { ProgressView() }
                    else if let active, rounds.contains(where: { $0.id == active }) {
                        Button("Start a new round") { confirmStart = true }.disabled(saving)
                        if active > 1 { Button("Undo new round") { confirmUndo = true }.disabled(saving) }
                    } else { Text("Saved round unavailable. Refresh before starting a new session.") }
                    if let error { Text(error).foregroundStyle(.red) }
                    Button("Refresh") { Task { await load() } }.disabled(saving)
                }
                Section("History") {
                    ForEach(rounds.filter { $0.id < (active ?? 1) }) { round in
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Round \(round.id)").font(.headline)
                            Text("\(round.started_on ?? "Unknown start") – \(round.ends_on ?? round.closed_at.map { String($0.prefix(10)) } ?? "Open")")
                            let summary = viewModel.cycles.first { $0.cycleNumber == round.id }
                            Text("\(summary?.executedSessionCount ?? 0) sessions · \(summary?.doorsHitCount ?? 0) home visits")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    if rounds.filter({ $0.id < (active ?? 1) }).isEmpty { Text("Previous rounds will appear here.").foregroundStyle(.secondary) }
                }
            }
            .navigationTitle("Farm Settings")
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Done") { dismiss() }.disabled(saving) } }
            .alert("Start a new round?", isPresented: $confirmStart) {
                Button("Cancel", role: .cancel) {}
                Button("Start new round") { Task { await change(undo: false) } }
            } message: {
                Text("Visit progress and coverage colours start fresh today. Contacts, leads, appointments, notes, follow-ups, do-not-knock instructions, and previous visits are kept. Finish any open Farm session and sync your devices first.")
            }
            .alert("Restore the previous round?", isPresented: $confirmUndo) {
                Button("Cancel", role: .cancel) {}
                Button("Restore previous round") { Task { await change(undo: true) } }
            } message: { Text("Restore the previous colours and progress. This is only available before activity in the new round.") }
            .task { await load() }
        }
    }
    private func load() async {
        loading = true
        defer { loading = false }
        do { rounds = try await FarmCycleService.shared.fetchRounds(farmId: viewModel.farmId); error = nil }
        catch { self.error = "Could not load round history. Connect and retry." }
    }
    private func change(undo: Bool) async {
        guard let active else { return }
        guard SessionManager.shared.currentFarmExecutionContext?.farmId != viewModel.farmId else {
            error = "Finish the open Farm session before changing rounds."; return
        }
        saving = true
        defer { saving = false }
        do {
            try await FarmCycleService.shared.changeRound(farmId: viewModel.farmId, expected: active, undo: undo)
            await viewModel.loadFarmData()
            await load()
        } catch { self.error = error.localizedDescription }
    }
}
