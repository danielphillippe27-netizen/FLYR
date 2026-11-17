import SwiftUI
extension Color { static let accent = Color.accentDefault }

@main
struct InteractionPreviewApp: App {
    var body: some Scene { WindowGroup { InteractionPreview() } }
}
struct InteractionPreview: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var count = 0
    @State private var selected = "None"
    private var large: Bool { CommandLine.arguments.contains("--large") }
    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                Text("\(selected): \(count)").accessibilityIdentifier("result")
                if CommandLine.arguments.contains("--shared") {
                    Button("Primary") { record("Primary") }.primaryButton()
                    Button("Secondary") { record("Secondary") }.secondaryButton()
                    Button("Destructive") { record("Destructive") }.destructiveButton()
                    Button("Ghost") { record("Ghost") }.ghostButton()
                    Button("Disabled") { record("Disabled") }.primaryButton().disabled(true)
                } else {
                    let layout = dynamicTypeSize >= .xxxLarge ? AnyLayout(VStackLayout(spacing: 12)) : AnyLayout(HStackLayout(spacing: 12))
                    layout {
                        SessionQuickActionButton(title: "Quick Start", systemImage: "bolt.fill", fill: Color(red: 0.88, green: 0.66, blue: 0.08), foreground: .black) { record("Quick Start") }
                        SessionQuickActionButton(title: "Networking", systemImage: "person.badge.plus", fill: Color(red: 0.10, green: 0.36, blue: 0.72)) { record("Networking") }
                        SessionQuickActionButton(title: "Join Session", systemImage: "person.2.fill", fill: Color(red: 0.06, green: 0.43, blue: 0.28)) { record("Join Session") }
                    }
                }
            }.padding(24)
        }
        .preferredColorScheme(large ? .dark : .light)
    }
    private func record(_ name: String) { selected = name; count += 1 }
}
