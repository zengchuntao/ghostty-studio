import Combine
import Foundation

@MainActor
public final class StudioController: ObservableObject {
    // MARK: - Published State

    @Published public private(set) var windows: [GhosttyWindowInfo] = []
    @Published public var selectedScope: TargetScope = .global {
        didSet {
            guard oldValue != selectedScope else { return }
            updateIdleStatusMessage()
        }
    }

    @Published public private(set) var allThemes: [GhosttyTheme] = []
    @Published public private(set) var filteredThemes: [GhosttyTheme] = []
    @Published public var searchQuery: String = "" {
        didSet {
            guard oldValue != searchQuery else { return }
            recomputeFilteredThemes()
        }
    }

    @Published public var activeFilter: ThemeFilter = .featured {
        didSet {
            guard oldValue != activeFilter else { return }
            recomputeFilteredThemes()
        }
    }

    @Published public private(set) var favoriteThemes: Set<String> = []
    @Published public private(set) var fonts: [String] = []
    @Published public private(set) var currentGlobalThemeName: String = ""
    @Published public private(set) var committedTypography: TypographyConfig = TypographyConfig()
    @Published public private(set) var perSurfaceThemeOverrides: [String: String] = [:]
    @Published public private(set) var perSurfaceFontSizes: [String: Double] = [:]
    @Published public private(set) var statusMessage: String = "就绪"
    @Published public private(set) var ghosttyRunning: Bool = false
    @Published public var isPinned: Bool = false

    // MARK: - Dependencies & Internal State

    private let themeCatalog: ThemeCatalog
    private let fontCatalog: FontCatalog
    private let bridge: GhosttyBridge
    private let defaults: UserDefaults

    private static let overridesDefaultsKey = "GhosttyStudio.perSurfaceThemeOverrides"

    private var themeLookup: [String: GhosttyTheme] = [:]
    private var sessionInitialFontSize: Double = 13.0

    /// Serializes all disk config writes + Ghostty reload + override replays in strict FIFO order.
    private var configMutationTail: Task<Void, Never>? = nil
    private var replayGeneration: UInt64 = 0

    // MARK: - Init

    public init(
        themeCatalog: ThemeCatalog = ThemeCatalog(),
        fontCatalog: FontCatalog = FontCatalog(),
        bridge: GhosttyBridge = GhosttyBridge(),
        defaults: UserDefaults = .standard
    ) {
        self.themeCatalog = themeCatalog
        self.fontCatalog = fontCatalog
        self.bridge = bridge
        self.defaults = defaults

        self.favoriteThemes = ThemeCatalog.loadFavoriteNames(from: defaults)
        if let savedOverrides = defaults.dictionary(forKey: Self.overridesDefaultsKey) as? [String: String] {
            self.perSurfaceThemeOverrides = savedOverrides
        }

        let snapshot = bridge.configManager.readCurrentConfig()
        self.currentGlobalThemeName = snapshot.themeName
        self.committedTypography = snapshot.typography
        self.sessionInitialFontSize = snapshot.typography.fontSize

        let loadedThemes = themeCatalog.loadAllThemes()
        applyLoadedThemes(loadedThemes)

        self.ghosttyRunning = GhosttyBridge.isGhosttyProcessRunning()
        updateIdleStatusMessage()

        Task { [weak self] in
            guard let self else { return }
            async let loadedFonts = self.fontCatalog.loadFonts(including: self.committedTypography.fontFamily)
            async let liveState = self.bridge.fetchLiveState()
            let (resolvedFonts, resolvedState) = await (loadedFonts, liveState)
            self.fonts = resolvedFonts
            self.applyLiveState(resolvedState)
        }
    }

    // MARK: - Session & Refresh

    public func beginSession() {
        let snapshot = bridge.configManager.readCurrentConfig()
        currentGlobalThemeName = snapshot.themeName
        committedTypography = snapshot.typography
        sessionInitialFontSize = snapshot.typography.fontSize
        updateIdleStatusMessage()
        refreshGhosttyState()
    }

