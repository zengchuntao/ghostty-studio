import AppKit
import Darwin
import Foundation

@_silgen_name("flock")
private func posix_flock(_ fd: Int32, _ operation: Int32) -> Int32

// MARK: - Errors & Results

public enum GhosttyBridgeError: Error, LocalizedError, Sendable {
    case ghosttyNotRunning
    case appleScriptFailed(String)
    case invalidTTYPath(String)
    case ttyWriteFailed(String, Int32)
    case lockFailed(String, Int32)
    case configValidationFailed(String)
    case atomicReplaceFailed(String, Int32)

    public var errorDescription: String? {
        switch self {
        case .ghosttyNotRunning:
            return "Ghostty 未运行"
        case let .appleScriptFailed(msg):
            return "AppleScript 执行失败: \(msg)"
        case let .invalidTTYPath(path):
            return "非法 TTY 路径: \(path)"
        case let .ttyWriteFailed(path, err):
            return "写入 TTY \(path) 失败 (errno=\(err))"
        case let .lockFailed(path, err):
            return "获取配置锁失败 \(path) (errno=\(err))"
        case let .configValidationFailed(output):
            return "Ghostty 配置校验失败: \(output)"
        case let .atomicReplaceFailed(path, err):
            return "原子替换配置失败 \(path) (errno=\(err))"
        }
    }
}

public struct GhosttyLiveState: Sendable {
    public let isRunning: Bool
    public let windows: [GhosttyWindowInfo]
    public let enumerationSucceeded: Bool

    public init(isRunning: Bool, windows: [GhosttyWindowInfo], enumerationSucceeded: Bool) {
        self.isRunning = isRunning
        self.windows = windows
        self.enumerationSucceeded = enumerationSucceeded
    }
}

// MARK: - GhosttyConfigManager

public struct GhosttyConfigManager: Sendable {
    public static let defaultConfigURL: URL = {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/com.mitchellh.ghostty/config.ghostty")
    }()

