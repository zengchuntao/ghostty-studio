import CoreText
import Foundation

public struct FontCatalog: Sendable {
    public static let defaultGhosttyBinary = "/Applications/Ghostty.app/Contents/MacOS/ghostty"

    private static let monospaceKeywords: [String] = [
        "mono", "code", "nerd", "menlo", "monaco", "courier", "consolas",
        "iosevka", "meslo", "hack", "inconsolata", "fira", "jetbrains",
        "cascadia", "source code", "ubuntu mono", "victor", "roboto mono",
        "ibm plex", "input", "recursive", "terminus", "anonymous", "dejavu",
        "liberation", "droid sans mono", "fantasque", "operator", "dank",
        "pragmata", "berkeley", "geist", "maple", "sarasa", "lxgw",
        "andale", "pt mono", "sf mono", "monaspace", "commit", "zed",
        "0xproto", "intel one", "juliamono", "camingo", "monoid",
    ]

    public let ghosttyBinaryPath: String

    public init(ghosttyBinaryPath: String = FontCatalog.defaultGhosttyBinary) {
        self.ghosttyBinaryPath = ghosttyBinaryPath
    }

    public func loadFonts(including currentConfiguredFamily: String? = nil) async -> [String] {
        let binaryPath = ghosttyBinaryPath
        let extra = currentConfiguredFamily
        return await Task.detached(priority: .userInitiated) {
            Self.loadFontsSync(ghosttyBinaryPath: binaryPath, including: extra)
        }.value
    }

    public static func loadFontsSync(
        ghosttyBinaryPath: String = FontCatalog.defaultGhosttyBinary,
        including currentConfiguredFamily: String? = nil
    ) -> [String] {
        let rawFamilies = runGhosttyListFonts(binaryPath: ghosttyBinaryPath)
        var filtered = filterAndPrioritize(rawFamilies)

        if let current = currentConfiguredFamily?.trimmingCharacters(in: .whitespacesAndNewlines),
           !current.isEmpty,
           !filtered.contains(current)
        {
            filtered.insert(current, at: 0)
        }

        if filtered.isEmpty {
            return ["SF Mono", "Menlo", "Monaco", "Courier New"]
        }
        return filtered
    }

    public static func parseListFontsOutput(_ output: String) -> [String] {
        var seen = Set<String>()
        var families: [String] = []
        for rawLine in output.split(whereSeparator: \.isNewline) {
            // Family headers in `ghostty +list-fonts` have no leading whitespace;
            // individual faces are indented with two spaces.
            guard let firstChar = rawLine.first, !firstChar.isWhitespace else {
                continue
            }
            let family = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !family.isEmpty, seen.insert(family).inserted else {
                continue
            }
            families.append(family)
        }
        return families
    }

    public static func filterAndPrioritize(_ families: [String]) -> [String] {
        let kept = families.filter { isMonospaceOrProgrammingFont($0) }
        return kept.sorted { lhs, rhs in
            let lRank = priorityRank(for: lhs)
            let rRank = priorityRank(for: rhs)
            if lRank != rRank {
                return lRank < rRank
            }
            return lhs.localizedCaseInsensitiveCompare(rhs) == .orderedAscending
        }
    }

    public static func isMonospaceOrProgrammingFont(_ family: String) -> Bool {
        let lower = family.lowercased()
        if monospaceKeywords.contains(where: { lower.contains($0) }) {
            return true
        }
        return hasCoreTextMonospaceTrait(family)
    }

    private static func hasCoreTextMonospaceTrait(_ family: String) -> Bool {
        let attributes: [CFString: Any] = [
            kCTFontFamilyNameAttribute: family as CFString,
        ]
        let descriptor = CTFontDescriptorCreateWithAttributes(attributes as CFDictionary)
        let font = CTFontCreateWithFontDescriptor(descriptor, 12.0, nil)
        let traits = CTFontGetSymbolicTraits(font)
        return traits.contains(.traitMonoSpace)
    }

    private static func priorityRank(for family: String) -> Int {
        let lower = family.lowercased()
        let compact = lower.replacingOccurrences(of: " ", with: "")

        if compact.hasPrefix("jetbrainsmononerd") || compact.hasPrefix("jetbrainsmono") {
            if compact.contains("nl") {
                return 1
            }
            return 0
        }
        if compact.hasPrefix("firacode") {
            return 2
        }
        if compact.hasPrefix("cascadia") {
            return 3
        }
        if compact.hasPrefix("meslolgs") {
            return compact.contains("dz") ? 5 : 4
        }
        if compact.hasPrefix("meslo") {
            return 6
        }
        if compact.hasPrefix("sourcecodepro") {
            return 7
        }
        if lower == "sf mono terminal" {
            return 8
        }
        if compact.hasPrefix("sfmono") {
            return 9
        }
        if lower.hasPrefix("menlo") {
            return 10
        }
        if lower.hasPrefix("monaco") {
            return 11
        }
        return 100
    }

    private static func runGhosttyListFonts(binaryPath: String) -> [String] {
        guard FileManager.default.isExecutableFile(atPath: binaryPath) else {
            return []
        }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: binaryPath)
        process.arguments = ["+list-fonts"]
        let stdoutPipe = Pipe()
        let stderrPipe = Pipe()
        process.standardOutput = stdoutPipe
        process.standardError = stderrPipe

        do {
            try process.run()
        } catch {
            return []
        }

        let data = stdoutPipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0,
              let output = String(data: data, encoding: .utf8)
        else {
            return []
        }
        return parseListFontsOutput(output)
    }
}