    public func refreshGhosttyState() {
        let catalog = self.themeCatalog
        let fCatalog = self.fontCatalog
        let configuredFont = self.committedTypography.fontFamily

        Task { [weak self] in
            guard let self else { return }
            async let stateTask = self.bridge.fetchLiveState()
            async let themesTask = Task.detached(priority: .utility) { catalog.loadAllThemes() }.value
            async let fontsTask = fCatalog.loadFonts(including: configuredFont)

            let (state, themes, loadedFonts) = await (stateTask, themesTask, fontsTask)

            let snapshot = self.bridge.configManager.readCurrentConfig()
            self.currentGlobalThemeName = snapshot.themeName
            self.committedTypography = snapshot.typography

            self.applyLoadedThemes(themes)
            if !loadedFonts.isEmpty {
                self.fonts = loadedFonts
            }
            self.applyLiveState(state)
        }
    }

    /// Safe no-op kept for panel close/Esc hooks; committed selections are never reverted.
    public func revertPreviewIfNeeded() {}

    private func applyLoadedThemes(_ themes: [GhosttyTheme]) {
        allThemes = themes
        themeLookup = Dictionary(uniqueKeysWithValues: themes.map { ($0.name, $0) })
        recomputeFilteredThemes()
    }

    private func applyLiveState(_ state: GhosttyLiveState) {
        ghosttyRunning = state.isRunning
        if state.enumerationSucceeded {
            windows = state.windows
            pruneStaleTerminalState()
            validateSelectedScope()
        }
        updateIdleStatusMessage()
    }

    private func pruneStaleTerminalState() {
        guard ghosttyRunning else { return }
        let liveIds = Set(windows.flatMap(\.allTerminals).map(\.id))

        let prunedOverrides = perSurfaceThemeOverrides.filter { liveIds.contains($0.key) }
        if prunedOverrides.count != perSurfaceThemeOverrides.count {
            perSurfaceThemeOverrides = prunedOverrides
            persistOverrides()
        }

        let prunedSizes = perSurfaceFontSizes.filter { liveIds.contains($0.key) }
        if prunedSizes.count != perSurfaceFontSizes.count {
            perSurfaceFontSizes = prunedSizes
        }
    }

    private func validateSelectedScope() {
        switch selectedScope {
        case let .specificWindow(id):
            if !windows.contains(where: { $0.id == id }) {
                selectedScope = .global
            }
        case let .specificTab(id):
            if !windows.flatMap(\.tabs).contains(where: { $0.id == id }) {
                selectedScope = .global
            }
        case .global, .frontWindow, .selectedTab:
            break
        }
    }

    // MARK: - Decisive Click-to-Switch Theme Commit & Reset

    public func commitTheme(_ theme: GhosttyTheme) {
        if selectedScope.isGlobal {
            perSurfaceThemeOverrides.removeAll()
            persistOverrides()

            currentGlobalThemeName = theme.name
            statusMessage = "全局 · \(theme.name)"

            let allTTYs = windows.flatMap(\.allTerminals).map(\.tty)
            let windowThemeValue = theme.isDark ? "dark" : "light"

            // Immediate zero-latency OSC update while atomic config write + reload execute.
            Task { [bridge] in
                await bridge.applyThemeOSC(theme, toTTYs: allTTYs)
            }

            enqueueConfigMutation { [weak self] in
                guard let self else { return }
                do {
                    try await Task.detached(priority: .userInitiated) { [bridge = self.bridge] in
                        try bridge.configManager.updateConfig(keys: [
                            "theme": theme.name,
                            "window-theme": windowThemeValue,
                        ])
                    }.value
                    _ = await self.bridge.reloadConfig()
                    try? await Task.sleep(nanoseconds: 70_000_000)
                    let liveTTYs = self.windows.flatMap(\.allTerminals).map(\.tty)
                    await self.bridge.resetThemeOSC(onTTYs: liveTTYs)
                } catch {
                    self.statusMessage = "保存主题失败: \(error.localizedDescription)"
                    let snapshot = self.bridge.configManager.readCurrentConfig()
                    self.currentGlobalThemeName = snapshot.themeName
                    let liveTTYs = self.windows.flatMap(\.allTerminals).map(\.tty)
                    await self.bridge.resetThemeOSC(onTTYs: liveTTYs)
                }
            }
        } else {
            let targets = targetTerminals()
            guard !targets.isEmpty else {
                statusMessage = ghosttyRunning ? "未找到目标终端" : "Ghostty 未运行"
                return
            }

            for terminal in targets {
                perSurfaceThemeOverrides[terminal.id] = theme.name
            }
            persistOverrides()

            let targetTTYs = targets.map(\.tty)
            statusMessage = "\(selectedScope.shortLabel) · \(theme.name)"
            Task { [bridge] in
                await bridge.applyThemeOSC(theme, toTTYs: targetTTYs)
            }
        }
    }