    public static let defaultLockURL: URL = {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".config/ghostty/theme-schedule.lock")
    }()

    public static let defaultGhosttyBinary = "/Applications/Ghostty.app/Contents/MacOS/ghostty"

    public let configURL: URL
    public let lockURL: URL
    public let ghosttyBinaryPath: String

    public init(
        configURL: URL = GhosttyConfigManager.defaultConfigURL,
        lockURL: URL = GhosttyConfigManager.defaultLockURL,
        ghosttyBinaryPath: String = GhosttyConfigManager.defaultGhosttyBinary
    ) {
        self.configURL = configURL
        self.lockURL = lockURL
        self.ghosttyBinaryPath = ghosttyBinaryPath
    }

    public func readRawConfigData() -> Data? {
        try? Data(contentsOf: configURL)
    }

    public func readCurrentConfig() -> GhosttyConfigSnapshot {
        let content = (try? String(contentsOf: configURL, encoding: .utf8)) ?? ""
        return Self.parseConfigContent(content)
    }

    public static func parseConfigContent(_ content: String) -> GhosttyConfigSnapshot {
        var themeName = ""
        var windowTheme = "auto"
        var fontFamily = "SF Mono"
        var fontSize = 13.0
        var fontThicken = false
        var fontThickenStrength = 128
        var adjustCellHeight = ""
        var boldColorBright = false
        var alphaBlendingLinearCorrected = false
        var minimumContrast = 1.0

        for rawLine in content.split(whereSeparator: \.isNewline) {
            let trimmed = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty || trimmed.hasPrefix("#") {
                continue
            }
            guard let eqIdx = trimmed.firstIndex(of: "=") else {
                continue
            }
            let key = trimmed[..<eqIdx].trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let value = trimmed[trimmed.index(after: eqIdx)...].trimmingCharacters(in: .whitespacesAndNewlines)

            switch key {
            case "theme":
                themeName = value
            case "window-theme":
                if !value.isEmpty {
                    windowTheme = value
                }
            case "font-family":
                if !value.isEmpty {
                    fontFamily = value
                }
            case "font-size":
                if let parsed = Double(value), parsed > 0 {
                    fontSize = parsed
                }
            case "font-thicken":
                fontThicken = (value.lowercased() == "true" || value == "1")
            case "font-thicken-strength":
                if let parsed = Int(value) {
                    fontThickenStrength = max(0, min(255, parsed))
                }
            case "adjust-cell-height":
                adjustCellHeight = normalizeCellHeight(value)
            case "bold-color":
                boldColorBright = (value.lowercased() == "bright")
            case "alpha-blending":
                alphaBlendingLinearCorrected = (value.lowercased() == "linear-corrected")
            case "minimum-contrast":
                if let parsed = Double(value), parsed >= 1.0 {
                    minimumContrast = max(1.0, min(21.0, parsed))
                }
            default:
                break
            }
        }

        let typography = TypographyConfig(
            fontFamily: fontFamily,
            fontSize: fontSize,
            fontThicken: fontThicken,
            fontThickenStrength: fontThickenStrength,
            adjustCellHeight: adjustCellHeight,
            boldColorBright: boldColorBright,
            alphaBlendingLinearCorrected: alphaBlendingLinearCorrected,
            minimumContrast: minimumContrast
        )
        return GhosttyConfigSnapshot(
            themeName: themeName,
            windowTheme: windowTheme,
            typography: typography
        )
    }

    public static func normalizeCellHeight(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty || trimmed == "0" || trimmed == "0%" {
            return ""
        }
        return trimmed
    }

    /// Updates specified keys in-place while preserving all comments, blank lines, and unrelated settings.
    /// Passing `nil` or an empty string removes the key cleanly.
    public static func applyUpdates(_ updates: [String: String?], to originalText: String) -> String {
        let normalizedUpdates: [String: String?] = Dictionary(
            uniqueKeysWithValues: updates.map { ($0.key.lowercased(), $0.value?.trimmingCharacters(in: .whitespacesAndNewlines)) }
        )

        var lines = originalText.components(separatedBy: "\n")
        let hadTrailingNewline = originalText.hasSuffix("\n")
        if hadTrailingNewline && lines.last == "" {
            lines.removeLast()
        }

        // Find the last active line index for each key being updated.
        var lastIndexByKey: [String: Int] = [:]
        var allIndicesByKey: [String: [Int]] = [:]

        for (idx, line) in lines.enumerated() {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty || trimmed.hasPrefix("#") {
                continue
            }
            guard let eqIdx = trimmed.firstIndex(of: "=") else {
                continue
            }
            let key = trimmed[..<eqIdx].trimmingCharacters(in: .whitespaces).lowercased()
            if normalizedUpdates.keys.contains(key) {
                lastIndexByKey[key] = idx
                allIndicesByKey[key, default: []].append(idx)
            }
        }

        var indicesToRemove = Set<Int>()
        var keysToAppend: [(String, String)] = []

        // Deterministic ordering when appending missing keys.
        let orderedKeys = normalizedUpdates.keys.sorted()

        for key in orderedKeys {
            let newValue = normalizedUpdates[key] ?? nil
            let effectiveValue = (newValue?.isEmpty == false) ? newValue : nil

            if let lastIdx = lastIndexByKey[key] {
                let allIndices = allIndicesByKey[key] ?? []
                if let value = effectiveValue {
                    // Replace last active occurrence in-place and remove any duplicate earlier ones.
                    lines[lastIdx] = "\(key) = \(value)"
                    for earlierIdx in allIndices where earlierIdx != lastIdx {
                        indicesToRemove.insert(earlierIdx)
                    }
                } else {
                    // Remove all occurrences when cleared (e.g. adjust-cell-height = 0%/empty).
                    for idx in allIndices {
                        indicesToRemove.insert(idx)
                    }
                }
            } else if let value = effectiveValue {
                keysToAppend.append((key, value))
            }
        }

        if !indicesToRemove.isEmpty {
            lines = lines.enumerated().compactMap { idx, line in
                indicesToRemove.contains(idx) ? nil : line
            }
        }

        for (key, value) in keysToAppend {
            lines.append("\(key) = \(value)")
        }

        var result = lines.joined(separator: "\n")
        if !result.isEmpty {
            result.append("\n")
        }
        return result
    }

    public func updateConfig(keys: [String: String?]) throws {
        try withConfigLock {
            try ensureOneTimeBackupIfNeeded()
            let existing = (try? String(contentsOf: configURL, encoding: .utf8)) ?? ""
            let updated = Self.applyUpdates(keys, to: existing)
            guard let data = updated.data(using: .utf8) else {
                throw GhosttyBridgeError.configValidationFailed("UTF-8 编码失败")
            }
            try validateAndAtomicallyWrite(data: data)
        }
    }

    public func applyConfigUpdate(keys: [String: String?]) throws {
        try updateConfig(keys: keys)
    }

    public func applyConfigUpdate(typography config: TypographyConfig) throws {
        let strength = max(0, min(255, config.fontThickenStrength))
        let cellHeight = Self.normalizeCellHeight(config.adjustCellHeight)
        let contrast = TypographyConfig.formatMinimumContrast(config.minimumContrast)
        try updateConfig(keys: [
            "font-thicken": config.fontThicken ? "true" : "false",
            "font-thicken-strength": String(strength),
            "adjust-cell-height": cellHeight.isEmpty ? nil : cellHeight,
            "bold-color": config.boldColorBright ? "bright" : nil,
            "alpha-blending": config.alphaBlendingLinearCorrected ? "linear-corrected" : "native",
            "minimum-contrast": contrast,
        ])
    }

    public func restoreRawConfigData(_ data: Data) throws {
        try withConfigLock {
            try ensureOneTimeBackupIfNeeded()
            try validateAndAtomicallyWrite(data: data)
        }
    }

    private func withConfigLock<T>(_ body: () throws -> T) throws -> T {
        let fm = FileManager.default
        let lockDir = lockURL.deletingLastPathComponent()
        try? fm.createDirectory(at: lockDir, withIntermediateDirectories: true)

        let fd = Darwin.open(lockURL.path, O_CREAT | O_RDWR, S_IRUSR | S_IWUSR)
        guard fd >= 0 else {
            throw GhosttyBridgeError.lockFailed(lockURL.path, errno)
        }
        defer {
            _ = posix_flock(fd, LOCK_UN)
            _ = Darwin.close(fd)
        }

        if posix_flock(fd, LOCK_EX) != 0 {
            throw GhosttyBridgeError.lockFailed(lockURL.path, errno)
        }
        return try body()
    }

    private func ensureOneTimeBackupIfNeeded() throws {
        let fm = FileManager.default
        guard fm.fileExists(atPath: configURL.path) else { return }

        let dir = configURL.deletingLastPathComponent()
        let baseName = configURL.lastPathComponent
        let backupPrefix = "\(baseName).before-ghostty-studio-"

        let existing = (try? fm.contentsOfDirectory(atPath: dir.path)) ?? []
        if existing.contains(where: { $0.hasPrefix(backupPrefix) }) {
            return
        }

        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        let stamp = formatter.string(from: Date())
        let backupURL = dir.appendingPathComponent("\(backupPrefix)\(stamp)")
        try fm.copyItem(at: configURL, to: backupURL)
    }

    private func validateAndAtomicallyWrite(data: Data) throws {
        let fm = FileManager.default
        let dir = configURL.deletingLastPathComponent()
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)

        let candidateName = ".\(configURL.lastPathComponent).studio-tmp-\(UUID().uuidString)"
        let candidateURL = dir.appendingPathComponent(candidateName)

        do {
            try data.write(to: candidateURL, options: [.atomic])
            if let attrs = try? fm.attributesOfItem(atPath: configURL.path),
               let posix = attrs[.posixPermissions]
            {
                try? fm.setAttributes([.posixPermissions: posix], ofItemAtPath: candidateURL.path)
            }

            try validateCandidateFile(at: candidateURL)

            if Darwin.rename(candidateURL.path, configURL.path) != 0 {
                let err = errno
                try? fm.removeItem(at: candidateURL)
                throw GhosttyBridgeError.atomicReplaceFailed(configURL.path, err)
            }
        } catch {
            try? fm.removeItem(at: candidateURL)
            throw error
        }
    }

    public func validateCandidateFile(at candidateURL: URL) throws {
        guard FileManager.default.isExecutableFile(atPath: ghosttyBinaryPath) else {
            throw GhosttyBridgeError.configValidationFailed("未找到 Ghostty 可执行文件: \(ghosttyBinaryPath)")
        }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: ghosttyBinaryPath)
        process.arguments = ["+validate-config", "--config-file=\(candidateURL.path)"]
        let stdoutPipe = Pipe()
        let stderrPipe = Pipe()
        process.standardOutput = stdoutPipe
        process.standardError = stderrPipe

        do {
            try process.run()
        } catch {
            throw GhosttyBridgeError.configValidationFailed(error.localizedDescription)
        }

        let outData = stdoutPipe.fileHandleForReading.readDataToEndOfFile()
        let errData = stderrPipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()

        let outText = (String(data: outData, encoding: .utf8) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let errText = (String(data: errData, encoding: .utf8) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let combined = [outText, errText].filter { !$0.isEmpty }.joined(separator: "\n")

        if process.terminationStatus != 0 || !combined.isEmpty {
            throw GhosttyBridgeError.configValidationFailed(
                combined.isEmpty ? "exit code \(process.terminationStatus)" : combined
            )
        }
    }
}

