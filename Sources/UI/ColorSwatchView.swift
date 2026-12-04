import SwiftUI

/// Compact mini-terminal color swatch displaying real background, foreground "Aa",
/// cursor accent bar, and 5 representative ANSI palette dots.
struct ColorSwatchView: View {
    let theme: GhosttyTheme

    var body: some View {
        let bg = theme.background.color
        let fg = theme.foreground.color
        let cursor = (theme.cursorColor ?? theme.foreground).color
        let borderColor = theme.isDark
            ? Color.white.opacity(0.18)
            : Color.black.opacity(0.16)

        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 2) {
                Text("Aa")
                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                    .foregroundStyle(fg)
                RoundedRectangle(cornerRadius: 1, style: .continuous)
                    .fill(cursor)
                    .frame(width: 2.5, height: 10)
                Spacer(minLength: 0)
            }

            HStack(spacing: 3) {
                ForEach(Array(theme.swatchAccents.enumerated()), id: \.offset) { _, accent in
                    Circle()
                        .fill(accent.color)
                        .frame(width: 4.5, height: 4.5)
                }
                Spacer(minLength: 0)
            }
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 4)
        .frame(width: 48, height: 32)
        .background(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(bg)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .strokeBorder(borderColor, lineWidth: 0.85)
        )
        .shadow(color: Color.black.opacity(theme.isDark ? 0.18 : 0.07), radius: 1.5, y: 0.5)
    }
}

/// Small dual-tone color indicator dot representing a split's independent theme override.
struct MiniThemeDot: View {
    let theme: GhosttyTheme

    var body: some View {
        ZStack {
            Circle()
                .fill(theme.background.color)
            Circle()
                .fill((theme.cursorColor ?? theme.foreground).color)
                .frame(width: 4, height: 4)
        }
        .frame(width: 10, height: 10)
        .overlay(
            Circle()
                .strokeBorder(
                    theme.isDark ? Color.white.opacity(0.35) : Color.black.opacity(0.28),
                    lineWidth: 0.8
                )
        )
    }
}
