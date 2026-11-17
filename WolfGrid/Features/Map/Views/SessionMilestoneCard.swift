import SwiftUI

/// Entirely native, finite motion: no video assets, timers, or continuous particle loop.
struct SessionMilestoneCard: View {
    let milestone: SessionMilestone
    let current: Int
    let target: Int
    let metric: String
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .title2) private var headlineSize: CGFloat = 27
    @State private var revealed = false
    @State private var swept = false
    private let red = Color(red: 1, green: 0.16, blue: 0.23)
    private var remaining: Int { max(0, target - current) }
    private var hero: String { milestone == .bringItHome ? "\(remaining)" : "\(milestone.rawValue)" }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 7) {
                Image(systemName: milestone == .complete ? "checkmark.seal.fill" : "bolt.fill")
                    .foregroundStyle(red)
                Text("WOLFGRID")
                    .tracking(2.5)
                    .foregroundStyle(.white.opacity(0.85))
                Spacer()
                Text(milestone == .complete ? "GOAL COMPLETE" : "\(milestone.rawValue)% UNLOCKED")
                    .foregroundStyle(.white.opacity(0.65))
                    .tracking(1)
            }
            .font(.system(size: 10, weight: .heavy, design: .monospaced))

            ViewThatFits(in: .horizontal) {
                HStack(alignment: .center, spacing: 16) {
                    heroNumber
                    headline.fixedSize(horizontal: true, vertical: true)
                }
                VStack(alignment: .leading, spacing: 8) {
                    heroNumber
                    headline
                }
            }

            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 5) {
                    ForEach(SessionMilestone.allCases) { stop in
                        Capsule()
                            .fill(stop.rawValue <= milestone.rawValue ? red : Color.white.opacity(0.13))
                            .frame(height: 5)
                            .scaleEffect(x: revealed ? 1 : 0.05, anchor: .leading)
                            .animation(reduceMotion ? nil : .easeOut(duration: 0.3).delay(Double(stop.rawValue) * 0.003), value: revealed)
                    }
                }
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .firstTextBaseline) {
                        footerCount.fixedSize()
                        Spacer(minLength: 8)
                        footerPrompt.fixedSize()
                    }
                    VStack(alignment: .leading, spacing: 6) {
                        footerCount
                        footerPrompt
                    }
                }
                .font(.caption.monospaced().weight(.bold))
                .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(22)
        .background {
            GeometryReader { geometry in
                ZStack {
                    Color(red: 0.055, green: 0.06, blue: 0.075)
                    // Slanted editorial panel behind the number, with a quiet oversized watermark.
                    Path { path in
                        path.move(to: .zero)
                        path.addLine(to: CGPoint(x: geometry.size.width * 0.51, y: 0))
                        path.addLine(to: CGPoint(x: geometry.size.width * 0.32, y: geometry.size.height))
                        path.addLine(to: CGPoint(x: 0, y: geometry.size.height))
                        path.closeSubpath()
                    }.fill(red.opacity(0.12))
                    if !reduceMotion {
                        Rectangle()
                            .fill(LinearGradient(colors: [.clear, .white.opacity(0.12), .clear], startPoint: .leading, endPoint: .trailing))
                            .frame(width: 75)
                            .rotationEffect(.degrees(18))
                            .offset(x: swept ? geometry.size.width : -geometry.size.width)
                    }
                    if milestone == .complete && !reduceMotion {
                        ForEach(0..<12) { index in
                            Capsule()
                                .fill(index.isMultiple(of: 3) ? Color.white : red)
                                .frame(width: 3, height: CGFloat(6 + index % 3 * 4))
                                .rotationEffect(.degrees(Double(index * 31)))
                                .offset(x: revealed ? cos(Double(index) * .pi / 6) * geometry.size.width * 0.47 : 0,
                                        y: revealed ? sin(Double(index) * .pi / 6) * geometry.size.height * 0.48 : 0)
                                .opacity(revealed ? 0 : 0.9)
                                .animation(.easeOut(duration: 1.1).delay(0.15), value: revealed)
                        }
                    }
                }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .strokeBorder(LinearGradient(colors: [red.opacity(0.8), .white.opacity(0.08), red.opacity(0.2)], startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1)
        }
        .shadow(color: .black.opacity(0.3), radius: 22, y: 10)
        .scaleEffect(revealed || reduceMotion ? 1 : 0.92)
        .opacity(revealed ? 1 : 0)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(milestone.rawValue) percent. \(milestone.headline.replacingOccurrences(of: "\n", with: " ")) \(current) of \(target) \(metric). \(remaining) remaining.")
        .accessibilityIdentifier("session.milestone.\(milestone.rawValue)")
        .task {
            withAnimation(reduceMotion ? .easeOut(duration: 0.15) : .spring(response: 0.42, dampingFraction: 0.76)) { revealed = true }
            withAnimation(.easeInOut(duration: 0.7).delay(0.2)) { swept = true }
        }
    }

    private var footerCount: some View {
        Text("\(current) / \(target) \(metric)")
            .foregroundStyle(.white.opacity(0.8))
            .fixedSize(horizontal: false, vertical: true)
    }

    private var footerPrompt: some View {
        Text(milestone == .complete ? "YOU DID THAT." : "KEEP GOING →")
            .foregroundStyle(red)
    }

    private var heroNumber: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(hero)
                    .font(.system(size: typeSize.isAccessibilitySize ? 72 : 86, weight: .black, design: .rounded))
                    .fontWidth(.compressed)
                    .tracking(-5)
                if milestone != .bringItHome {
                    Text("%")
                        .font(.system(size: 28, weight: .black, design: .rounded))
                }
            }
            .foregroundStyle(.white)
            .fixedSize()
            if milestone == .bringItHome {
                Text("\(metric.uppercased()) LEFT")
                    .font(.caption2.monospaced().weight(.heavy))
                    .tracking(1)
                    .foregroundStyle(red)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var headline: some View {
        Text(milestone.headline)
            .font(.system(size: headlineSize, weight: .black))
            .fontWidth(.condensed)
            .italic()
            .tracking(-0.8)
            .lineSpacing(-1)
            .foregroundStyle(.white)
            .fixedSize(horizontal: false, vertical: true)
    }
}

#Preview("Milestone collection") {
    ScrollView {
        VStack(spacing: 20) {
            ForEach(SessionMilestone.allCases) { milestone in
                SessionMilestoneCard(milestone: milestone, current: milestone.rawValue, target: 100, metric: "doors")
            }
        }.padding(20)
    }.background(Color.gray.opacity(0.15))
}
