import SwiftUI

struct ScopeBarView: View {
    @ObservedObject var controller: StudioController
    @State private var isTargetPickerExpanded: Bool = false

    private struct PrimaryScopeItem: Identifiable {
        let id: String
        let title: String
        let icon: String
        let scope: TargetScope
        let accessibilityID: String
    }

    private let primaryScopes: [PrimaryScopeItem] = [
        PrimaryScopeItem(
            id: "global",
            title: "全局",
            icon: "globe",
            scope: .global,
            accessibilityID: "studio.scope.global"
        ),
        PrimaryScopeItem(
            id: "frontWindow",
            title: "当前窗口",
            icon: "macwindow",
            scope: .frontWindow,
            accessibilityID: "studio.scope.frontWindow"
        ),
        PrimaryScopeItem(
            id: "selectedTab",
            title: "当前分页",
            icon: "menubar.rectangle",
            scope: .selectedTab,
            accessibilityID: "studio.scope.selectedTab"
        ),
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            // Primary Scope Pill Row (Global / Front Window / Selected Tab ONLY)
            HStack(spacing: 5) {
                ForEach(primaryScopes) { item in
                    let isSelected = (controller.selectedScope == item.scope)
                    Button {
                        controller.selectedScope = item.scope
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: item.icon)
                                .font(.system(size: 10.5, weight: .medium))
                            Text(item.title)
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(StudioPillButtonStyle(isSelected: isSelected, horizontalPadding: 6, verticalPadding: 5))
                    .accessibilityIdentifier(item.accessibilityID)
                    .accessibilityLabel(item.title)
                    .accessibilityValue(isSelected ? "selected" : "unselected")
                }
            }

            // Target Picker Toggle + Reset Override Row
            HStack(spacing: 6) {
                Button {
                    withAnimation(.easeInOut(duration: 0.16)) {
                        isTargetPickerExpanded.toggle()
                    }
                    if isTargetPickerExpanded {
                        controller.refreshGhosttyState()
                    }
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: isTargetPickerExpanded ? "chevron.down" : "chevron.right")
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(.secondary)
                            .frame(width: 10)

                        Text(targetSummaryTitle)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(.primary.opacity(0.88))
                            .lineLimit(1)

                        Spacer(minLength: 4)

                        if overrideTabCount > 0 {
                            Text("\(overrideTabCount) 独立色")
                                .font(.system(size: 9.5, weight: .semibold))
                                .foregroundStyle(.orange)
                                .lineLimit(1)
                                .fixedSize()
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1.5)
                                .background(Capsule().fill(Color.orange.opacity(0.14)))
                        }

                        Text("\(controller.windows.count) 窗 · \(totalTabCount) 页")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .fixedSize()
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5)
                    .background(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(Color.primary.opacity(isTargetPickerExpanded ? 0.08 : 0.04))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.6)
                    )
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("studio.scope.targetPickerToggle")
                .accessibilityLabel("选择具体窗口或分页")
                .accessibilityValue(isTargetPickerExpanded ? "expanded" : "collapsed")

                if !controller.selectedScope.isGlobal || controller.hasSurfaceThemeOverride() {
                    Button {
                        controller.resetTargetSurfaceTheme()
                    } label: {
                        HStack(spacing: 3) {
                            Image(systemName: "arrow.uturn.backward")
                                .font(.system(size: 9.5, weight: .semibold))
                            Text("恢复全局色")
                                .font(.system(size: 10.5, weight: .medium))
                                .lineLimit(1)
                                .fixedSize()
                        }
                        .foregroundStyle(
                            controller.hasSurfaceThemeOverride() ? Color.orange : Color.secondary
                        )
                        .padding(.horizontal, 7)
                        .padding(.vertical, 5)
                        .background(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .fill(
                                    controller.hasSurfaceThemeOverride()
                                        ? Color.orange.opacity(0.13)
                                        : Color.primary.opacity(0.045)
                                )
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .strokeBorder(
                                    controller.hasSurfaceThemeOverride()
                                        ? Color.orange.opacity(0.32)
                                        : Color.primary.opacity(0.08),
                                    lineWidth: 0.6
                                )
                        )
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("studio.button.resetSurfaceTheme")
                    .accessibilityLabel("恢复全局色")
                }
            }

            // Expandable Live Hierarchy Tree (Windows -> Tabs ONLY)
            if isTargetPickerExpanded {
                targetTreeDrawer
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
    }

    private var totalTabCount: Int {
        controller.windows.reduce(0) { $0 + $1.tabs.count }
    }

    private var overrideTabCount: Int {
        controller.windows
            .flatMap(\.tabs)
            .filter { controller.tabOverrideThemeName(for: $0) != nil }
            .count
    }

    private var targetSummaryTitle: String {
        switch controller.selectedScope {
        case .global:
            return "全局 · 所有窗口与新终端"
        case .frontWindow:
            if let win = controller.windows.first(where: \.isFront) ?? controller.windows.first {
                return "当前窗口 · \(win.displayName)"
            }
            return "当前窗口"
        case .selectedTab:
            if let win = controller.windows.first(where: \.isFront) ?? controller.windows.first,
               let tab = win.tabs.first(where: \.isSelected) ?? win.tabs.first {
                return "当前分页 · \(tab.displayName)"
            }
            return "当前分页"
        case .specificWindow(let winId):
            if let win = controller.windows.first(where: { $0.id == winId }) {
                return "窗口 · \(win.displayName)"
            }
            return "指定窗口"
        case .specificTab(let tabId):
            for win in controller.windows {
                if let tab = win.tabs.first(where: { $0.id == tabId }) {
                    return "分页 \(tab.index) · \(tab.displayName)"
                }
            }
            return "指定分页"
        }
    }

    private var drawerPreferredHeight: CGFloat {
        let rowCount = controller.windows.count + totalTabCount
        return min(120, CGFloat(max(rowCount, 1)) * 24.5 + 10)
    }

    @ViewBuilder
    private var targetTreeDrawer: some View {
        VStack(alignment: .leading, spacing: 4) {
            if !controller.ghosttyRunning || controller.windows.isEmpty {
                HStack(spacing: 6) {
                    Image(systemName: "terminal")
                        .foregroundStyle(.secondary)
                    Text(controller.ghosttyRunning ? "未检测到打开的 Ghostty 窗口" : "Ghostty 未运行")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                    Spacer()
                }
                .padding(.vertical, 6)
                .padding(.horizontal, 6)
            } else {
                ScrollView(.vertical, showsIndicators: true) {
                    VStack(alignment: .leading, spacing: 2.5) {
                        ForEach(Array(controller.windows.enumerated()), id: \.element.id) { wOffset, window in
                            let winIndex = wOffset + 1
                            windowRow(window: window, winIndex: winIndex)

                            ForEach(Array(window.tabs.enumerated()), id: \.element.id) { tOffset, tab in
                                let tabIndex = tOffset + 1
                                tabRow(tab: tab, winIndex: winIndex, tabIndex: tabIndex)
                            }
                        }
                    }
                    .padding(4)
                }
                .frame(height: drawerPreferredHeight)
            }
        }
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color.primary.opacity(0.04))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.09), lineWidth: 0.7)
        )
    }

    private func windowRow(window: GhosttyWindowInfo, winIndex: Int) -> some View {
        let isSelected = controller.selectedScope == .specificWindow(window.id)
        let overrideTheme = controller.windowOverrideTheme(for: window)

        return Button {
            controller.selectedScope = .specificWindow(window.id)
        } label: {
            HStack(spacing: 5) {
                Image(systemName: "macwindow")
                    .font(.system(size: 10.5))
                    .foregroundStyle(isSelected ? Color.white : Color.accentColor)
                Text("窗口 \(winIndex) · \(window.displayName)")
                    .font(.system(size: 11, weight: .semibold))
                    .lineLimit(1)
                if window.isFront {
                    Text("前窗")
                        .font(.system(size: 9, weight: .semibold))
                        .fixedSize()
                        .padding(.horizontal, 4)
                        .padding(.vertical, 1)
                        .background(
                            Capsule().fill(isSelected ? Color.white.opacity(0.22) : Color.accentColor.opacity(0.14))
                        )
                }
                Spacer(minLength: 4)

                if let overrideTheme {
                    HStack(spacing: 3) {
                        MiniThemeDot(theme: overrideTheme)
                        Text(overrideTheme.name)
                            .font(.system(size: 9, weight: .medium))
                            .lineLimit(1)
                            .frame(maxWidth: 82, alignment: .trailing)
                    }
                    .padding(.horizontal, 4)
                    .padding(.vertical, 1.5)
                    .background(
                        Capsule().fill(isSelected ? Color.white.opacity(0.18) : Color.primary.opacity(0.06))
                    )
                }

                Text("\(window.tabs.count) 页")
                    .font(.system(size: 10))
                    .foregroundStyle(isSelected ? Color.white.opacity(0.85) : Color.secondary)
                    .fixedSize()
            }
            .foregroundStyle(isSelected ? Color.white : Color.primary)
            .padding(.horizontal, 6)
            .padding(.vertical, 4)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(isSelected ? Color.accentColor : Color.clear)
            )
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("studio.target.window.\(winIndex)")
        .accessibilityLabel(
            "窗口 \(winIndex): \(window.displayName)"
                + (overrideTheme.map { " 独立主题 \($0.name)" } ?? "")
        )
    }

    private func tabRow(tab: GhosttyTabInfo, winIndex: Int, tabIndex: Int) -> some View {
        let isSelected = controller.selectedScope == .specificTab(tab.id)
        let overrideTheme = controller.tabOverrideTheme(for: tab)

        return Button {
            controller.selectedScope = .specificTab(tab.id)
        } label: {
            HStack(spacing: 5) {
                Image(systemName: "menubar.rectangle")
                    .font(.system(size: 10))
                    .foregroundStyle(isSelected ? Color.white : Color.secondary)
                Text("分页 \(tab.index) · \(tab.displayName)")
                    .font(.system(size: 10.5, weight: .medium))
                    .lineLimit(1)
                if tab.isSelected {
                    Text("当前")
                        .font(.system(size: 8.5, weight: .semibold))
                        .fixedSize()
                        .padding(.horizontal, 4)
                        .padding(.vertical, 1)
                        .background(
                            Capsule().fill(isSelected ? Color.white.opacity(0.22) : Color.primary.opacity(0.08))
                        )
                }
                Spacer(minLength: 4)

                if let overrideTheme {
                    HStack(spacing: 3) {
                        MiniThemeDot(theme: overrideTheme)
                        Text(overrideTheme.name)
                            .font(.system(size: 9, weight: .medium))
                            .lineLimit(1)
                            .frame(maxWidth: 88, alignment: .trailing)
                    }
                    .padding(.horizontal, 4)
                    .padding(.vertical, 1.5)
                    .background(
                        Capsule().fill(isSelected ? Color.white.opacity(0.18) : Color.primary.opacity(0.06))
                    )
                }
            }
            .foregroundStyle(isSelected ? Color.white : Color.primary.opacity(0.9))
            .padding(.leading, 18)
            .padding(.trailing, 6)
            .padding(.vertical, 3.5)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(isSelected ? Color.accentColor : Color.clear)
            )
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("studio.target.tab.\(winIndex).\(tabIndex)")
        .accessibilityLabel(
            "分页 \(tab.index): \(tab.displayName)"
                + (overrideTheme.map { " 独立主题 \($0.name)" } ?? "")
        )
    }
}