// MARK: - GhosttyBridge

public final class GhosttyBridge: Sendable {
    public static let ghosttyBundleIdentifier = "com.mitchellh.ghostty"
    private static let ttyRegex = try! NSRegularExpression(pattern: "^/dev/ttys[0-9]+$")
    private static let sigpipeIgnored: Void = {
        Darwin.signal(SIGPIPE, SIG_IGN)
    }()

    public let configManager: GhosttyConfigManager

    public init(configManager: GhosttyConfigManager = GhosttyConfigManager()) {
        _ = Self.sigpipeIgnored
        self.configManager = configManager
    }

    // MARK: - OSC Payload Construction

    /// Builds a single ST-terminated OSC sequence applying fg/bg/cursor/selection and 16-color ANSI palette.
    public static func buildThemeOSCSequence(for theme: GhosttyTheme) -> String {
        let esc = "\u{1B}"
        let st = "\u{1B}\\"
        var seq = ""
        seq.reserveCapacity(512)

        // OSC 10: Foreground
        seq += "\(esc)]10;\(theme.foreground.oscSpec)\(st)"
        // OSC 11: Background
        seq += "\(esc)]11;\(theme.background.oscSpec)\(st)"
        // OSC 12: Cursor color (fallback to foreground so cursor remains legible)
        let cursor = theme.cursorColor ?? theme.foreground
        seq += "\(esc)]12;\(cursor.oscSpec)\(st)"
        // OSC 17: Selection background
        if let selBg = theme.selectionBackground {
            seq += "\(esc)]17;\(selBg.oscSpec)\(st)"
        } else {
            seq += "\(esc)]117\(st)"
        }
        // OSC 19: Selection foreground
        if let selFg = theme.selectionForeground {
            seq += "\(esc)]19;\(selFg.oscSpec)\(st)"
        } else {
            seq += "\(esc)]119\(st)"
        }
        // OSC 4: 16-color ANSI palette
        for index in 0..<16 {
            if let color = theme.palette[index] {
                seq += "\(esc)]4;\(index);\(color.oscSpec)\(st)"
            }
        }
        return seq
    }

