import SwiftUI

struct ThemeListView: View {
    @ObservedObject var controller: StudioController
    @ObservedObject var keyboardBridge: PanelKeyboardBridge

    @State private var hoveredThemeID: String?
    @State private var highlightedIndex: Int?

    var body: some View {
        VStack(spacing: 8) {
            searchBar
            filterPillRow
            themeScrollList
        }
        .onChange(of: controller.filteredThemes.map(\.id)) { _, _ in
            highlightedIndex = nil
        }
        .onChange(of: keyboardBridge.moveDirectionCounter) { _, _ in
            handleKeyboardMove(delta: keyboardBridge.lastMoveDelta)
        }
        .onChange(of: keyboardBridge.commitCounter) { _, _ in
            handleKeyboardCommit()
        }
    }

    // MARK: - Search

    private var searchBar: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(.secondary)

            TextField("搜索 \(controller.allThemes.count) 款主题（如 Termius / Tokyo）…", text: $controller.searchQuery)
                .textFieldStyle(.plain)
                .font(.system(size: 12))
                .accessibilityIdentifier("studio.themes.search")
                .accessibilityLabel("搜索主题")

            if !controller.searchQuery.isEmpty {
                Button {
                    controller.searchQuery = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("studio.themes.search.clear")
                .accessibilityLabel("清空搜索")
            }
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 6)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color.primary.opacity(0.055))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.09), lineWidth: 0.7)
        )
    }

    // MARK: - Filter Pills

    private var filterPillRow: some View {
        HStack(spacing: 4) {
            ForEach(ThemeFilter.allCases) { filter in
                let isSelected = controller.activeFilter == filter
                let count = controller.themeCount(for: filter)

                Button {
                    highlightedIndex = nil
                    controller.activeFilter = filter
                } label: {
                    HStack(spacing: 3) {
                        Text(filter.displayTitle)
                            .lineLimit(1)
                        Text("\(count)")
                            .font(.system(size: 9.5, weight: .medium, design: .rounded))
                            .foregroundStyle(isSelected ? Color.white.opacity(0.86) : Color.secondary)
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(
                    StudioPillButtonStyle(
                        isSelected: isSelected,
                        horizontalPadding: 5,
                        verticalPadding: 4
                    )
                )
                .accessibilityIdentifier(filter.accessibilityIdentifier)
                .accessibilityLabel("\(filter.displayTitle) (\(count))")
                .accessibilityValue(isSelected ? "selected" : "unselected")
            }
        }
    }

    // MARK: - Theme List (Decisive Click-to-Switch, Visual Hover Only)

    private var themeScrollList: some View {
        let activeName = controller.activeThemeNameForCurrentScope()

        return ScrollViewReader { proxy in
            Group {
                if controller.filteredThemes.isEmpty {
                    emptyStateView
                } else {
                    ScrollView(.vertical, showsIndicators: true) {
                        LazyVStack(spacing: 4) {
                            ForEach(Array(controller.filteredThemes.enumerated()), id: \.element.id) { index, theme in
                                let isActive = (theme.name == activeName)
                                let isHighlighted = (highlightedIndex == index) || (hoveredThemeID == theme.id)
                                let isFav = controller.isFavorite(theme.name)

                                ThemeRowView(
                                    theme: theme,
                                    isActive: isActive,
                                    isHighlighted: isHighlighted,
                                    isFavorite: isFav,
                                    onCommit: {
                                        highlightedIndex = index
                                        controller.commitTheme(theme)
                                    },
                                    onToggleFavorite: {
                                        controller.toggleFavorite(theme.name)
                                    }
                                )
                                .id(theme.id)
                                .onHover { hovering in
                                    // Subtle visual row highlight ONLY — never mutates Ghostty!
                                    if hovering {
                                        hoveredThemeID = theme.id
                                    } else if hoveredThemeID == theme.id {
                                        hoveredThemeID = nil
                                    }
                                }
                            }
                        }
                        .padding(.vertical, 2)
                        .padding(.trailing, 2)
                    }
                    .onChange(of: highlightedIndex) { _, newIndex in
                        guard let idx = newIndex,
                              idx >= 0,
                              idx < controller.filteredThemes.count else { return }
                        let targetID = controller.filteredThemes[idx].id
                        withAnimation(.easeOut(duration: 0.12)) {
                            proxy.scrollTo(targetID, anchor: .center)
                        }
                    }
                }
            }
        }
    }

    private var emptyStateView: some View {
        VStack(spacing: 8) {
            Spacer()
            Image(systemName: controller.activeFilter == .favorites ? "star.slash" : "paintpalette")
                .font(.system(size: 24, weight: .light))
                .foregroundStyle(.secondary)
            Text(
                controller.activeFilter == .favorites && controller.searchQuery.isEmpty
                    ? "暂无收藏主题，点击星标即可收藏"
                    : "没有匹配「\(controller.searchQuery)」的主题"
            )
            .font(.system(size: 12))
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.center)
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Keyboard Navigation (Highlight only; Return commits)

    private func handleKeyboardMove(delta: Int) {
        let themes = controller.filteredThemes
        guard !themes.isEmpty else { return }

        if let current = highlightedIndex {
            highlightedIndex = max(0, min(themes.count - 1, current + delta))
        } else {
            highlightedIndex = delta >= 0 ? 0 : themes.count - 1
        }
    }

    private func handleKeyboardCommit() {
        let themes = controller.filteredThemes
        guard !themes.isEmpty else { return }
        let idx = highlightedIndex ?? 0
        guard idx >= 0, idx < themes.count else { return }
        controller.commitTheme(themes[idx])
    }
}

// MARK: - ThemeRowView

private struct ThemeRowView: View {
    let theme: GhosttyTheme
    let isActive: Bool
    let isHighlighted: Bool
    let isFavorite: Bool
    let onCommit: () -> Void
    let onToggleFavorite: () -> Void

    private var isTermiusTheme: Bool {
        theme.categoryTags.contains("Termius") || theme.name.localizedCaseInsensitiveContains("Termius")
    }

    var body: some View {
        HStack(spacing: 8) {
            Button(action: onCommit) {
                HStack(spacing: 9) {
                    ColorSwatchView(theme: theme)

                    VStack(alignment: .leading, spacing: 2.5) {
                        HStack(spacing: 4) {
                            Text(theme.name)
                                .font(.system(size: 12, weight: isActive ? .semibold : .medium))
                                .foregroundStyle(.primary)
                                .lineLimit(1)

                            if isTermiusTheme {
                                Text("Termius")
                                    .font(.system(size: 9, weight: .semibold))
                                    .foregroundStyle(Color(red: 0.13, green: 0.71, blue: 0.41))
                                    .lineLimit(1)
                                    .fixedSize()
                                    .padding(.horizontal, 4.5)
                                    .padding(.vertical, 1)
                                    .background(
                                        Capsule().fill(Color(red: 0.13, green: 0.71, blue: 0.41).opacity(0.14))
                                    )
                            } else if theme.source == .user {
                                Text("自定义")
                                    .font(.system(size: 9, weight: .semibold))
                                    .foregroundStyle(Color.accentColor)
                                    .lineLimit(1)
                                    .fixedSize()
                                    .padding(.horizontal, 4.5)
                                    .padding(.vertical, 1)
                                    .background(
                                        Capsule().fill(Color.accentColor.opacity(0.14))
                                    )
                            }
                        }

                        HStack(spacing: 5) {
                            Text(theme.isDark ? "深色" : "浅色")
                                .font(.system(size: 10))
                                .foregroundStyle(.secondary)
                            Text("·")
                                .font(.system(size: 10))
                                .foregroundStyle(.tertiary)
                            Text(theme.background.hexString)
                                .font(.system(size: 10, design: .monospaced))
                                .foregroundStyle(.secondary)

                            if isActive {
                                Text("当前")
                                    .font(.system(size: 9.5, weight: .semibold))
                                    .foregroundStyle(.green)
                            }
                        }
                    }

                    Spacer(minLength: 4)

                    if isActive {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 13.5))
                            .foregroundStyle(Color.accentColor)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("studio.theme.row.\(theme.name)")
            .accessibilityLabel(theme.name)
            .accessibilityValue(isActive ? "已启用" : (theme.isDark ? "深色" : "浅色"))

            // Favorite Star Button
            Button(action: onToggleFavorite) {
                Image(systemName: isFavorite ? "star.fill" : "star")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(isFavorite ? Color.yellow : Color.secondary.opacity(isHighlighted ? 0.85 : 0.45))
                    .frame(width: 24, height: 24)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(isFavorite ? "取消收藏" : "收藏主题")
            .accessibilityIdentifier("studio.theme.fav.\(theme.name)")
            .accessibilityLabel(isFavorite ? "取消收藏 \(theme.name)" : "收藏 \(theme.name)")
            .accessibilityValue(isFavorite ? "favorited" : "not_favorited")
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 5)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(
                    isActive
                        ? Color.accentColor.opacity(0.10)
                        : (isHighlighted ? Color.primary.opacity(0.065) : Color.primary.opacity(0.02))
                )
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(
                    isActive
                        ? Color.accentColor.opacity(0.35)
                        : Color.primary.opacity(isHighlighted ? 0.12 : 0.05),
                    lineWidth: isActive ? 0.95 : 0.7
                )
        )
    }
}
