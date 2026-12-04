import AppKit
import SwiftUI

@MainActor
private final class FontSearchModel: ObservableObject {
    @Published var query: String = ""
}

// MARK: - AX-Reliable Native Search Field

private final class AccessibleSearchTextFieldCell: NSTextFieldCell {
    override func setAccessibilityValue(_ accessibilityValue: Any?) {
        super.setAccessibilityValue(accessibilityValue)
        if let field = controlView as? AccessibleSearchTextField {
            field.notifyValueChanged((accessibilityValue as? String) ?? self.stringValue)
        }
    }
}

private final class AccessibleSearchTextField: NSTextField {
    override class var cellClass: AnyClass? {
        get { AccessibleSearchTextFieldCell.self }
        set {}
    }

    var isUpdatingFromSwiftUI = false
    var onValueChange: ((String) -> Void)?

    override var stringValue: String {
        didSet {
            if !isUpdatingFromSwiftUI, oldValue != stringValue {
                notifyValueChanged(stringValue)
            }
        }
    }

    override func setAccessibilityValue(_ accessibilityValue: Any?) {
        super.setAccessibilityValue(accessibilityValue)
        notifyValueChanged((accessibilityValue as? String) ?? self.stringValue)
    }

    func notifyValueChanged(_ newValue: String) {
        guard !isUpdatingFromSwiftUI else { return }
        onValueChange?(newValue)
    }
}

private struct NativeSearchField: NSViewRepresentable {
    @Binding var text: String
    let placeholder: String
    let fontSize: CGFloat
    let accessibilityIdentifier: String
    let accessibilityLabel: String

    func makeCoordinator() -> Coordinator {
        Coordinator(text: $text)
    }

    func makeNSView(context: Context) -> AccessibleSearchTextField {
        let field = AccessibleSearchTextField()
        field.isBordered = false
        field.isBezeled = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.font = .systemFont(ofSize: fontSize)
        field.textColor = .labelColor
        field.placeholderString = placeholder
        field.usesSingleLineMode = true
        field.lineBreakMode = .byTruncatingTail
        field.cell?.wraps = false
        field.cell?.isScrollable = true
        field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        field.setAccessibilityIdentifier(accessibilityIdentifier)
        field.setAccessibilityLabel(accessibilityLabel)
        field.setAccessibilityRole(.textField)
        field.delegate = context.coordinator

        let coordinator = context.coordinator
        field.onValueChange = { [weak coordinator] newValue in
            coordinator?.pushFromControl(newValue)
        }

        field.isUpdatingFromSwiftUI = true
        field.stringValue = text
        field.isUpdatingFromSwiftUI = false
        return field
    }

    func updateNSView(_ nsView: AccessibleSearchTextField, context: Context) {
        context.coordinator.textBinding = $text
        if nsView.stringValue != text {
            nsView.isUpdatingFromSwiftUI = true
            nsView.stringValue = text
            nsView.isUpdatingFromSwiftUI = false
        }
    }

    final class Coordinator: NSObject, NSTextFieldDelegate {
        var textBinding: Binding<String>

        init(text: Binding<String>) {
            self.textBinding = text
        }

        func controlTextDidChange(_ obj: Notification) {
            guard let field = obj.object as? NSTextField else { return }
            pushFromControl(field.stringValue)
        }

        func controlTextDidEndEditing(_ obj: Notification) {
            guard let field = obj.object as? NSTextField else { return }
            pushFromControl(field.stringValue)
        }

        func pushFromControl(_ newValue: String) {
            if Thread.isMainThread {
                if textBinding.wrappedValue != newValue {
                    textBinding.wrappedValue = newValue
                }
            } else {
                DispatchQueue.main.async { [weak self] in
                    guard let self else { return }
                    if self.textBinding.wrappedValue != newValue {
                        self.textBinding.wrappedValue = newValue
                    }
                }
            }
        }
    }
}

// MARK: - FontPanelView

struct FontPanelView: View {
    @ObservedObject var controller: StudioController
    @StateObject private var searchModel = FontSearchModel()

    @State private var draftFontSize: Double = 13.0
    @State private var draftThickenStrength: Double = 128.0
    @State private var hoveredFont: String?

    private struct ContrastPreset: Identifiable {
        let value: Double
        let label: String
        let identifier: String
        var id: String { identifier }
    }