    public func resetTargetSurfaceTheme() {
        let targets = targetTerminals()
        if selectedScope.isGlobal {
            perSurfaceThemeOverrides.removeAll()
        } else {
            for terminal in targets {
                perSurfaceThemeOverrides.removeValue(forKey: terminal.id)
            }
        }
        persistOverrides()

        let ttys = targets.map(\.tty)
        updateIdleStatusMessage()
        Task { [bridge] in
            await bridge.resetThemeOSC(onTTYs: ttys)
        }
    }

    public func resetAllSurfaceThemes() {
        perSurfaceThemeOverrides.removeAll()
        persistOverrides()

        let allTTYs = windows.flatMap(\.allTerminals).map(\.tty)
        updateIdleStatusMessage()
        Task { [bridge] in
            await bridge.resetThemeOSC(onTTYs: allTTYs)
        }
    }

    // MARK: - Decisive Click-to-Switch Font Family

    public func commitFontFamily(_ family: String) {
        let trimmed = family.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        committedTypography.fontFamily = trimmed
        statusMessage = "字体 · \(trimmed)"

        enqueueConfigMutation { [weak self] in
            guard let self else { return }
            do {
                try await Task.detached(priority: .userInitiated) { [bridge = self.bridge] in
                    try bridge.configManager.updateConfig(keys: ["font-family": trimmed])
                }.value
                _ = await self.bridge.reloadConfig()
                await self.replayOverridesAfterReload()
            } catch {
                self.statusMessage = "保存字体失败: \(error.localizedDescription)"
                let snapshot = self.bridge.configManager.readCurrentConfig()
                self.committedTypography.fontFamily = snapshot.typography.fontFamily
            }
        }
    }

    // MARK: - Font Size & Highlight / Typography Controls

    public func applyFontSize(_ size: Double, commit: Bool) {
        let clamped = (max(9.0, min(28.0, size)) * 2.0).rounded() / 2.0
        let formatted = TypographyConfig.formatFontSize(clamped)

        if selectedScope.isGlobal {
            let allIds = windows.flatMap(\.allTerminals).map(\.id)
            statusMessage = "全局字号 · \(formatted) pt"

            Task { [bridge] in
                await bridge.setFontSize(clamped, onTerminalIds: allIds)
            }

            if commit {
                committedTypography.fontSize = clamped
                perSurfaceFontSizes.removeAll()

                enqueueConfigMutation { [weak self] in
                    guard let self else { return }
                    do {
                        try await Task.detached(priority: .userInitiated) { [bridge = self.bridge] in
                            try bridge.configManager.updateConfig(keys: ["font-size": formatted])
                        }.value
                        _ = await self.bridge.reloadConfig()
                        await self.replayOverridesAfterReload(includeFontSizes: false)
                    } catch {
                        self.statusMessage = "保存字号失败: \(error.localizedDescription)"
                    }
                }
            }
        } else {
            let targets = targetTerminals()
            guard !targets.isEmpty else {
                statusMessage = ghosttyRunning ? "未找到目标终端" : "Ghostty 未运行"
                return
            }

            for terminal in targets {
                perSurfaceFontSizes[terminal.id] = clamped
            }
            statusMessage = "\(selectedScope.shortLabel)字号 · \(formatted) pt"

            let ids = targets.map(\.id)
            Task { [bridge] in
                await bridge.setFontSize(clamped, onTerminalIds: ids)
            }
        }
    }

