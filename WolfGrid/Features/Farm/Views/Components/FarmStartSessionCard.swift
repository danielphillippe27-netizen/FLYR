import SwiftUI

struct FarmStartSessionCard: View {
    @Environment(\.isEnabled) private var isEnabled
    let onStart: () -> Void

    var body: some View {
        Button(action: onStart) {
            Text("Start Session")
                .font(.label)
                .foregroundStyle(.white)
                .padding(.vertical, 12)
                .frame(maxWidth: .infinity, minHeight: 50)
                .background(Color.accent.opacity(isEnabled ? 1 : 0.45))
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
    }
}