    /// Standard OSC reset sequence restoring all dynamic palette, fg, bg, cursor, and selection colors to Ghostty config.
    public static let oscResetSequence: String =
        "\u{1B}]104\u{1B}\\\u{1B}]110\u{1B}\\\u{1B}]111\u{1B}\\\u{1B}]112\u{1B}\\\u{1B}]117\u{1B}\\\u{1B}]119\u{1B}\\"

    // MARK: - Direct Non-Blocking TTY Writer

    public static func isValidTTYPath(_ path: String) -> Bool {
        let nsRange = NSRange(path.startIndex..<path.endIndex, in: path)
        return ttyRegex.firstMatch(in: path, options: [], range: nsRange) != nil
    }

    /// Writes raw bytes to `/dev/ttysNNN` non-blockingly with a bounded 100ms timeout.
    /// Never blocks the main thread; never crashes on closed or vanished TTYs.
    @discardableResult
    public static func writeToTTY(path: String, payload: String, timeoutMs: Int = 100) -> Bool {
        _ = Self.sigpipeIgnored
        guard isValidTTYPath(path) else {
            return false
        }
        let bytes = Array(payload.utf8)
        guard !bytes.isEmpty else { return true }

        let fd = Darwin.open(path, O_WRONLY | O_NOCTTY | O_NONBLOCK)
        guard fd >= 0 else {
            return false
        }
        defer {
            _ = Darwin.close(fd)
        }
        _ = Darwin.fcntl(fd, F_SETNOSIGPIPE, 1)

        let deadline = Date().addingTimeInterval(Double(max(1, timeoutMs)) / 1000.0)
        var offset = 0

        return bytes.withUnsafeBufferPointer { buffer -> Bool in
            guard let basePtr = buffer.baseAddress else { return false }

            while offset < buffer.count {
                let written = Darwin.write(fd, basePtr.advanced(by: offset), buffer.count - offset)
                if written > 0 {
                    offset += written
                    continue
                }
                if written < 0 {
                    let err = errno
                    if err == EINTR {
                        continue
                    }
                    if err == EAGAIN || err == EWOULDBLOCK {
                        let remainingMs = Int32(ceil(deadline.timeIntervalSinceNow * 1000.0))
                        if remainingMs <= 0 {
                            return false
                        }
                        var pfd = pollfd(fd: fd, events: Int16(POLLOUT), revents: 0)
                        let ready = Darwin.poll(&pfd, 1, remainingMs)
                        if ready <= 0 {
                            return false
                        }
                        continue
                    }
                    return false
                }
                return false
            }
            return true
        }
    }

