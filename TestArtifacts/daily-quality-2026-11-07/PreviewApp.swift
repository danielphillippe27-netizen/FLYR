import SwiftUI

// Isolated UI harness: no app services, account, location, or network access.
extension Color { static let accent = Color.accentDefault }

@main
struct QualityPreviewApp: App {
    private var actionPreview: some View {
        let layout = CommandLine.arguments.contains("--large")
            ? AnyLayout(VStackLayout(spacing: 12))
            : AnyLayout(HStackLayout(spacing: 12))
        return layout {
            SessionQuickActionButton(title: "Quick Start", systemImage: "bolt.fill", fill: Color(red: 0.88, green: 0.66, blue: 0.08), foreground: .black) {}
            SessionQuickActionButton(title: "Networking", systemImage: "person.badge.plus", fill: Color(red: 0.10, green: 0.36, blue: 0.72)) {}
            SessionQuickActionButton(title: "Join Session", systemImage: "person.2.fill", fill: Color(red: 0.06, green: 0.43, blue: 0.28)) {}
        }
    }

    var body: some Scene {
        WindowGroup {
            ScrollView {
                VStack(spacing: 18) {
                    if CommandLine.arguments.contains("--actions") {
                        Text("Start Session").font(.title2.bold())
                        actionPreview
                    } else {
                    Text("Shared controls").font(.title2.bold())
                    Button("Continue") {}.primaryButton()
                    Button("Choose another farm") {}.secondaryButton()
                    Button("Delete draft") {}.destructiveButton()
                    Button("Cancel") {}.ghostButton()
                    Button("Unavailable") {}.primaryButton().disabled(true)
                    Button("A longer action label that should remain readable") {}.secondaryButton()
                    }
                }
                .padding(24)
                .frame(maxWidth: .infinity)
            }
            .environment(\.dynamicTypeSize, CommandLine.arguments.contains("--large") ? .accessibility3 : .large)
            .preferredColorScheme(CommandLine.arguments.contains("--dark") ? .dark : .light)
        }
    }
}
