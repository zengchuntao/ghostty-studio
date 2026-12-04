import SwiftUI

enum StudioTab: String, CaseIterable {
    case themes
    case fonts
}

/// Bridges local keyDown events from the non-activating NSPanel into SwiftUI views.
@MainActor
final class PanelKeyboardBridge: ObservableObject {
    @Published var moveDirectionCounter: Int = 0
    @Published var lastMoveDelta: Int = 0
    @Published var commitCounter: Int = 0
    @Published var activeTab: StudioTab = .themes

    func moveSelection(delta: Int) {
        guard activeTab == .themes else { return }
        lastMoveDelta = delta
        moveDirectionCounter &+= 1
    }

    func commitSelection() {
        guard activeTab == .themes else { return }
        commitCounter &+= 1
    }
}

struct StudioRootView: View {
    @ObservedObject var controller: StudioController
    @ObservedObject var keyboardBridge: PanelKeyboardBridge
    let onClose: () -> Void

    var body: some View {
        ZStack {
            VisualEffectBackground(
                material: .popover,
                blendingMode: .behindWindow,
                cornerRadius: StudioStyle.cornerRadius
            )

            VStack(spacing: 7) {
                headerRow
                    .fixedSize(horizontal: false, vertical: true)
                ScopeBarView(controller: controller)
                    .fixedSize(horizontal: false, vertical: true)
                modeSwitcher
                    .fixedSize(horizontal: false, vertical: true)

                Group {
                    switch keyboardBridge.activeTab {
                    case .themes:
                        ThemeListView(controller: controller, keyboardBridge: keyboardBridge)
                    case .fonts:
                        FontPanelView(controller: controller)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .clipped()
                .layoutPriority(1)

                footerBar
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, StudioStyle.horizontalPadding)
            .padding(.top, 9)
            .padding(.bottom, 8)
        }
        .clipShape(RoundedRectangle(cornerRadius: StudioStyle.cornerRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: StudioStyle.cornerRadius, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.14), lineWidth: 0.85)
        )
        .frame(
            minWidth: 360,
            idealWidth: StudioStyle.panelWidth,
            maxWidth: .infinity,
            minHeight: 520,
            idealHeight: StudioStyle.panelHeight,
            maxHeight: .infinity
        )
    }

    // MARK: - Header Row

    private var headerRow: some View {
        ZStack {
            // Drag area across the header so user can freely drag the floating panel
            PanelDragHandle()

            HStack(spacing: 7) {
                ZStack {
                    RoundedRectangle(cornerRadius: 6.5, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [
                                    Color(red: 0.13, green: 0.71, blue: 0.41),
                                    Color(red: 0.27, green: 0.66, blue: 0.98),
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .frame(width: 22, height: 22)
                    Image(systemName: "paintpalette.fill")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(.white)
                }

                VStack(alignment: .leading, spacing: 1) {
                    Text("Ghostty Studio")
                        .font(.system(size: 12.5, weight: .semibold))
                        .lineLimit(1)

                    HStack(spacing: 4) {
                        Circle()
                            .fill(controller.ghosttyRunning ? Color.green : Color.orange)
                            .frame(width: 5.5, height: 5.5)

                        Text(controller.statusMessage)
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.tail)
                            .accessibilityIdentifier("studio.status.label")
                            .accessibilityLabel(controller.statusMessage)
                            .accessibilityValue(controller.statusMessage)
                    }
                }

                Spacer(minLength: 4)

                // Refresh button
                Button {
                    controller.refreshGhosttyState()
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .buttonStyle(StudioIconButtonStyle())
                .help("刷新 Ghostty 窗口与主题列表")
                .accessibilityIdentifier("studio.button.refresh")
                .accessibilityLabel("刷新")

                // Pin / Detach toggle
                Button {
                    controller.isPinned.toggle()
                } label: {
                    Image(systemName: controller.isPinned ? "pin.fill" : "pin")
                }
                .buttonStyle(StudioIconButtonStyle(isActive: controller.isPinned, activeTint: .orange))
                .help(controller.isPinned ? "已固定面板（点击取消固定）" : "固定面板（可拖拽且点击外部不收起）")
                .accessibilityIdentifier("studio.button.pin")
                .accessibilityLabel(controller.isPinned ? "取消固定面板" : "固定面板")
                .accessibilityValue(controller.isPinned ? "pinned" : "unpinned")

                // Close button
                Button(action: onClose) {
                    Image(systemName: "xmark")
                }
                .buttonStyle(StudioIconButtonStyle())
                .help("关闭面板")
                .accessibilityIdentifier("studio.button.close")
                .accessibilityLabel("关闭")
            }
        }
        .frame(height: 30)
    }

    // MARK: - Mode Switcher

    private var modeSwitcher: some View {
        HStack(spacing: 4) {
            modePill(
                tab: .themes,
                title: "主题配色",
                icon: "paintpalette",
                identifier: "studio.tab.themes"
            )
            modePill(
                tab: .fonts,
                title: "字体排版",
                icon: "textformat.size",
                identifier: "studio.tab.fonts"
            )
        }
        .padding(3)
        .background(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(Color.primary.opacity(0.055))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.6)
        )
    }

    private func modePill(tab: StudioTab, title: String, icon: String, identifier: String) -> some View {
        let isSelected = keyboardBridge.activeTab == tab
        return Button {
            if keyboardBridge.activeTab != tab {
                keyboardBridge.activeTab = tab
            }
        } label: {
            HStack(spacing: 5) {
                Image(systemName: icon)
                    .font(.system(size: 11, weight: .semibold))
                Text(title)
                    .font(.system(size: 11.5, weight: isSelected ? .semibold : .medium))
            }
            .foregroundStyle(isSelected ? Color.white : Color.primary.opacity(0.82))
            .frame(maxWidth: .infinity)
            .padding(.vertical, 5)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(isSelected ? Color.accentColor : Color.clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(identifier)
        .accessibilityLabel(title)
        .accessibilityValue(isSelected ? "selected" : "unselected")
    }

    // MARK: - Footer

    private var footerBar: some View {
        HStack(spacing: 6) {
            Text("点击即生效 · ↑↓选择 · ↵确认 · Esc关闭")
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
                .lineLimit(1)
            Spacer()
            Text("⌥⇧G")
                .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 5)
                .padding(.vertical, 1.5)
                .background(RoundedRectangle(cornerRadius: 4, style: .continuous).fill(Color.primary.opacity(0.06)))
        }
        .padding(.top, 1)
    }
}