    private let contrastPresets: [ContrastPreset] = [
        ContrastPreset(value: 1.1, label: "原色(1.1)", identifier: "studio.font.contrast.1.1"),
        ContrastPreset(value: 1.8, label: "均衡(1.8)", identifier: "studio.font.contrast.1.8"),
        ContrastPreset(value: 3.0, label: "增强(3.0)", identifier: "studio.font.contrast.3.0"),
        ContrastPreset(value: 4.5, label: "极高(4.5)", identifier: "studio.font.contrast.4.5"),
    ]

    private var filteredFonts: [String] {
        let query = searchModel.query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return controller.fonts }
        return controller.fonts.filter { $0.localizedCaseInsensitiveContains(query) }
    }

    private var currentActiveFontSize: Double {
        controller.activeFontSizeForCurrentScope()
    }

    var body: some View {
        ScrollView(.vertical, showsIndicators: true) {
            VStack(spacing: 6) {
                if !controller.selectedScope.isGlobal {
                    scopeBoundaryBanner
                }

                fontSizeCard
                highlightCrispnessCard
                termiusPolishCard
                fontSearchBar
                fontListRows
            }
            .padding(.trailing, 2)
            .padding(.bottom, 2)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear {
            syncDraftsFromController()
        }
        .onChange(of: controller.selectedScope) { _, _ in
            syncDraftsFromController()
        }
        .onChange(of: controller.committedTypography) { _, _ in
            syncDraftsFromController()
        }
        .onChange(of: controller.perSurfaceFontSizes) { _, _ in
            syncDraftsFromController()
        }
    }

    private func syncDraftsFromController() {
        draftFontSize = max(9.0, min(28.0, controller.activeFontSizeForCurrentScope()))
        draftThickenStrength = Double(controller.committedTypography.fontThickenStrength)
    }

    // MARK: - Honest Scope Boundary Banner

    private var scopeBoundaryBanner: some View {
        HStack(spacing: 5) {
            Image(systemName: "info.circle.fill")
                .font(.system(size: 10.5))
                .foregroundStyle(Color.accentColor)
            Text("字体样式与高亮渲染为全局热重载，字号支持按所选分页/窗口独立调整")
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(.primary.opacity(0.84))
                .lineLimit(1)
                .minimumScaleFactor(0.86)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4.5)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color.accentColor.opacity(0.10))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(Color.accentColor.opacity(0.24), lineWidth: 0.7)
        )
        .accessibilityIdentifier("studio.font.scopeNotice")
    }

    // MARK: - Font Size Control Card

    private var fontSizeCard: some View {
        VStack(spacing: 4) {
            HStack(spacing: 4) {
                Text("字号大小")
                    .font(.system(size: 11.5, weight: .semibold))
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                    .layoutPriority(2)

                Text(controller.selectedScope.shortLabel)
                    .font(.system(size: 9.5, weight: .medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1.5)
                    .background(Capsule().fill(Color.primary.opacity(0.06)))

                Spacer(minLength: 4)

                HStack(spacing: 4) {
                    Button {
                        controller.stepFontSize(by: -0.5)
                        syncDraftsFromController()
                    } label: {
                        Image(systemName: "minus")
                            .font(.system(size: 10.5, weight: .bold))
                            .frame(width: 24, height: 22)
                            .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Color.primary.opacity(0.065)))
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("studio.font.size.minus")
                    .accessibilityLabel("减小字号")

                    Text("\(TypographyConfig.formatFontSize(currentActiveFontSize)) pt")
                        .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                        .frame(minWidth: 46, minHeight: 22)
                        .padding(.horizontal, 4)
                        .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Color.primary.opacity(0.05)))
                        .accessibilityIdentifier("studio.font.size.value")
                        .accessibilityLabel("当前字号")
                        .accessibilityValue("\(TypographyConfig.formatFontSize(currentActiveFontSize)) pt")

                    Button {
                        controller.stepFontSize(by: 0.5)
                        syncDraftsFromController()
                    } label: {
                        Image(systemName: "plus")
                            .font(.system(size: 10.5, weight: .bold))
                            .frame(width: 24, height: 22)
                            .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Color.primary.opacity(0.065)))
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("studio.font.size.plus")
                    .accessibilityLabel("增大字号")

                    Button {
                        controller.resetTargetFontSize()
                        syncDraftsFromController()
                    } label: {
                        Text("重置")
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                            .padding(.horizontal, 7)
                            .frame(height: 22)
                            .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Color.primary.opacity(0.055)))
                    }
                    .buttonStyle(.plain)
                    .layoutPriority(2)
                    .accessibilityIdentifier("studio.font.size.reset")
                    .accessibilityLabel("重置字号")
                }
                .fixedSize(horizontal: true, vertical: false)
            }

            HStack(spacing: 8) {
                Text("9")
                    .font(.system(size: 9.5, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .fixedSize()

                Slider(
                    value: Binding(
                        get: { draftFontSize },
                        set: { newValue in
                            let snapped = (newValue * 2.0).rounded() / 2.0
                            draftFontSize = snapped
                            controller.applyFontSize(snapped, commit: false)
                        }
                    ),
                    in: 9...28,
                    step: 0.5,
                    onEditingChanged: { editing in
                        if !editing {
                            controller.applyFontSize(draftFontSize, commit: true)
                        }
                    }
                )
                .controlSize(.small)
                .accessibilityIdentifier("studio.font.size.slider")
                .accessibilityLabel("字号滑块")

                Text("28")
                    .font(.system(size: 9.5, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .fixedSize()
            }
        }
        .studioCard(padding: 7)
    }

    // MARK: - Font Highlight & Color Crispness Card

    private var highlightCrispnessCard: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 5) {
                Image(systemName: "sparkles")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(Color.accentColor)
                Text("字体高亮与通透度")
                    .font(.system(size: 11, weight: .semibold))
                    .lineLimit(1)
                Spacer()
            }

            // Bold Color Bright Toggle
            HStack {
                Text("粗体提亮 (bold-color)")
                    .font(.system(size: 11, weight: .medium))
                    .lineLimit(1)
                Spacer()
                Toggle(
                    "粗体提亮",
                    isOn: Binding(
                        get: { controller.committedTypography.boldColorBright },
                        set: { newValue in
                            var updated = controller.committedTypography
                            updated.boldColorBright = newValue
                            controller.applyTypography(updated)
                        }
                    )
                )
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.mini)
                .accessibilityIdentifier("studio.font.boldBright.toggle")
                .accessibilityLabel("粗体提亮 (bold-color)")
            }

            // Alpha Blending Linear-Corrected Toggle
            HStack {
                Text("彩字抗暗晕 (linear-corrected)")
                    .font(.system(size: 11, weight: .medium))
                    .lineLimit(1)
                Spacer()
                Toggle(
                    "彩字抗暗晕",
                    isOn: Binding(
                        get: { controller.committedTypography.alphaBlendingLinearCorrected },
                        set: { newValue in
                            var updated = controller.committedTypography
                            updated.alphaBlendingLinearCorrected = newValue
                            controller.applyTypography(updated)
                        }
                    )
                )
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.mini)
                .accessibilityIdentifier("studio.font.alphaLinear.toggle")
                .accessibilityLabel("彩字抗暗晕 (linear-corrected)")
            }

            // Minimum Contrast Presets
            VStack(alignment: .leading, spacing: 3.5) {
                HStack {
                    Text("对比度保真 (minimum-contrast)")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(.primary.opacity(0.86))
                        .lineLimit(1)
                    Spacer()
                    Text(TypographyConfig.formatMinimumContrast(controller.committedTypography.minimumContrast))
                        .font(.system(size: 10, weight: .semibold, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .fixedSize()
                }

                HStack(spacing: 4) {
                    ForEach(contrastPresets) { preset in
                        let isSelected = abs(controller.committedTypography.minimumContrast - preset.value) < 0.05
                        Button {
                            var updated = controller.committedTypography
                            updated.minimumContrast = preset.value
                            controller.applyTypography(updated)
                        } label: {
                            Text(preset.label)
                                .font(.system(size: 10, weight: isSelected ? .semibold : .medium))
                                .lineLimit(1)
                                .minimumScaleFactor(0.85)
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(
                            StudioPillButtonStyle(
                                isSelected: isSelected,
                                horizontalPadding: 3,
                                verticalPadding: 4
                            )
                        )
                        .accessibilityIdentifier(preset.identifier)
                        .accessibilityLabel("对比度 \(preset.label)")
                        .accessibilityValue(isSelected ? "selected" : "unselected")
                    }
                }
            }
        }
        .studioCard(padding: 7)
    }

    // MARK: - Termius Polish Card (Thicken + Line Height)

    private var termiusPolishCard: some View {
        VStack(alignment: .leading, spacing: 4.5) {
            // Font Thicken Toggle
            HStack {
                Text("字体加粗平滑 (font-thicken)")
                    .font(.system(size: 11, weight: .medium))
                    .lineLimit(1)
                Spacer()
                Toggle(
                    "字体加粗平滑",
                    isOn: Binding(
                        get: { controller.committedTypography.fontThicken },
                        set: { newValue in
                            var updated = controller.committedTypography
                            updated.fontThicken = newValue
                            controller.applyTypography(updated)
                        }
                    )
                )
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.mini)
                .accessibilityIdentifier("studio.font.thicken.toggle")
                .accessibilityLabel("字体加粗平滑")
            }

            // Font Thicken Strength Slider
            HStack(spacing: 7) {
                Text("平滑强度")
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                    .fixedSize()

                Slider(
                    value: $draftThickenStrength,
                    in: 0...255,
                    step: 1,
                    onEditingChanged: { editing in
                        if !editing {
                            var updated = controller.committedTypography
                            updated.fontThicken = true
                            updated.fontThickenStrength = Int(draftThickenStrength.rounded())
                            controller.applyTypography(updated)
                        }
                    }
                )
                .controlSize(.small)
                .opacity(controller.committedTypography.fontThicken ? 1.0 : 0.55)
                .accessibilityIdentifier("studio.font.thicken.strength")
                .accessibilityLabel("加粗平滑强度")

                Text("\(Int(draftThickenStrength.rounded()))")
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .frame(width: 26, alignment: .trailing)
            }

            Divider().opacity(0.45)

            // Line Height Presets
            VStack(alignment: .leading, spacing: 3.5) {
                Text("行高呼吸感 (adjust-cell-height)")
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(.primary.opacity(0.86))
                    .lineLimit(1)

                HStack(spacing: 4) {
                    ForEach(TypographyConfig.lineHeightPresets, id: \.self) { preset in
                        let isSelected = normalizedLineHeight(controller.committedTypography.adjustCellHeight) == preset
                        let meta = lineHeightMeta(for: preset)

                        Button {
                            var updated = controller.committedTypography
                            updated.adjustCellHeight = preset
                            controller.applyTypography(updated)
                        } label: {
                            Text(meta.label)
                                .font(.system(size: 10, weight: isSelected ? .semibold : .medium))
                                .lineLimit(1)
                                .minimumScaleFactor(0.85)
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(
                            StudioPillButtonStyle(
                                isSelected: isSelected,
                                horizontalPadding: 3,
                                verticalPadding: 4
                            )
                        )
                        .accessibilityIdentifier(meta.identifier)
                        .accessibilityLabel("行高 \(meta.label)")
                        .accessibilityValue(isSelected ? "selected" : "unselected")
                    }
                }
            }
        }
        .studioCard(padding: 7)
    }

    private func normalizedLineHeight(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty || trimmed == "0" || trimmed == "0%" {
            return ""
        }
        return trimmed
    }

    private func lineHeightMeta(for preset: String) -> (label: String, identifier: String) {
        switch preset {
        case "": return ("默认(0%)", "studio.font.lineheight.0")
        case "5%": return ("+5%", "studio.font.lineheight.5")
        case "10%": return ("+10%", "studio.font.lineheight.10")
        case "15%": return ("+15%", "studio.font.lineheight.15")
        case "20%": return ("+20%", "studio.font.lineheight.20")
        default:
            let digits = preset.filter(\.isNumber)
            return ("+\(preset)", "studio.font.lineheight.\(digits.isEmpty ? "0" : digits)")
        }
    }

    // MARK: - Font Search Bar (Outside ScrollView for deterministic AX + layout)

    private var fontSearchBar: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)

            NativeSearchField(
                text: $searchModel.query,
                placeholder: "搜索等宽字体（如 JetBrains / Fira / SF Mono）…",
                fontSize: 11.5,
                accessibilityIdentifier: "studio.fonts.search",
                accessibilityLabel: "搜索字体"
            )
            .frame(height: 17)

            if !searchModel.query.isEmpty {
                Button {
                    searchModel.query = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("studio.fonts.search.clear")
                .accessibilityLabel("清空字体搜索")
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4.5)
        .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Color.primary.opacity(0.055)))
        .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(Color.primary.opacity(0.09), lineWidth: 0.7))
    }

    // MARK: - Font Family List (Inside Unified ScrollView — Never Crushed to 0px)

    @ViewBuilder
    private var fontListRows: some View {
        if filteredFonts.isEmpty {
            VStack(spacing: 6) {
                Image(systemName: "textformat")
                    .font(.system(size: 18, weight: .light))
                    .foregroundStyle(.secondary)
                Text("没有匹配「\(searchModel.query)」的等宽字体")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 20)
        } else {
            VStack(spacing: 4) {
                ForEach(filteredFonts, id: \.self) { fontName in
                    let isActive = controller.committedTypography.fontFamily == fontName
                    let isHovered = hoveredFont == fontName

                    FontRowView(
                        fontName: fontName,
                        isActive: isActive,
                        isHovered: isHovered,
                        onCommit: {
                            controller.commitFontFamily(fontName)
                        }
                    )
                    .onHover { hovering in
                        // Subtle visual row highlight ONLY — never mutates Ghostty!
                        if hovering {
                            hoveredFont = fontName
                        } else if hoveredFont == fontName {
                            hoveredFont = nil
                        }
                    }
                }
            }
            .padding(.vertical, 1)
        }
    }
}

