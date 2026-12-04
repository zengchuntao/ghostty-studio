import Foundation

public struct ThemeCatalog: Sendable {
    public static let defaultUserThemesDirectory: URL = {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".config/ghostty/themes", isDirectory: true)
    }()

    public static let defaultBuiltinThemesDirectory = URL(
        fileURLWithPath: "/Applications/Ghostty.app/Contents/Resources/ghostty/themes",
        isDirectory: true
    )

    public static let featuredOrder: [String] = [
        "Termius Dark",
        "Termius Dark Mint",
        "Termius Soft Light",
        "Clean White",
        "Cappuccino Day",
        "Terminal Clear Dark",
        "Flexoki Dark",
        "Flexoki Light",
        "Catppuccin Mocha",
        "Catppuccin Latte",
        "Nord",
        "Nord Light",
        "Dracula",
        "Atom One Dark",
        "Atom One Light",
        "TokyoNight",
        "TokyoNight Day",
        "Night Owl",
        "Monokai Pro",
        "GitHub Light Default",
        "Ayu Light",
    ]

    private static let favoritesDefaultsKey = "GhosttyStudio.favoriteThemeNames"

    public let userThemesDirectory: URL
    public let builtinThemesDirectory: URL

    public init(
        userThemesDirectory: URL = ThemeCatalog.defaultUserThemesDirectory,
        builtinThemesDirectory: URL = ThemeCatalog.defaultBuiltinThemesDirectory
    ) {
        self.userThemesDirectory = userThemesDirectory
        self.builtinThemesDirectory = builtinThemesDirectory
    }

    // MARK: - Discovery & Loading

    public func loadAllThemes() -> [GhosttyTheme] {
        var themesByName: [String: GhosttyTheme] = [:]
        let featuredSet = Set(Self.featuredOrder)

        // Load built-in themes first so user themes with matching names override them.
        for fileURL in listThemeFiles(in: builtinThemesDirectory, excludeBackups: false) {
            let name = fileURL.lastPathComponent
            if let theme = parseThemeFile(at: fileURL, name: name, source: .builtin, featuredSet: featuredSet) {
                themesByName[name] = theme
            }
        }

        // Load user themes (excluding backup files like *.before-*).
        for fileURL in listThemeFiles(in: userThemesDirectory, excludeBackups: true) {
            let name = fileURL.lastPathComponent
            if let theme = parseThemeFile(at: fileURL, name: name, source: .user, featuredSet: featuredSet) {
                themesByName[name] = theme
            }
        }

        let featuredRank: [String: Int] = Dictionary(
            uniqueKeysWithValues: Self.featuredOrder.enumerated().map { ($0.element, $0.offset) }
        )

        return themesByName.values.sorted { lhs, rhs in
            let lhsRank = featuredRank[lhs.name]
            let rhsRank = featuredRank[rhs.name]
            switch (lhsRank, rhsRank) {
            case let (l?, r?):
                return l < r
            case (_?, nil):
                return true
            case (nil, _?):
                return false
            case (nil, nil):
                if lhs.source != rhs.source {
                    return lhs.source == .user
                }
                return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
            }
        }
    }

    private func listThemeFiles(in directory: URL, excludeBackups: Bool) -> [URL] {
        let fm = FileManager.default
        guard let entries = try? fm.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: [.isRegularFileKey, .isSymbolicLinkKey],
            options: [.skipsHiddenFiles]
        ) else {
            return []
        }

        return entries.filter { url in
            let name = url.lastPathComponent
            if name.isEmpty || name.hasPrefix(".") {
                return false
            }
            if excludeBackups && (name.contains(".before-") || name.hasSuffix(".bak") || name.hasSuffix("~")) {
                return false
            }
            let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
            if values?.isRegularFile == true {
                return true
            }
            if values?.isSymbolicLink == true {
                var isDir: ObjCBool = false
                return fm.fileExists(atPath: url.path, isDirectory: &isDir) && !isDir.boolValue
            }
            return false
        }
    }

    // MARK: - Parsing

    public func parseThemeFile(
        at url: URL,
        name: String,
        source: ThemeSource,
        featuredSet: Set<String> = Set(ThemeCatalog.featuredOrder)
    ) -> GhosttyTheme? {
        guard let content = try? String(contentsOf: url, encoding: .utf8) else {
            return nil
        }
        return Self.parseThemeContent(content, name: name, source: source, featuredSet: featuredSet)
    }

    public static func parseThemeContent(
        _ content: String,
        name: String,
        source: ThemeSource,
        featuredSet: Set<String> = Set(ThemeCatalog.featuredOrder)
    ) -> GhosttyTheme? {
        var background: RGBColor?
        var foreground: RGBColor?
        var cursorColor: RGBColor?
        var cursorText: RGBColor?
        var selectionBackground: RGBColor?
        var selectionForeground: RGBColor?
        var cursorColorKeyword: String?
        var cursorTextKeyword: String?
        var selectionBgKeyword: String?
        var selectionFgKeyword: String?
        var palette: [Int: RGBColor] = [:]

        for rawLine in content.split(whereSeparator: \.isNewline) {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            if line.isEmpty || line.hasPrefix("#") {
                continue
            }
            guard let eqIdx = line.firstIndex(of: "=") else {
                continue
            }
            let key = line[..<eqIdx].trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let value = line[line.index(after: eqIdx)...].trimmingCharacters(in: .whitespacesAndNewlines)
            if value.isEmpty {
                continue
            }

            switch key {
            case "background":
                background = RGBColor(hex: value)
            case "foreground":
                foreground = RGBColor(hex: value)
            case "cursor-color":
                if let c = RGBColor(hex: value) {
                    cursorColor = c
                } else {
                    cursorColorKeyword = value.lowercased()
                }
            case "cursor-text":
                if let c = RGBColor(hex: value) {
                    cursorText = c
                } else {
                    cursorTextKeyword = value.lowercased()
                }
            case "selection-background":
                if let c = RGBColor(hex: value) {
                    selectionBackground = c
                } else {
                    selectionBgKeyword = value.lowercased()
                }
            case "selection-foreground":
                if let c = RGBColor(hex: value) {
                    selectionForeground = c
                } else {
                    selectionFgKeyword = value.lowercased()
                }
            case "palette":
                if let palEq = value.firstIndex(of: "=") {
                    let idxStr = value[..<palEq].trimmingCharacters(in: .whitespacesAndNewlines)
                    let hexStr = value[value.index(after: palEq)...].trimmingCharacters(in: .whitespacesAndNewlines)
                    if let idx = Int(idxStr), (0...15).contains(idx), let color = RGBColor(hex: hexStr) {
                        palette[idx] = color
                    }
                }
            default:
                break
            }
        }

        guard let bg = background ?? (foreground != nil ? RGBColor.fallbackBackground : nil),
              let fg = foreground ?? (background != nil ? RGBColor.fallbackForeground : nil)
        else {
            return nil
        }

        func resolveKeyword(_ kw: String?) -> RGBColor? {
            switch kw {
            case "cell-foreground": return fg
            case "cell-background": return bg
            default: return nil
            }
        }

        let resolvedCursor = cursorColor ?? resolveKeyword(cursorColorKeyword)
        let resolvedCursorText = cursorText ?? resolveKeyword(cursorTextKeyword)
        let resolvedSelBg = selectionBackground ?? resolveKeyword(selectionBgKeyword)
        let resolvedSelFg = selectionForeground ?? resolveKeyword(selectionFgKeyword)

        var tags: [String] = []
        if name.localizedCaseInsensitiveContains("Termius") {
            tags.append("Termius")
        } else if source == .user {
            tags.append("自定义")
        }

        return GhosttyTheme(
            name: name,
            source: source,
            background: bg,
            foreground: fg,
            cursorColor: resolvedCursor,
            cursorText: resolvedCursorText,
            selectionBackground: resolvedSelBg,
            selectionForeground: resolvedSelFg,
            palette: palette,
            isDark: bg.isDark,
            isFeatured: featuredSet.contains(name),
            categoryTags: tags
        )
    }

    // MARK: - Favorites Persistence

    public static func loadFavoriteNames(from defaults: UserDefaults = .standard) -> Set<String> {
        let array = defaults.stringArray(forKey: favoritesDefaultsKey) ?? []
        return Set(array)
    }

    public static func saveFavoriteNames(_ names: Set<String>, to defaults: UserDefaults = .standard) {
        defaults.set(Array(names).sorted(), forKey: favoritesDefaultsKey)
    }
}