    public func stepFontSize(by delta: Double) {
        let next = activeFontSizeForCurrentScope() + delta
        applyFontSize(next, commit: true)
    }

    public func resetTargetFontSize() {
        if selectedScope.isGlobal {
            let allIds = windows.flatMap(\.allTerminals).map(\.id)
            perSurfaceFontSizes.removeAll()

            if abs(committedTypography.fontSize - sessionInitialFontSize) > 0.01 {
                applyFontSize(sessionInitialFontSize, commit: true)
            } else {
                updateIdleStatusMessage()
                Task { [bridge] in
                    await bridge.resetFontSize(onTerminalIds: allIds)
                }
            }
        } else {
            let targets = targetTerminals()
            for terminal in targets {
                perSurfaceFontSizes.removeValue(forKey: terminal.id)
            }
            let ids = targets.map(\.id)
            updateIdleStatusMessage()
            Task { [bridge] in
                await bridge.resetFontSize(onTerminalIds: ids)
            }
        }
    }

    public func applyTypography(_ config: TypographyConfig) {
        let normalizedStrength = max(0, min(255, config.fontThickenStrength))
        let normalizedCellHeight = GhosttyConfigManager.normalizeCellHeight(config.adjustCellHeight)
        let normalizedContrast = max(1.0, min(21.0, config.minimumContrast))

        var updated = committedTypography
        updated.fontThicken = config.fontThicken
        updated.fontThickenStrength = normalizedStrength
        updated.adjustCellHeight = normalizedCellHeight
        updated.boldColorBright = config.boldColorBright
        updated.alphaBlendingLinearCorrected = config.alphaBlendingLinearCorrected
        updated.minimumContrast = normalizedContrast
        committedTypography = updated

        statusMessage = "已更新字体与高亮渲染"

        let configToPersist = updated
        enqueueConfigMutation { [weak self] in
            guard let self else { return }
            do {
                try await Task.detached(priority: .userInitiated) { [bridge = self.bridge] in
                    try bridge.configManager.applyConfigUpdate(typography: configToPersist)
                }.value
                _ = await self.bridge.reloadConfig()
                await self.replayOverridesAfterReload()
            } catch {
                self.statusMessage = "更新排版失败: \(error.localizedDescription)"
                let snapshot = self.bridge.configManager.readCurrentConfig()
                self.committedTypography = snapshot.typography
            }
        }
    }

    // MARK: - Replay Per-Tab / Per-Window Overrides After Global Reload

    private func replayOverridesAfterReload(includeFontSizes: Bool = true) async {
        replayGeneration &+= 1
        let gen = replayGeneration

        let liveTerminalById: [String: GhosttyTerminalInfo] = Dictionary(
            uniqueKeysWithValues: windows.flatMap(\.allTerminals).map { ($0.id, $0) }
        )

        var themeBatches: [(GhosttyTheme, [String])] = []
        var groupedTTYs: [String: [String]] = [:]
        for (termId, themeName) in perSurfaceThemeOverrides {
            guard let term = liveTerminalById[termId], !term.tty.isEmpty else { continue }
            groupedTTYs[themeName, default: []].append(term.tty)
        }
        for (themeName, ttys) in groupedTTYs {
            if let theme = themeLookup[themeName] {
                themeBatches.append((theme, ttys))
            }
        }

        var fontSizeBatches: [(Double, [String])] = []
        if includeFontSizes {
            var groupedIds: [Double: [String]] = [:]
            for (termId, size) in perSurfaceFontSizes {
                guard liveTerminalById[termId] != nil else { continue }
                groupedIds[size, default: []].append(termId)
            }
            fontSizeBatches = groupedIds.map { ($0.key, $0.value) }
        }

        guard !themeBatches.isEmpty || !fontSizeBatches.isEmpty else { return }

        // First replay pass after Ghostty completes reload_config redraw (~80ms).
        try? await Task.sleep(nanoseconds: 80_000_000)
        guard replayGeneration == gen else { return }

        for (theme, ttys) in themeBatches {
            await bridge.applyThemeOSC(theme, toTTYs: ttys)
        }
        for (size, ids) in fontSizeBatches {
            await bridge.setFontSize(size, onTerminalIds: ids)
        }

        // Second idempotent OSC safety pass (~140ms later) in case Ghostty reload was busy under load.
        if !themeBatches.isEmpty {
            try? await Task.sleep(nanoseconds: 140_000_000)
            guard replayGeneration == gen else { return }
            for (theme, ttys) in themeBatches {
                await bridge.applyThemeOSC(theme, toTTYs: ttys)
            }
        }
    }

