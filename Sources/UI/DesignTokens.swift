import SwiftUI

enum StudioStyle {
    static let panelWidth: CGFloat = 392
    static let panelHeight: CGFloat = 656
    static let cornerRadius: CGFloat = 14
    static let cardCornerRadius: CGFloat = 10
    static let pillCornerRadius: CGFloat = 7
    static let horizontalPadding: CGFloat = 12
}

struct GlassCardModifier: ViewModifier {
    var cornerRadius: CGFloat = StudioStyle.cardCornerRadius
    var padding: CGFloat = 8

    func body(content: Content) -> some View {
        content
            .padding(padding)
            .background(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(Color.primary.opacity(0.045))
            )
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.75)
            )
    }
}

extension View {
    func studioCard(cornerRadius: CGFloat = StudioStyle.cardCornerRadius, padding: CGFloat = 8) -> some View {
        modifier(GlassCardModifier(cornerRadius: cornerRadius, padding: padding))
    }
}

struct StudioIconButtonStyle: ButtonStyle {
    var isActive: Bool = false
    var activeTint: Color = .accentColor

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(isActive ? activeTint : Color.secondary)
            .frame(width: 26, height: 24)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(
                        isActive
                            ? activeTint.opacity(0.16)
                            : Color.primary.opacity(configuration.isPressed ? 0.12 : 0.05)
                    )
            )
            .overlay(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .strokeBorder(
                        isActive ? activeTint.opacity(0.35) : Color.primary.opacity(0.08),
                        lineWidth: 0.6
                    )
            )
            .scaleEffect(configuration.isPressed ? 0.96 : 1.0)
            .animation(.easeOut(duration: 0.1), value: configuration.isPressed)
    }
}

struct StudioPillButtonStyle: ButtonStyle {
    var isSelected: Bool
    var tint: Color = .accentColor
    var horizontalPadding: CGFloat = 8
    var verticalPadding: CGFloat = 4

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 11.5, weight: isSelected ? .semibold : .medium))
            .foregroundStyle(isSelected ? Color.white : Color.primary.opacity(0.82))
            .padding(.horizontal, horizontalPadding)
            .padding(.vertical, verticalPadding)
            .background(
                RoundedRectangle(cornerRadius: StudioStyle.pillCornerRadius, style: .continuous)
                    .fill(
                        isSelected
                            ? tint
                            : Color.primary.opacity(configuration.isPressed ? 0.11 : 0.05)
                    )
            )
            .overlay(
                RoundedRectangle(cornerRadius: StudioStyle.pillCornerRadius, style: .continuous)
                    .strokeBorder(
                        isSelected ? tint.opacity(0.2) : Color.primary.opacity(0.08),
                        lineWidth: 0.6
                    )
            )
            .scaleEffect(configuration.isPressed ? 0.97 : 1.0)
            .animation(.easeOut(duration: 0.1), value: configuration.isPressed)
    }
}
