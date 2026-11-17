import SwiftUI

// MARK: - Primary Button Style
struct PrimaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.label)
            .foregroundColor(.white)
            .padding(.vertical, 12)
            .padding(.horizontal, 24)
            .frame(minWidth: 44, minHeight: 44)
            .background(Color.accent)
            .cornerRadius(6) // 4-6pt radii per spec
            .modifier(ButtonPressFeedback(
                isPressed: configuration.isPressed,
                pressedOpacity: 0.8
            ))
    }
}

// MARK: - Secondary Button Style
struct SecondaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.label)
            .foregroundColor(.accent)
            .padding(.vertical, 12)
            .padding(.horizontal, 24)
            .frame(minWidth: 44, minHeight: 44)
            .background(Color.clear)
            .overlay(
                RoundedRectangle(cornerRadius: 6)
                    .stroke(Color.accent, lineWidth: 2)
            )
            .modifier(ButtonPressFeedback(
                isPressed: configuration.isPressed,
                pressedOpacity: 0.8
            ))
    }
}

// MARK: - Destructive Button Style
struct DestructiveButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.label)
            .foregroundColor(.white)
            .padding(.vertical, 12)
            .padding(.horizontal, 24)
            .frame(minWidth: 44, minHeight: 44)
            .background(Color.error)
            .cornerRadius(6)
            .modifier(ButtonPressFeedback(
                isPressed: configuration.isPressed,
                pressedOpacity: 0.8
            ))
    }
}

// MARK: - Ghost Button Style (minimal, text-only)
struct GhostButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.label)
            .foregroundColor(.accent)
            .padding(.vertical, 8)
            .padding(.horizontal, 16)
            .frame(minWidth: 44, minHeight: 44)
            .modifier(ButtonPressFeedback(
                isPressed: configuration.isPressed,
                pressedOpacity: 0.6
            ))
    }
}

// Shared feedback keeps all four styles consistent without changing their actions.
private struct ButtonPressFeedback: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isEnabled) private var isEnabled

    let isPressed: Bool
    let pressedOpacity: Double

    func body(content: Content) -> some View {
        content
            .contentShape(Rectangle())
            .scaleEffect(isEnabled && isPressed && !reduceMotion ? 0.95 : 1)
            .opacity(isEnabled ? (isPressed ? pressedOpacity : 1) : 0.5)
            .animation(reduceMotion ? nil : .microInteraction, value: isPressed)
            // Observe the native press instead of adding a competing tap recognizer.
            .onChange(of: isPressed) { _, pressed in
                guard pressed, isEnabled else { return }
                HapticManager.lightImpact()
            }
    }
}

// MARK: - View Extensions
extension View {
    /// Primary button with accent background
    func primaryButton() -> some View {
        self.buttonStyle(PrimaryButtonStyle())
    }
    
    /// Secondary button with accent border
    func secondaryButton() -> some View {
        self.buttonStyle(SecondaryButtonStyle())
    }
    
    /// Destructive button with error background
    func destructiveButton() -> some View {
        self.buttonStyle(DestructiveButtonStyle())
    }
    
    /// Ghost button - minimal text-only style
    func ghostButton() -> some View {
        self.buttonStyle(GhostButtonStyle())
    }
}