    public func applyThemeOSC(_ theme: GhosttyTheme, toTTYs ttys: [String]) async {
        let uniqueTTYs = Array(Set(ttys.filter { Self.isValidTTYPath($0) }))
        guard !uniqueTTYs.isEmpty else { return }
        let payload = Self.buildThemeOSCSequence(for: theme)
        await Task.detached(priority: .userInitiated) {
            for tty in uniqueTTYs {
                Self.writeToTTY(path: tty, payload: payload)
            }
        }.value
    }

    public func resetThemeOSC(onTTYs ttys: [String]) async {
        let uniqueTTYs = Array(Set(ttys.filter { Self.isValidTTYPath($0) }))
        guard !uniqueTTYs.isEmpty else { return }
        let payload = Self.oscResetSequence
        await Task.detached(priority: .userInitiated) {
            for tty in uniqueTTYs {
                Self.writeToTTY(path: tty, payload: payload)
            }
        }.value
    }

    // MARK: - Live Ghostty Enumeration (Zero Focus Stealing)

    public static func isGhosttyProcessRunning() -> Bool {
        NSWorkspace.shared.runningApplications.contains {
            $0.bundleIdentifier == ghosttyBundleIdentifier
        }
    }

    public func fetchLiveState() async -> GhosttyLiveState {
        await Task.detached(priority: .userInitiated) {
            Self.fetchLiveStateSync()
        }.value
    }

    public static func fetchLiveStateSync() -> GhosttyLiveState {
        guard isGhosttyProcessRunning() else {
            return GhosttyLiveState(isRunning: false, windows: [], enumerationSucceeded: true)
        }

        // Uses ASCII Unit Separator (31) and Record Separator (30) so titles with '|' or newlines never break parsing.
        // Strictly read-only: NEVER uses activate / focus.
        let script = """
        if application "Ghostty" is running then
          tell application "Ghostty"
            set us to character id 31
            set rs to character id 30
            set fwId to ""
            try
              set fwId to id of front window
            end try
            set outLines to {"FW" & us & fwId}
            repeat with w in windows
              set wId to ""
              set wName to ""
              set stId to ""
              try
                set wId to id of w
              end try
              try
                set wName to name of w
              end try
              try
                set stId to id of selected tab of w
              end try
              set end of outLines to ("W" & us & wId & us & stId & us & wName)
              repeat with t in tabs of w
                set tId to ""
                set tName to ""
                set tIdx to 0
                set tSel to false
                set ftId to ""
                try
                  set tId to id of t
                end try
                try
                  set tName to name of t
                end try
                try
                  set tIdx to index of t
                end try
                try
                  set tSel to selected of t
                end try
                try
                  set ftId to id of focused terminal of t
                end try
                set end of outLines to ("T" & us & wId & us & tId & us & (tIdx as text) & us & (tSel as text) & us & ftId & us & tName)
                repeat with term in terminals of t
                  set termId to ""
                  set termName to ""
                  set termTty to ""
                  set termWd to ""
                  try
                    set termId to id of term
                  end try
                  try
                    set termName to name of term
                  end try
                  try
                    set termTty to tty of term
                  end try
                  try
                    set termWd to working directory of term
                  end try
                  set end of outLines to ("S" & us & tId & us & termId & us & termTty & us & termWd & us & termName)
                end repeat
              end repeat
            end repeat
            set AppleScript's text item delimiters to rs
            return outLines as text
          end tell
        else
          return "NOT_RUNNING"
        end if
        """

        switch runOsaScript(script) {
        case let .success(output):
            let trimmed = output.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed == "NOT_RUNNING" {
                return GhosttyLiveState(isRunning: false, windows: [], enumerationSucceeded: true)
            }
            let windows = parseEnumerationOutput(output)
            return GhosttyLiveState(isRunning: true, windows: windows, enumerationSucceeded: true)
        case .failure:
            return GhosttyLiveState(isRunning: isGhosttyProcessRunning(), windows: [], enumerationSucceeded: false)
        }
    }

