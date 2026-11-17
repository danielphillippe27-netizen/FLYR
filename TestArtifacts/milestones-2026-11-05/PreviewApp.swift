import SwiftUI
@main struct MilestonePreviewApp: App {
    var body: some Scene {
        WindowGroup { PreviewScreen() }
    }
}
struct PreviewScreen: View {
    @State private var stage = Int(ProcessInfo.processInfo.environment["MILESTONE_STAGE"] ?? "0") ?? 0
    @State private var replay = UUID()
    private var milestone: SessionMilestone { SessionMilestone.allCases[stage] }
    var body: some View {
        ZStack {
            Color(red: 0.12, green: 0.14, blue: 0.17).ignoresSafeArea()
            VStack(alignment: .leading, spacing: 24) {
                Text("WOLFGRID / MILESTONES").font(.system(size: 12, weight: .bold, design: .monospaced)).tracking(2).foregroundStyle(.white.opacity(0.6))
                Text("MAKE EVERY\nDOOR COUNT.").font(.system(size: 36, weight: .black)).fontWidth(.condensed).foregroundStyle(.white)
                Spacer()
                SessionMilestoneCard(milestone: milestone, current: milestone.rawValue, target: 100, metric: ProcessInfo.processInfo.environment["MILESTONE_METRIC"] ?? "doors")
                    .frame(maxWidth: ProcessInfo.processInfo.environment["MILESTONE_NARROW"] == "1" ? 280 : .infinity)
                    .environment(\.dynamicTypeSize, ProcessInfo.processInfo.environment["MILESTONE_LARGE"] == "1" ? .accessibility1 : .large)
                    .id(replay)
                Spacer()
                HStack {
                    ForEach(Array(SessionMilestone.allCases.enumerated()), id: \.offset) { index, item in
                        Button("\(item.rawValue)%") { stage = index; replay = UUID() }
                            .font(.system(size: 12, weight: .bold, design: .monospaced))
                            .padding(.vertical, 14).frame(maxWidth: .infinity)
                            .background(stage == index ? Color.red : Color.white.opacity(0.1), in: Capsule())
                    }
                }.foregroundStyle(.white)
                Button("REPLAY ANIMATION") { replay = UUID() }.font(.caption.bold()).frame(maxWidth: .infinity).foregroundStyle(.white.opacity(0.6))
            }.padding(20).padding(.vertical, 24)
        }
        .task {
            guard ProcessInfo.processInfo.environment["MILESTONE_AUTOPLAY"] == "1" else { return }
            for index in 0..<5 {
                try? await Task.sleep(for: .seconds(index == 0 ? 1 : 3))
                stage = index
                replay = UUID()
            }
        }
    }
}
