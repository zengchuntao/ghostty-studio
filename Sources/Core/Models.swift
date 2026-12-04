import AppKit
import Foundation
import SwiftUI

// MARK: - RGBColor

public struct RGBColor: Hashable, Codable, Sendable {
    public let r: UInt8
    public let g: UInt8
    public let b: UInt8

    public init(r: UInt8, g: UInt8, b: UInt8) {
        self.r = r
        self.g = g
        self.b = b
    }

    /// Parses `#RRGGBB` or `RRGGBB` (case-insensitive, optional surrounding whitespace).
    public init?(hex: String) {
        var cleaned = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        if cleaned.hasPrefix("#") {
            cleaned.removeFirst()
        }
        guard cleaned.count == 6, let value = UInt32(cleaned, radix: 16) else {
            return nil
        }
        self.r = UInt8((value >> 16) & 0xFF)
        self.g = UInt8((value >> 8) & 0xFF)
        self.b = UInt8(value & 0xFF)
    }

    public var hexString: String {
        String(format: "#%02x%02x%02x", r, g, b)
    }

    /// Canonical xterm XParseColor specification (`rgb:rr/gg/bb`) for OSC 4/10/11/12/17/19.
    public var oscSpec: String {
        String(format: "rgb:%02x/%02x/%02x", r, g, b)
    }

    /// WCAG 2.1 relative luminance in `[0.0, 1.0]`.
    public var relativeLuminance: Double {
        func linearize(_ channel: UInt8) -> Double {
            let srgb = Double(channel) / 255.0
            if srgb <= 0.04045 {
                return srgb / 12.92
            }
            return pow((srgb + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linearize(r) + 0.7152 * linearize(g) + 0.0722 * linearize(b)
    }

    /// True when perceived background brightness is dark (WCAG luminance < 0.32).
    public var isDark: Bool {
        relativeLuminance < 0.32
    }

    public var color: Color {
        Color(
            .sRGB,
            red: Double(r) / 255.0,
            green: Double(g) / 255.0,
            blue: Double(b) / 255.0,
            opacity: 1.0
        )
    }

    public var nsColor: NSColor {
        NSColor(
            srgbRed: CGFloat(r) / 255.0,
            green: CGFloat(g) / 255.0,
            blue: CGFloat(b) / 255.0,
            alpha: 1.0
        )
    }

    public static let fallbackBackground = RGBColor(r: 0x1E, g: 0x1E, b: 0x2E)
    public static let fallbackForeground = RGBColor(r: 0xE6, g: 0xE6, b: 0xE6)
}

// MARK: - GhosttyTheme

public enum ThemeSource: String, Hashable, Codable, Sendable {
    case user
    case builtin
}

public struct GhosttyTheme: Identifiable, Hashable, Codable, Sendable {
    public var id: String { name }
    public let name: String
    public let source: ThemeSource
    public let background: RGBColor
    public let foreground: RGBColor
    public let cursorColor: RGBColor?
    public let cursorText: RGBColor?
    public let selectionBackground: RGBColor?
    public let selectionForeground: RGBColor?
    public let palette: [Int: RGBColor]
    public let isDark: Bool
    public let isFeatured: Bool
    public let categoryTags: [String]

    public init(
        name: String,
        source: ThemeSource,
        background: RGBColor,
        foreground: RGBColor,
        cursorColor: RGBColor? = nil,
        cursorText: RGBColor? = nil,
        selectionBackground: RGBColor? = nil,
        selectionForeground: RGBColor? = nil,
        palette: [Int: RGBColor] = [:],
        isDark: Bool? = nil,
        isFeatured: Bool = false,
        categoryTags: [String] = []
    ) {
        self.name = name
        self.source = source
        self.background = background
        self.foreground = foreground
        self.cursorColor = cursorColor
        self.cursorText = cursorText
        self.selectionBackground = selectionBackground
        self.selectionForeground = selectionForeground
        self.palette = palette
        self.isDark = isDark ?? background.isDark
        self.isFeatured = isFeatured
        self.categoryTags = categoryTags
    }

    /// Five representative ANSI accent colors (red, green, yellow, blue, cyan) for mini swatches.
    public var swatchAccents: [RGBColor] {
        let indices = [1, 2, 3, 4, 6]
        return indices.map { idx in
            palette[idx] ?? palette[idx + 8] ?? foreground
        }
    }
}

// MARK: - Live Ghostty Hierarchy

public struct GhosttyTerminalInfo: Identifiable, Hashable, Codable, Sendable {
    public let id: String
    public let name: String
    public let tty: String
    public let workingDirectory: String
    public let isFocusedInTab: Bool

    public init(
        id: String,
        name: String,
        tty: String,
        workingDirectory: String,
        isFocusedInTab: Bool
    ) {
        self.id = id
        self.name = name
        self.tty = tty
        self.workingDirectory = workingDirectory
        self.isFocusedInTab = isFocusedInTab
    }

    /// Short tty label such as `ttys004`.
    public var ttyShortName: String {
        if tty.hasPrefix("/dev/") {
            return String(tty.dropFirst(5))
        }
        return tty
    }

    /// Concise human-friendly display name for the terminal split.
    public var displayName: String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            return trimmed
        }
        if !workingDirectory.isEmpty {
            return URL(fileURLWithPath: workingDirectory).lastPathComponent
        }
        return ttyShortName.isEmpty ? String(id.prefix(8)) : ttyShortName
    }
}

public struct GhosttyTabInfo: Identifiable, Hashable, Codable, Sendable {
    public let id: String
    public let name: String
    public let index: Int
    public let isSelected: Bool
    public let focusedTerminalId: String?
    public let terminals: [GhosttyTerminalInfo]