    public static func parseEnumerationOutput(_ rawOutput: String) -> [GhosttyWindowInfo] {
        let recordSep: Character = "\u{1E}"
        let fieldSep: Character = "\u{1F}"

        // Strip trailing newline added by osascript stdout without corrupting delimiters.
        var output = rawOutput
        while output.hasSuffix("\n") || output.hasSuffix("\r") {
            output.removeLast()
        }
        guard !output.isEmpty else { return [] }

        var frontWindowId = ""
        var windowOrder: [String] = []
        var windowMeta: [String: (name: String, selectedTabId: String?)] = [:]
        var tabOrderByWindow: [String: [String]] = [:]
        var tabMeta: [String: (name: String, index: Int, isSelected: Bool, focusedTerminalId: String?)] = [:]
        var terminalsByTab: [String: [GhosttyTerminalInfo]] = [:]

        for record in output.split(separator: recordSep, omittingEmptySubsequences: true) {
            let fields = record.split(separator: fieldSep, omittingEmptySubsequences: false).map(String.init)
            guard let kind = fields.first else { continue }

            switch kind {
            case "FW":
                if fields.count >= 2 {
                    frontWindowId = fields[1]
                }
            case "W":
                guard fields.count >= 4 else { continue }
                let wId = fields[1]
                let stId = fields[2].isEmpty ? nil : fields[2]
                let wName = fields[3...].joined(separator: " ")
                if !wId.isEmpty {
                    windowOrder.append(wId)
                    windowMeta[wId] = (wName, stId)
                }
            case "T":
                guard fields.count >= 7 else { continue }
                let wId = fields[1]
                let tId = fields[2]
                let tIdx = Int(fields[3]) ?? 0
                let tSel = (fields[4].lowercased() == "true")
                let ftId = fields[5].isEmpty ? nil : fields[5]
                let tName = fields[6...].joined(separator: " ")
                if !wId.isEmpty && !tId.isEmpty {
                    tabOrderByWindow[wId, default: []].append(tId)
                    tabMeta[tId] = (tName, tIdx, tSel, ftId)
                }
            case "S":
                guard fields.count >= 6 else { continue }
                let tId = fields[1]
                let termId = fields[2]
                let termTty = fields[3]
                let termWd = fields[4]
                let termName = fields[5...].joined(separator: " ")
                if !tId.isEmpty && !termId.isEmpty {
                    let focusedId = tabMeta[tId]?.focusedTerminalId
                    let info = GhosttyTerminalInfo(
                        id: termId,
                        name: termName,
                        tty: termTty,
                        workingDirectory: termWd,
                        isFocusedInTab: (focusedId == termId)
                    )
                    terminalsByTab[tId, default: []].append(info)
                }
            default:
                break
            }
        }

        return windowOrder.compactMap { wId in
            guard let w = windowMeta[wId] else { return nil }
            let tabIds = tabOrderByWindow[wId] ?? []
            let tabs: [GhosttyTabInfo] = tabIds.compactMap { tId in
                guard let t = tabMeta[tId] else { return nil }
                return GhosttyTabInfo(
                    id: tId,
                    name: t.name,
                    index: t.index,
                    isSelected: t.isSelected || (w.selectedTabId == tId),
                    focusedTerminalId: t.focusedTerminalId,
                    terminals: terminalsByTab[tId] ?? []
                )
            }
            return GhosttyWindowInfo(
                id: wId,
                name: w.name,
                isFront: (!frontWindowId.isEmpty && wId == frontWindowId) || (frontWindowId.isEmpty && wId == windowOrder.first),
                selectedTabId: w.selectedTabId,
                tabs: tabs
            )
        }
    }