// MARK: - FontRowView

private struct FontRowView: View {
    let fontName: String
    let isActive: Bool
    let isHovered: Bool
    let onCommit: () -> Void

    private var isTermiusDefault: Bool {
        fontName == "JetBrainsMono Nerd Font Mono"
    }

    private var isRecommended: Bool {
        let lower = fontName.lowercased()
        return lower.contains("jetbrains")
            || lower.contains("firacode")
            || lower.contains("fira code")
            || lower.contains("cascadia")
            || lower.contains("meslo")
            || lower.contains("sf mono")
    }

    var body: some View {
        Button(action: onCommit) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 5) {
                    Text(fontName)
                        .font(.system(size: 11.5, weight: isActive ? .semibold : .medium))
                        .foregroundStyle(.primary)
                        .lineLimit(1)

                    if isTermiusDefault {
                        Text("Termius")
                            .font(.system(size: 8.5, weight: .semibold))
                            .foregroundStyle(Color(red: 0.13, green: 0.71, blue: 0.41))
                            .lineLimit(1)
                            .fixedSize()
                            .padding(.horizontal, 4.5)
                            .padding(.vertical, 1)
                            .background(Capsule().fill(Color(red: 0.13, green: 0.71, blue: 0.41).opacity(0.14)))
                    } else if isRecommended {
                        Text("推荐")
                            .font(.system(size: 8.5, weight: .semibold))
                            .foregroundStyle(Color.accentColor)
                            .lineLimit(1)
                            .fixedSize()
                            .padding(.horizontal, 4)
                            .padding(.vertical, 1)
                            .background(Capsule().fill(Color.accentColor.opacity(0.13)))
                    }

                    Spacer(minLength: 4)

                    if isActive {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 12.5))
                            .foregroundStyle(Color.accentColor)
                    }
                }

                // Regular vs Bold highlight comparison specimen
                HStack(spacing: 0) {
                    Text("fn main() ")
                        .font(.custom(fontName, size: 11.5))
                        .foregroundStyle(.secondary)
                    Text("=> 0O 1lI 终端")
                        .font(.custom(fontName, size: 11.5).weight(.bold))
                        .foregroundStyle(.primary.opacity(0.88))
                    Spacer(minLength: 0)
                }
                .lineLimit(1)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5.5)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("studio.font.row.\(fontName)")
        .accessibilityLabel(fontName)
        .accessibilityValue(isActive ? "已启用" : "")
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(
                    isActive
                        ? Color.accentColor.opacity(0.095)
                        : (isHovered ? Color.primary.opacity(0.06) : Color.primary.opacity(0.025))
                )
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(
                    isActive
                        ? Color.accentColor.opacity(0.32)
                        : Color.primary.opacity(isHovered ? 0.12 : 0.05),
                    lineWidth: isActive ? 0.9 : 0.7
                )
        )
    }
}
