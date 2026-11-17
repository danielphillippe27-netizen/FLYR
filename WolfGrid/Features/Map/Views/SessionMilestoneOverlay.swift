import SwiftUI
import UIKit

/// Owns presentation independently of the map's heavy render tree.
struct SessionMilestoneOverlay: View {
    @ObservedObject var manager: SessionManager
    var isObstructed: Bool = false
    @AppStorage("sessionMilestonesEnabled") private var enabled = true
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var trackingKey: String?
    @State private var ledger: SessionMilestoneLedger?
    @State private var pending: SessionMilestone?
    @State private var displayed: SessionMilestone?
    @State private var displayedCount = 0
    @State private var displayedTarget = 0
    @State private var displayedMetric = ""

    private struct Snapshot: Equatable {
        let key: String?
        let target: Int
        let metric: String
        let progress: Double
        let active: Bool
    }
    private var snapshot: Snapshot {
        Snapshot(key: manager.sessionId?.uuidString ?? manager.startTime.map { "local-\($0.timeIntervalSince1970)" },
                 target: manager.goalAmount, metric: manager.goalType.rawValue,
                 progress: manager.goalProgressPercentage, active: manager.isActive)
    }
    private var blocked: Bool {
        isObstructed || manager.isPaused || manager.isEndingSession || scenePhase != .active || !enabled
    }
    private var presentationKey: String { "\(pending?.rawValue ?? 0)-\(blocked)-\(snapshot.key ?? "")" }
    private let storageKey = "wolfgrid.sessionMilestones.v1"

    var body: some View {
        ZStack {
            if let displayed, !blocked, manager.isActive {
                SessionMilestoneCard(milestone: displayed, current: displayedCount,
                                     target: displayedTarget, metric: displayedMetric)
                    .id(displayed)
                    .frame(maxWidth: 390)
                    .padding(.horizontal, 20)
                    .transition(reduceMotion ? .opacity : .asymmetric(
                        insertion: .move(edge: .top).combined(with: .opacity), removal: .opacity))
            }
        }
        // The entire bumper passes taps through to the map. No invisible touch shield.
        .allowsHitTesting(false)
        .onChange(of: snapshot, initial: true) { _, value in track(value) }
        .onChange(of: blocked) { _, value in
            if value, let displayed {
                if enabled { pending = maxMilestone(pending, displayed) }
                self.displayed = nil
            }
            if !enabled { pending = nil }
        }
        .task(id: presentationKey) {
            guard !blocked, pending != nil else { return }
            // Let result-entry dismissal and its own haptic finish first.
            do { try await Task.sleep(for: .milliseconds(650)) } catch { return }
            guard !Task.isCancelled, !blocked, let next = pending else { return }
            pending = nil
            // A corrected result may have reduced progress while a sheet was open.
            guard manager.goalProgressPercentage >= Double(next.rawValue) / 100 else { return }
            displayedCount = manager.goalCurrentValue
            displayedTarget = manager.goalAmount
            displayedMetric = manager.goalType.progressMetricLabel
            withAnimation(reduceMotion ? .easeOut(duration: 0.15) : .spring(response: 0.4, dampingFraction: 0.85)) {
                displayed = next
            }
            if !reduceMotion {
                if next == .complete {
                    UINotificationFeedbackGenerator().notificationOccurred(.success)
                } else {
                    UIImpactFeedbackGenerator(style: next.rawValue >= 75 ? .rigid : .medium)
                        .impactOccurred(intensity: next.rawValue >= 75 ? 0.9 : 0.65)
                }
            }
            UIAccessibility.post(notification: .announcement,
                                 argument: "\(next.rawValue) percent. \(next.headline.replacingOccurrences(of: "\n", with: " ")) \(manager.goalRemainingAmount) \(displayedMetric) remaining.")
        }
        .task(id: displayed) {
            guard displayed != nil else { return }
            do { try await Task.sleep(for: .seconds(UIAccessibility.isVoiceOverRunning ? 6 : 3.5)) } catch { return }
            withAnimation(.easeOut(duration: 0.25)) { displayed = nil }
        }
    }

    private func maxMilestone(_ lhs: SessionMilestone?, _ rhs: SessionMilestone) -> SessionMilestone {
        guard let lhs else { return rhs }
        return lhs.rawValue > rhs.rawValue ? lhs : rhs
    }

    private func track(_ value: Snapshot) {
        guard value.active, value.target > 0, let key = value.key else {
            pending = nil
            displayed = nil
            trackingKey = nil
            ledger = nil
            return
        }
        var saved = UserDefaults.standard.dictionary(forKey: storageKey) as? [String: Data] ?? [:]
        if trackingKey != key {
            trackingKey = key
            pending = nil
            displayed = nil
            ledger = saved[key].flatMap { try? JSONDecoder().decode(SessionMilestoneLedger.self, from: $0) }
                ?? SessionMilestoneLedger(target: value.target, metric: value.metric, progress: value.progress)
        }
        guard var updated = ledger else { return }
        let editedTarget = updated.target != value.target || updated.metric != value.metric
        if editedTarget { pending = nil; displayed = nil }
        let next = updated.advance(target: value.target, metric: value.metric, progress: value.progress)
        guard updated.highest != ledger?.highest || editedTarget || saved[key] == nil else { return }
        ledger = updated
        saved[key] = try? JSONEncoder().encode(updated)
        // Bounded local history. Session UUIDs isolate accounts and offline sessions.
        if saved.count > 200 {
            for oldKey in saved.keys.sorted().filter({ $0 != key }).prefix(saved.count - 200) { saved.removeValue(forKey: oldKey) }
        }
        UserDefaults.standard.set(saved, forKey: storageKey)
        if enabled, let next { pending = maxMilestone(pending, next) }
    }
}