    // MARK: - Per-Surface Actions & Global Reload (Zero Focus Stealing)

    @discardableResult
    public func reloadConfig() async -> Bool {
        await Task.detached(priority: .userInitiated) {
            Self.reloadConfigSync()
        }.value
    }

    @discardableResult
    public static func reloadConfigSync() -> Bool {
        guard isGhosttyProcessRunning() else { return false }
        let script = """
        if application "Ghostty" is running then
          tell application "Ghostty"
            if (count of terminals) > 0 then
              perform action "reload_config" on first terminal
              return "OK"
            end if
          end tell
        end if
        return "NO_TERMINAL"
        """
        if case let .success(out) = runOsaScript(script) {
            return out.trimmingCharacters(in: .whitespacesAndNewlines) == "OK"
        }
        return false
    }

    @discardableResult
    public func setFontSize(_ size: Double, onTerminalIds ids: [String]) async -> Bool {
        let clamped = max(6.0, min(72.0, size))
        let formatted = TypographyConfig.formatFontSize(clamped)
        let uniqueIds = Array(Set(ids.filter { !$0.isEmpty }))
        guard !uniqueIds.isEmpty else { return false }

        return await Task.detached(priority: .userInitiated) {
            Self.performActionSync("set_font_size:\(formatted)", onTerminalIds: uniqueIds)
        }.value
    }

    @discardableResult
    public func resetFontSize(onTerminalIds ids: [String]) async -> Bool {
        let uniqueIds = Array(Set(ids.filter { !$0.isEmpty }))
        guard !uniqueIds.isEmpty else { return false }

        return await Task.detached(priority: .userInitiated) {
            Self.performActionSync("reset_font_size", onTerminalIds: uniqueIds)
        }.value
    }

    private static func performActionSync(_ action: String, onTerminalIds ids: [String]) -> Bool {
        guard isGhosttyProcessRunning(), !ids.isEmpty else { return false }
        let escapedAction = escapeAppleScriptString(action)
        let statements = ids.map { id -> String in
            let escapedId = escapeAppleScriptString(id)
            return """
              try
                perform action "\(escapedAction)" on terminal id "\(escapedId)"
              end try
            """
        }.joined(separator: "\n")

        let script = """
        if application "Ghostty" is running then
          tell application "Ghostty"
        \(statements)
            return "OK"
          end tell
        end if
        return "NOT_RUNNING"
        """
        if case let .success(out) = runOsaScript(script) {
            return out.trimmingCharacters(in: .whitespacesAndNewlines) == "OK"
        }
        return false
    }

    private static func escapeAppleScriptString(_ raw: String) -> String {
        raw
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
            .replacingOccurrences(of: "\n", with: "")
            .replacingOccurrences(of: "\r", with: "")
    }

    private static func runOsaScript(_ script: String) -> Result<String, GhosttyBridgeError> {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        process.arguments = ["-"]

        let stdinPipe = Pipe()
        let stdoutPipe = Pipe()
        let stderrPipe = Pipe()
        process.standardInput = stdinPipe
        process.standardOutput = stdoutPipe
        process.standardError = stderrPipe

        do {
            try process.run()
        } catch {
            return .failure(.appleScriptFailed(error.localizedDescription))
        }

        if let scriptData = script.data(using: .utf8) {
            stdinPipe.fileHandleForWriting.write(scriptData)
        }
        try? stdinPipe.fileHandleForWriting.close()

        let outData = stdoutPipe.fileHandleForReading.readDataToEndOfFile()
        let errData = stderrPipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()

        let outText = String(data: outData, encoding: .utf8) ?? ""
        let errText = (String(data: errData, encoding: .utf8) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)

        if process.terminationStatus != 0 {
            return .failure(.appleScriptFailed(errText.isEmpty ? "exit \(process.terminationStatus)" : errText))
        }
        return .success(outText)
    }
}