    private func enqueueConfigMutation(_ operation: @escaping @MainActor () async -> Void) {
        let previous = configMutationTail
        let next = Task { @MainActor in
            await previous?.value
            await operation()
        }
        configMutationTail = next
    }

    // MARK: - Favorites

    public func toggleFavorite(_ themeName: String) {
        if favoriteThemes.contains(themeName) {
            favoriteThemes.remove(themeName)
        } else {
            favoriteThemes.insert(themeName)
        }
        ThemeCatalog.saveFavoriteNames(favoriteThemes, to: defaults)
        recomputeFilteredThemes()
    }

    public func isFavorite(_ themeName: String) -> Bool {
        favoriteThemes.contains(themeName)
    }

    // MARK: - Scope & Window/Tab Query Helpers

    public func targetTerminals(for scope: TargetScope? = nil) -> [GhosttyTerminalInfo] {
        let effectiveScope = scope ?? selectedScope
        let frontWindow = windows.first(where: \.isFront) ?? windows.first

        switch effectiveScope {
        case .global:
            return windows.flatMap(\.allTerminals)

        case .frontWindow:
            return frontWindow?.allTerminals ?? []

        case .selectedTab:
            guard let win = frontWindow else { return [] }
            let tab = win.tabs.first(where: { $0.id == win.selectedTabId })
                ?? win.tabs.first(where: \.isSelected)
                ?? win.tabs.first
            return tab?.terminals ?? []

        case let .specificWindow(windowId):
            return windows.first(where: { $0.id == windowId })?.allTerminals ?? []

        case let .specificTab(tabId):
            return windows.flatMap(\.tabs).first(where: { $0.id == tabId })?.terminals ?? []
        }
    }

    public func tabOverrideThemeName(for tab: GhosttyTabInfo) -> String? {
        guard !tab.terminals.isEmpty else { return nil }
        if let focusedId = tab.focusedTerminalId, let name = perSurfaceThemeOverrides[focusedId] {
            return name
        }
        for terminal in tab.terminals {
            if let name = perSurfaceThemeOverrides[terminal.id] {
                return name
            }
        }
        return nil
    }

    public func windowOverrideThemeName(for window: GhosttyWindowInfo) -> String? {
        let terminals = window.allTerminals
        guard !terminals.isEmpty else { return nil }
        let names = terminals.compactMap { perSurfaceThemeOverrides[$0.id] }
        guard names.count == terminals.count, let first = names.first else {
            return nil
        }
        return Set(names).count == 1 ? first : nil
    }

    public func tabOverrideTheme(for tab: GhosttyTabInfo) -> GhosttyTheme? {
        guard let name = tabOverrideThemeName(for: tab) else { return nil }
        return themeLookup[name]
    }

    public func windowOverrideTheme(for window: GhosttyWindowInfo) -> GhosttyTheme? {
        guard let name = windowOverrideThemeName(for: window) else { return nil }
        return themeLookup[name]
    }

    public func activeThemeNameForCurrentScope() -> String {
        if selectedScope.isGlobal {
            return currentGlobalThemeName
        }
        let targets = targetTerminals()
        guard !targets.isEmpty else {
            return currentGlobalThemeName
        }
        let resolvedNames = Set(targets.map { perSurfaceThemeOverrides[$0.id] ?? currentGlobalThemeName })
        if resolvedNames.count == 1, let only = resolvedNames.first {
            return only
        }
        return ""
    }