    public init(
        id: String,
        name: String,
        index: Int,
        isSelected: Bool,
        focusedTerminalId: String?,
        terminals: [GhosttyTerminalInfo]
    ) {
        self.id = id
        self.name = name
        self.index = index
        self.isSelected = isSelected
        self.focusedTerminalId = focusedTerminalId
        self.terminals = terminals
    }

    public var displayName: String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "Tab \(index)" : trimmed
    }
}

public struct GhosttyWindowInfo: Identifiable, Hashable, Codable, Sendable {
    public let id: String
    public let name: String
    public let isFront: Bool
    public let selectedTabId: String?
    public let tabs: [GhosttyTabInfo]

    public init(
        id: String,
        name: String,
        isFront: Bool,
        selectedTabId: String?,
        tabs: [GhosttyTabInfo]
    ) {
        self.id = id
        self.name = name
        self.isFront = isFront
        self.selectedTabId = selectedTabId
        self.tabs = tabs
    }

    public var displayName: String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "Window" : trimmed
    }

    public var allTerminals: [GhosttyTerminalInfo] {
        tabs.flatMap(\.terminals)
    }
}

// MARK: - Scope & Filters

public enum TargetScope: Hashable, Codable, Sendable {
    case global
    case frontWindow
    case selectedTab
    case specificWindow(String)
    case specificTab(String)

    public var isGlobal: Bool {
        if case .global = self { return true }
        return false
    }

    public var shortLabel: String {
        switch self {
        case .global: return "全局"
        case .frontWindow: return "当前窗口"
        case .selectedTab: return "当前分页"
        case .specificWindow: return "指定窗口"
        case .specificTab: return "指定分页"
        }
    }
}

public enum ThemeFilter: String, CaseIterable, Identifiable, Hashable, Codable, Sendable {
    case featured
    case dark
    case light
    case favorites
    case all

    public var id: String { rawValue }

    public var displayTitle: String {
        switch self {
        case .featured: return "精选"
        case .dark: return "深色"
        case .light: return "浅色"
        case .favorites: return "收藏"
        case .all: return "全部"
        }
    }

    public var accessibilityIdentifier: String {
        "studio.filter.\(rawValue)"
    }
}

// MARK: - Typography & Config Snapshot

public struct TypographyConfig: Equatable, Hashable, Codable, Sendable {
    public var fontFamily: String
    public var fontSize: Double
    public var fontThicken: Bool
    public var fontThickenStrength: Int
    /// Empty string `""` represents default (0%); presets include `"5%"`, `"10%"`, `"15%"`, `"20%"`.
    public var adjustCellHeight: String
    /// When true, writes `bold-color = bright`; when false, removes `bold-color`.
    public var boldColorBright: Bool
    /// When true, writes `alpha-blending = linear-corrected`; when false, writes `alpha-blending = native`.
    public var alphaBlendingLinearCorrected: Bool
    /// Minimum contrast ratio (`minimum-contrast`), valid range `1.0...21.0`; presets `[1.1, 1.8, 3.0, 4.5]`.
    public var minimumContrast: Double

    public init(
        fontFamily: String = "SF Mono",
        fontSize: Double = 13.0,
        fontThicken: Bool = false,
        fontThickenStrength: Int = 128,
        adjustCellHeight: String = "",
        boldColorBright: Bool = false,
        alphaBlendingLinearCorrected: Bool = false,
        minimumContrast: Double = 1.0
    ) {
        self.fontFamily = fontFamily
        self.fontSize = fontSize
        self.fontThicken = fontThicken
        self.fontThickenStrength = max(0, min(255, fontThickenStrength))
        self.adjustCellHeight = adjustCellHeight
        self.boldColorBright = boldColorBright
        self.alphaBlendingLinearCorrected = alphaBlendingLinearCorrected
        self.minimumContrast = max(1.0, min(21.0, minimumContrast))
    }

    public static let lineHeightPresets: [String] = ["", "5%", "10%", "15%", "20%"]
    public static let minimumContrastPresets: [Double] = [1.1, 1.8, 3.0, 4.5]

    public static func formatFontSize(_ size: Double) -> String {
        let rounded = (size * 2.0).rounded() / 2.0
        if abs(rounded.rounded() - rounded) < 0.001 {
            return String(Int(rounded.rounded()))
        }
        return String(format: "%.1f", rounded)
    }

    public static func formatMinimumContrast(_ value: Double) -> String {
        let clamped = max(1.0, min(21.0, value))
        return String(format: "%.1f", clamped)
    }
}

public struct GhosttyConfigSnapshot: Equatable, Sendable {
    public let themeName: String
    public let windowTheme: String
    public let typography: TypographyConfig

    public init(themeName: String, windowTheme: String, typography: TypographyConfig) {
        self.themeName = themeName
        self.windowTheme = windowTheme
        self.typography = typography
    }
}