    public func activeFontSizeForCurrentScope() -> Double {
        if selectedScope.isGlobal {
            return committedTypography.fontSize
        }
        let targets = targetTerminals()
        if let first = targets.first, let overrideSize = perSurfaceFontSizes[first.id] {
            return overrideSize
        }
        return committedTypography.fontSize
    }

    public func hasSurfaceThemeOverride(for scope: TargetScope? = nil) -> Bool {
        let effectiveScope = scope ?? selectedScope
        if effectiveScope.isGlobal {
            return !perSurfaceThemeOverrides.isEmpty
        }
        let targets = targetTerminals(for: effectiveScope)
        return targets.contains { perSurfaceThemeOverrides[$0.id] != nil }
    }

    public func overrideTheme(forTerminalId terminalId: String) -> GhosttyTheme? {
        guard let name = perSurfaceThemeOverrides[terminalId] else { return nil }
        return themeLookup[name]
    }

    public func theme(named name: String) -> GhosttyTheme? {
        themeLookup[name]
    }

    public func themeCount(for filter: ThemeFilter) -> Int {
        switch filter {
        case .featured:
            return allThemes.count(where: \.isFeatured)
        case .dark:
            return allThemes.count(where: \.isDark)
        case .light:
            return allThemes.count(where: { !$0.isDark })
        case .favorites:
            return allThemes.count(where: { favoriteThemes.contains($0.name) })
        case .all:
            return allThemes.count
        }
    }

    // MARK: - Filtering & Status

    private func recomputeFilteredThemes() {
        let query = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)

        let baseList: [GhosttyTheme]
        if !query.isEmpty && activeFilter == .featured {
            baseList = allThemes
        } else {
            switch activeFilter {
            case .featured:
                baseList = allThemes.filter(\.isFeatured)
            case .dark:
                baseList = allThemes.filter(\.isDark)
            case .light:
                baseList = allThemes.filter { !$0.isDark }
            case .favorites:
                baseList = allThemes.filter { favoriteThemes.contains($0.name) }
            case .all:
                baseList = allThemes
            }
        }

        guard !query.isEmpty else {
            filteredThemes = baseList
            return
        }

        let lowerQuery = query.lowercased()
        let tokens = lowerQuery.split(whereSeparator: \.isWhitespace).map(String.init)

        let scored: [(GhosttyTheme, Int)] = baseList.compactMap { theme in
            let lowerName = theme.name.lowercased()
            let featuredBonus = theme.isFeatured ? 0 : 10

            if lowerName == lowerQuery {
                return (theme, 0 + featuredBonus)
            }
            if lowerName.hasPrefix(lowerQuery) {
                return (theme, 1 + featuredBonus)
            }
            if lowerName.contains(lowerQuery) {
                return (theme, 2 + featuredBonus)
            }
            if tokens.count > 1 && tokens.allSatisfy({ lowerName.contains($0) }) {
                return (theme, 3 + featuredBonus)
            }
            if theme.categoryTags.contains(where: { $0.lowercased().contains(lowerQuery) }) {
                return (theme, 4 + featuredBonus)
            }
            return nil
        }

        filteredThemes = scored
            .sorted { lhs, rhs in
                if lhs.1 != rhs.1 {
                    return lhs.1 < rhs.1
                }
                return lhs.0.name.localizedCaseInsensitiveCompare(rhs.0.name) == .orderedAscending
            }
            .map(\.0)
    }

    private func updateIdleStatusMessage() {
        guard ghosttyRunning else {
            statusMessage = "Ghostty 未运行"
            return
        }
        let activeTheme = activeThemeNameForCurrentScope()
        if !activeTheme.isEmpty {
            statusMessage = "\(selectedScope.shortLabel) · \(activeTheme)"
        } else {
            statusMessage = "\(selectedScope.shortLabel) · 混合配色"
        }
    }

    private func persistOverrides() {
        defaults.set(perSurfaceThemeOverrides, forKey: Self.overridesDefaultsKey)
    }
}
