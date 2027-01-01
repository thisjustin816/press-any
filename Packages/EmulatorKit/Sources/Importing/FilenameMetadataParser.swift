import EmulatorDomain
import Foundation

public enum FilenameReleaseKind: String, Equatable, Sendable {
    case standard
    case development
    case romHack
}

public enum NamingSuggestionConfidence: String, Equatable, Sendable {
    case low
    case medium
    case high

    public var displayName: String { rawValue.capitalized }
}

public struct FilenameMetadata: Equatable, Sendable {
    public let originalBaseName: String
    public let suggestedTitle: String
    public let suggestedBuildName: String
    public let normalizedFilename: String
    public let releaseKind: FilenameReleaseKind
    public let confidence: NamingSuggestionConfidence
    public let parentheticalGroups: [String]
    public let bracketGroups: [String]
    public let unknownGroups: [String]
    fileprivate(set) var explicitFields: Set<MetadataField> = []
    fileprivate(set) var layeredCreditGroups: [String] = []
    fileprivate(set) var patchLiteralGroups: [String] = []

    public func confidence(for field: MetadataField) -> NamingSuggestionConfidence {
        if explicitFields.contains(field) { return .high }
        if field == .status || field == .versionString { return confidence == .low ? .low : .medium }
        return confidence
    }

    public let buildMetadata: BuildImportMetadata

    public init(
        originalBaseName: String,
        suggestedTitle: String,
        suggestedBuildName: String,
        normalizedFilename: String,
        releaseKind: FilenameReleaseKind,
        confidence: NamingSuggestionConfidence,
        parentheticalGroups: [String],
        bracketGroups: [String],
        unknownGroups: [String],
        buildMetadata: BuildImportMetadata = BuildImportMetadata()
    ) {
        self.originalBaseName = originalBaseName
        self.suggestedTitle = suggestedTitle
        self.suggestedBuildName = suggestedBuildName
        self.normalizedFilename = normalizedFilename
        self.releaseKind = releaseKind
        self.confidence = confidence
        self.parentheticalGroups = parentheticalGroups
        self.bracketGroups = bracketGroups
        self.unknownGroups = unknownGroups
        self.buildMetadata = buildMetadata
    }
}

public enum FilenameMetadataParser {
    /// A semver prerelease ("-beta.3") or build ("+deferred6") suffix, kept as part of the version.
    static let versionSuffixPattern = #"(?:-[0-9A-Za-z][0-9A-Za-z.-]*)?(?:\+[0-9A-Za-z][0-9A-Za-z.-]*)?"#
    /// One to four dotted numbers, as in "1", "1.1" or "0.2.0", with an optional semver suffix.
    static let versionPattern = #"[0-9]+(?:\.[0-9]+){0,3}"# + versionSuffixPattern
    /// Two to four dotted numbers, which are a version without a "v".
    static let dottedVersionPattern = #"[0-9]+(?:\.[0-9]+){1,3}"# + versionSuffixPattern

    private static let regions: Set<String> = ["World", "USA", "Europe", "Japan", "Australia", "Asia", "Canada", "China", "France", "Germany", "Italy", "Korea", "Netherlands", "Spain", "Sweden", "Taiwan", "United Kingdom", "Brazil"]
    private static let languages: Set<String> = ["En", "Ja", "Fr", "De", "Es", "It", "Nl", "Pt", "Sv", "Da", "No", "Fi", "Ko", "Zh", "Ru", "Pl", "Cs", "Hu", "Tr"]

    static func recognize(_ token: Group, legacy: Bool = false) -> Recognition {
        let group = token.text
        let inParentheses = token.parenthesized
        var result = Recognition()
        // GoodTools codes: short regions in parentheses, dump flags in brackets.
        if inParentheses, let names = goodToolsRegion(group) {
            result.values[.region] = names
            result.recognized = true
            return result
        }
        if !inParentheses, let flag = goodToolsDumpFlag(group) {
            // Trained, fixed and hacked dumps are modifications; the rest describe the copy,
            // which hashing judges better than a tag.
            if flag == .modified {
                result.isHack = true
                result.describesModification = true
            }
            result.recognized = true
            return result
        }
        if inParentheses, group.range(of: #"^(?:M[0-9]+|PD|[0-9]{1,2})$"#, options: .regularExpression) != nil {
            // A language count, public domain, or a download's copy number: none names a field.
            result.recognized = true
            return result
        }
        if !legacy, let parts = firstMatchGroups(in: group, pattern: #"(?i)^by\s+(.+?)\s+v("# + versionPattern + #")$"#) {
            result.values[.author] = parts[0]
            result.values[.versionString] = parts[1]
            result.credit = true
            result.recognized = true
            return result
        }
        if !legacy, let parts = firstMatchGroups(in: group, pattern: #"(?i)^(T[+-][a-z]{2,3} by .+? v"# + versionPattern + #")\s+(\+ .+)$"#) {
            var translation = recognize(Group(text: parts[0], parenthesized: inParentheses))
            translation.note = parts[1]
            return translation
        }
        // A translation as GoodTools names it, "T+Eng1.03_Group", or as some releases do,
        // "T-En by Jane v1.0" or "T-En v1.0 by Jane".
        if let parts = optionalMatchGroups(
            in: group,
            pattern: #"(?i)^\s*T[+\-]([A-Za-z]{2,3})(?:\s+by\s+(.+?))?(?:\s+v("# + versionPattern + #"))?\s*$"#
        ) ?? optionalMatchGroups(
            in: group,
            pattern: #"(?i)^\s*T[+\-]([A-Za-z]{2,3})\s+v("# + versionPattern + #")\s+by\s+(.+?)\s*$"#
        ).map({ [$0[0], $0[2], $0[1]] }) ?? goodToolsTranslation(group), parts[1] != nil || parts[2] != nil {
            result.values[.translation] = parts[0]
            result.values[.author] = parts[1]
            result.values[.versionString] = parts[2]
            result.isHack = true
            result.credit = true
            result.describesModification = !inParentheses
            result.recognized = true
            return result
        }
        // A hack as released: "Night patch by Jane v0.3", or "Hack by Jane" with no title of
        // its own. In parentheses it needs a version or a hack word, so a credit such as
        // "(Music by Izma)" isn't taken for one.
        if let parts = optionalMatchGroups(
            in: group,
            pattern: #"(?i)^\s*(.+?)\s+by\s+(.+?)(?:\s+v("# + versionPattern + #"))?\s*$"#
        ), let title = parts[0], let by = parts[1],
           !inParentheses || parts[2] != nil
            || title.range(of: #"(?i)\b(?:hack(?:ed)?|patch|fix|mod)\b"#, options: .regularExpression) != nil {
            if title.range(of: #"(?i)^(?:ROM\s+)?Hack(?:ed)?$"#, options: .regularExpression) == nil {
                result.values[.hackTitle] = title
            }
            result.values[.author] = by
            result.values[.versionString] = parts[2]
            result.isHack = true
            result.credit = true
            result.describesModification = !inParentheses
            result.recognized = true
            return result
        }
        // A hack exported without an author: "[Nueva v1.0]", or "[Hack v1.3]" with no title.
        if !inParentheses, let parts = optionalMatchGroups(
            in: group,
            pattern: #"^\s*(.+?)\s+v("# + versionPattern + #")\s*$"#
        ), let title = parts[0] {
            if title.range(of: #"(?i)^(?:ROM\s+)?Hack(?:ed)?$"#, options: .regularExpression) == nil {
                result.values[.hackTitle] = title
            }
            result.values[.versionString] = parts[1]
            result.isHack = true
            result.credit = true
            result.describesModification = true
            result.recognized = true
            return result
        }
        // A No-Intro date, "(2016-06-09)", which names a build as a date stamp does.
        if let parts = optionalMatchGroups(in: group, pattern: #"^\s*((?:19|20)[0-9]{2})-?([0-9]{2})-?([0-9]{2})\s*$"#),
           let year = parts[0], let month = parts[1], let day = parts[2], isDateVersion("\(year).\(month).\(day)", legacy: legacy) {
            result.values[.versionString] = "\(year).\(month).\(day)"
            result.recognized = true
            return result
        }
        // A build named by a date and a word: "[unfinished 2026-12-23]".
        if let parts = optionalMatchGroups(in: group, pattern: #"^\s*(.+?)\s+((?:19|20)[0-9]{2})-([0-9]{2})-([0-9]{2})\s*$"#),
           let label = parts[0], let year = parts[1], let month = parts[2], let day = parts[3],
           isDateVersion("\(year).\(month).\(day)", legacy: legacy) {
            result.values[.versionString] = "\(year).\(month).\(day)"
            result.values[.status] = canonicalStatus(label) ?? label
            result.recognized = true
            return result
        }
        let tokens = group.split(separator: ",", omittingEmptySubsequences: false)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        if !tokens.isEmpty && tokens.allSatisfy({ regions.contains($0) }) {
            result.values[.region] = tokens.joined(separator: ", ")
            result.recognized = true
        } else if !tokens.isEmpty && tokens.allSatisfy({ languages.contains($0) }) {
            result.values[.language] = tokens.joined(separator: ", ")
            result.recognized = true
        }
        if let value = captures(in: group, pattern: #"(?i)^\s*Rev(?:ision)?\s+([0-9]+|[A-Z])\s*$"#).first {
            result.values[.revision] = value
            result.recognized = true
        }
        // Retail revisions are a number or a letter. Homebrew uses "Rev 0.2.0" for its version.
        if let value = captures(in: group, pattern: #"(?i)^\s*Rev(?:ision)?\s+([0-9]+\.[0-9]+(?:\.[0-9]+){0,2}"# + versionSuffixPattern + #")\s*$"#).first {
            result.values[.versionString] = value
            result.recognized = true
        }
        // A dotted number needs no "v", unless it is a year and month as in "(1994.4)", and words
        // after either name the variant: "[v1.2 beta]".
        if let parts = optionalMatchGroups(in: group, pattern: #"(?i)^\s*v(?:er(?:sion)?)?\.?\s*("# + versionPattern + #")(?:(?:\s+|_+(?=[A-Za-z]))(.+?))?\s*$"#)
            ?? optionalMatchGroups(in: group, pattern: #"^\s*(?!(?:19|20)[0-9]{2}\.[0-9]{1,2}\s*$)("# + dottedVersionPattern + #")(?:(?:\s+|_+(?=[A-Za-z]))(.+?))?\s*$"#) {
            result.values[.versionString] = parts[0]
            result.values[.status] = parts[1].map { canonicalStatus($0) ?? $0 }
            result.recognized = true
        }
        if let value = firstCapture(in: group, patterns: [
            #"(?i)^\s*Base(?:\s+(?:Game|Title))?\s*[:\-]\s*(.+?)\s*$"#,
        ]) {
            result.values[.baseTitle] = value
            result.isHack = true
            result.recognized = true
        }
        if let value = firstCapture(in: group, patterns: [
            #"(?i)^\s*Hack(?:\s+Title)?\s*[:\-]\s*(.+?)\s*$"#,
        ]) {
            result.values[.hackTitle] = value
            result.isHack = true
            result.recognized = true
        }
        if let value = firstCapture(in: group, patterns: [
            #"(?i)^\s*(?:Hack(?:ed)?\s+)?by\s+(.+?)\s*$"#,
            #"(?i)^\s*Author(?:s)?\s*[:\-]\s*(.+?)\s*$"#,
        ]) {
            result.values[.author] = value
            if group.range(of: #"(?i)^\s*Hack(?:ed)?\s+by\s+"#, options: .regularExpression) != nil {
                result.isHack = true
            }
            result.recognized = true
        }
        if let value = firstCapture(in: group, patterns: [
            #"(?i)^\s*Translation(?:\s+Language)?\s*[:\-]\s*(.+?)\s*$"#,
            #"(?i)^\s*(.+?)\s+Translation\s*$"#,
            #"(?i)^\s*T[+\-]([A-Za-z]{2,3})\s*$"#,
        ]) {
            result.values[.translation] = value
            result.isHack = true
            result.recognized = true
        }
        if let value = canonicalStatus(group) {
            result.values[.status] = value
            result.recognized = true
        }
        if group.range(of: #"(?i)^\s*(?:Aftermarket|Unl)\s*$"#, options: .regularExpression) != nil {
            result.recognized = true
        }
        if group.range(
            of: #"(?i)^\s*(?:(?:ROM\s+)?Hack|h[0-9]*)\s*$"#,
            options: .regularExpression
        ) != nil {
            result.isHack = true
            result.recognized = true
        }
        return result
    }

    public static func parse(filename: String) -> FilenameMetadata {
        parse(filename: filename, legacy: false)
    }

    /// Startup runs this pass on every launch. Keep its eligibility, ordering and confidence
    /// independent of richer import suggestions for files the player added earlier.
    static func maintenanceVersion(filename: String) -> (String, NamingSuggestionConfidence)? {
        let naming = parse(filename: filename, legacy: true)
        return naming.buildMetadata.versionString.map { ($0, naming.confidence) }
    }

    private static func parse(filename: String, legacy: Bool) -> FilenameMetadata {
        let decodedFilename = filename.removingPercentEncoding ?? filename
        let originalBase = (decodedFilename as NSString).deletingPathExtension
        let base = restoringVersionDots(originalBase)
        var scan = Scan(base)
        if legacy {
            let start = base.firstIndex { $0 == "(" || $0 == "[" } ?? base.endIndex
            scan.title = String(base[..<start])
            scan.groups = captures(in: base, pattern: #"\(([^()]*)\)"#).map {
                Group(text: spacedCredit($0), parenthesized: true)
            } + captures(in: base, pattern: #"\[([^\[\]]*)\]"#).map {
                Group(text: spacedCredit($0), parenthesized: false)
            }
            scan.remainder = String(base[start...])
            scan.malformed = nil
        }
        if scan.malformed != nil && scan.groups.isEmpty {
            return FilenameMetadata(originalBaseName: originalBase, suggestedTitle: originalBase,
                suggestedBuildName: "Original", normalizedFilename: filename, releaseKind: .standard,
                confidence: .low, parentheticalGroups: [], bracketGroups: [], unknownGroups: [originalBase])
        }
        if !legacy {
            scan.groups = scan.groups.map { Group(text: spacedCredit($0.text), parenthesized: $0.parenthesized) }
        }
        let parenthetical = scan.groups.filter(\.parenthesized).map(\.text)
        let bracketed = scan.groups.filter { !$0.parenthesized }.map(\.text)
        let title = joiningDottedWords(scan.title.trimmingCharacters(in: .whitespacesAndNewlines))
        if let text = trailingText(scan.remainder) {
            scan.groups.append(Group(text: text, parenthesized: true, trailing: true))
        }
        let suffixRange = title.range(of: #"(?i)\s+v"# + versionPattern + #"$"#, options: .regularExpression)
        let evidence = Resolution(scan.groups, legacy: legacy, hasTitleVersion: suffixRange != nil)
        let isHack = evidence.isHack
        let describesModification = evidence.describesModification
        // A second decoding pass must not reinterpret an escaped literal percent sequence.
        let escapedLiteral = decodedFilename != filename && decodedFilename.removingPercentEncoding.map { $0 != decodedFilename } == true
        var preserveOriginal = evidence.preserveOriginal || scan.malformed != nil || escapedLiteral
        var unknownGroups = evidence.unknown
        if let malformed = scan.malformed { unknownGroups.append(malformed) }
        var region = evidence.values[.region]
        var language = evidence.values[.language]
        let revision = evidence.values[.revision]
        var version = evidence.values[.versionString]
        var baseTitle = evidence.values[.baseTitle]
        var hackTitle = evidence.values[.hackTitle]
        let author = evidence.values[.author]
        let translation = evidence.values[.translation]
        var status = evidence.values[.status]
        if let trailing = evidence.trailing {
            // The words after a tag hold the version, or say which build of it this is, as in
            // "Example [v1.0] night fix".
            if version == nil, let stamp = versionStamp(in: "- \(trailing)", legacy: legacy) ?? dateStamp(in: "- \(trailing)", legacy: legacy) {
                version = stamp.version
                status = status ?? stamp.variant.map { canonicalStatus($0) ?? $0 }
            } else if version != nil && status == nil {
                status = trailing
            } else {
                unknownGroups.append(trailing)
                preserveOriginal = true
            }
        }
        // Homebrew releases commonly put an explicit numeric version at the end of the title.
        var cleanTitle: String
        if let suffixRange {
            let suffix = title[suffixRange].trimmingCharacters(in: .whitespacesAndNewlines)
            let value = String(suffix.dropFirst())
            if let version, value != version {
                unknownGroups.append(suffix)
                preserveOriginal = true
            }
            version = version ?? value
            cleanTitle = String(title[..<suffixRange.lowerBound])
        } else {
            cleanTitle = title
        }
        // A version word mid-name, as in "Moon-Garden-Coop-v5-Stability" or
        // "pixel-pond-live-0.3.0+live1": the words after it describe the variant.
        if version == nil, let stamp = versionStamp(in: cleanTitle, legacy: legacy) {
            version = stamp.version
            status = status ?? stamp.variant.map { canonicalStatus($0) ?? $0 }
            cleanTitle = stamp.title
        }
        // Builds from game jams and nightlies are often stamped with a date, as in
        // "AeonMetalFighters_20261006_classic". The date becomes the version and the words after
        // it describe the variant.
        if version == nil, let stamp = dateStamp(in: cleanTitle, legacy: legacy) {
            version = stamp.version
            status = status ?? stamp.variant
            cleanTitle = stamp.title
        }
        // A status can follow a joined name with no version, as in "Pixel-Pond-GBC-alpha.21".
        if version == nil, status == nil, let stamp = statusStamp(in: cleanTitle) {
            status = stamp.status
            cleanTitle = stamp.title
        }
        // Region, language and system words end a joined name, as in "Pixel_Pond_GBC_World_En".
        if let tail = tagTail(in: cleanTitle, regions: regions, languages: languages) {
            if let region, let other = tail.region, region != other { preserveOriginal = true }
            if let language, let other = tail.language, language != other { preserveOriginal = true }
            region = region ?? tail.region
            language = language ?? tail.language
            cleanTitle = tail.title
        }
        // A stamp after " - " leaves the dash: "Brainrot Port - 2026-10-14" is "Brainrot Port".
        cleanTitle = cleanTitle.trimmingCharacters(in: CharacterSet(charactersIn: " -_:\u{2013}\u{2014}"))
        if !cleanTitle.contains(" ") {
            cleanTitle = spacedTitle(cleanTitle)
        }

        if isHack, !describesModification, baseTitle == nil, hackTitle == nil,
           let separator = cleanTitle.range(of: " - ") {
            baseTitle = String(cleanTitle[..<separator.lowerBound]).trimmingCharacters(in: .whitespaces)
            hackTitle = String(cleanTitle[separator.upperBound...]).trimmingCharacters(in: .whitespaces)
        }
        if isHack {
            baseTitle = baseTitle ?? cleanTitle
            hackTitle = hackTitle ?? cleanTitle
        }

        if evidence.conflicts.contains(.versionString) { version = nil }
        if evidence.conflicts.contains(.region) { region = nil }
        if evidence.conflicts.contains(.language) { language = nil }
        if evidence.conflicts.contains(.status) { status = nil }
        let metadata = BuildImportMetadata(
            region: region,
            language: language,
            revision: revision,
            versionString: version,
            baseTitle: baseTitle,
            hackTitle: hackTitle,
            author: author,
            translation: translation,
            status: status
        )
        let releaseKind: FilenameReleaseKind = isHack
            ? .romHack
            : (version == nil && status == nil ? .standard : .development)
        let suggestedTitle = (hackTitle ?? cleanTitle).isEmpty ? originalBase : (hackTitle ?? cleanTitle)
        let confidence: NamingSuggestionConfidence
        if (!legacy && preserveOriginal) || (releaseKind == .standard && metadata == BuildImportMetadata()) {
            confidence = .low
        } else if isHack, baseTitle == hackTitle {
            confidence = .medium
        } else {
            confidence = .high
        }
        let suggestedBuildName = buildName(for: releaseKind, metadata: metadata)
        let normalizedFilename = preserveOriginal ? filename : canonicalFilename(
            fileExtension: (decodedFilename as NSString).pathExtension.lowercased(),
            title: cleanTitle,
            metadata: metadata,
            unknownGroups: unknownGroups
        )

        var parsed = FilenameMetadata(
            originalBaseName: originalBase,
            suggestedTitle: suggestedTitle,
            suggestedBuildName: suggestedBuildName,
            normalizedFilename: normalizedFilename,
            releaseKind: releaseKind,
            confidence: confidence,
            parentheticalGroups: parenthetical,
            bracketGroups: bracketed,
            unknownGroups: unknownGroups,
            buildMetadata: metadata
        )
        parsed.explicitFields = Set(evidence.values.keys).subtracting(evidence.uncertainFields)
        if !evidence.layeredCreditIndices.isEmpty {
            if suffixRange != nil, version != nil { parsed.explicitFields.insert(.versionString) }
            let originalGroups = Scan(originalBase).groups
            parsed.patchLiteralGroups = evidence.patchLiteralIndices.map { originalGroups[$0].literal }
            parsed.layeredCreditGroups = evidence.layeredCreditIndices.map { originalGroups[$0].literal }
        }
        return parsed
    }

    static func buildName(for kind: FilenameReleaseKind, metadata: BuildImportMetadata) -> String {
        var parts: [String] = []
        if let version = metadata.versionString {
            parts.append(isDateVersion(version) ? version.replacingOccurrences(of: ".", with: "-") : "v\(version)")
        }
        if let revision = metadata.revision { parts.append("Rev \(revision)") }
        if let status = metadata.status { parts.append(status) }
        if let translation = metadata.translation {
            // Keep the display label stable across the GoodTools spelling used on export.
            let label = goodToolsLanguage(for: translation) == "Eng" ? "En" : translation
            parts.append("\(label) Translation")
        }
        if parts.isEmpty, let region = metadata.region { parts.append(region) }
        if parts.isEmpty { return kind == .romHack ? "Hack" : "Original" }
        return parts.joined(separator: " · ")
    }

    /// A date version, "2026.10.06", reads as a date in a Build name: "2026-10-06".
    static func isDateVersion(_ version: String, legacy: Bool = false) -> Bool {
        guard version.range(of: #"^(?:19|20)[0-9]{2}\.(?:0[1-9]|1[0-2])\.(?:0[1-9]|[12][0-9]|3[01])$"#, options: .regularExpression) != nil else { return false }
        if legacy { return true }
        let parts = version.split(separator: ".").compactMap { Int($0) }
        guard parts.count == 3 else { return false }
        return DateComponents(year: parts[0], month: parts[1], day: parts[2]).isValidDate(in: Calendar(identifier: .gregorian))
    }

    /// Words an all-lowercase name keeps in capitals: "mole_mania_dx" is "Mole Mania DX".
    private static let uppercaseWords: Set<String> = ["dx", "gb", "gbc", "sgb", "rpg", "ii", "iii", "iv"]

    private static func capitalized(_ word: String) -> String {
        uppercaseWords.contains(word) ? word.uppercased() : word.prefix(1).uppercased() + word.dropFirst()
    }

    /// Spaces out a name with no spaces, as homebrew downloads are often named: underscores become
    /// spaces, camel case splits ("MoonGarden", "GBStudioDemo"), and an all-lowercase name is
    /// capitalized. Hyphens stay, so "Pac-Man" keeps its title, and a lone lowercase letter stays
    /// joined, so "iPhone" isn't split.
    private static func spacedTitle(_ title: String) -> String {
        var words: [String] = []
        for part in title.split(separator: "_") {
            let characters = Array(part)
            var word = ""
            for (index, character) in characters.enumerated() {
                let previous = index > 0 ? characters[index - 1] : nil
                let next = index + 1 < characters.count ? characters[index + 1] : nil
                let startsWord = character.isUppercase && word.count > 1 && (
                    previous?.isLowercase == true
                        || (previous?.isUppercase == true && next?.isLowercase == true)
                )
                if startsWord {
                    words.append(word)
                    word = ""
                }
                word.append(character)
            }
            if !word.isEmpty { words.append(word) }
        }
        return capitalizedIfLowercase(words, in: title).joined(separator: " ")
    }

    /// The words of a joined name, split at spaces and underscores, and at hyphens when it has no
    /// spaces, so "R-Type v2" keeps "R-Type" while "Moon-Garden-v5" is three words.
    private static func joinedWords(_ title: String) -> [String] {
        let splitsHyphens = !title.contains(" ")
        return title.split(whereSeparator: { $0 == " " || $0 == "_" || (splitsHyphens && $0 == "-") }).map(String.init)
    }

    /// An all-lowercase name's words capitalized, as "pixel-pond" reads "Pixel Pond".
    private static func capitalizedIfLowercase(_ words: [String], in title: String) -> [String] {
        title.allSatisfy({ !$0.isUppercase }) ? words.map(capitalized) : words
    }

    /// What brackets leave around a version when a download replaces them, as in "Example -v1.2-".
    private static let stampEdges = CharacterSet(charactersIn: "-+.")

    /// The words after a version as the variant. In a name with spaces, "2" or "copy" is what Files
    /// adds to a second download and names nothing.
    private static func variantName(_ words: ArraySlice<String>, in title: String) -> String? {
        let variant = words.map { $0.trimmingCharacters(in: stampEdges) }.filter { !$0.isEmpty }.joined(separator: " ")
        return variant.isEmpty || (title.contains(" ") && isCopyMarker(variant)) ? nil : variant
    }

    private static func isCopyMarker(_ text: String) -> Bool {
        text.range(of: #"(?i)^(?:copy(?: [0-9]{1,2})?|[0-9]{1,2})$"#, options: .regularExpression) != nil
    }

    /// The words outside the tags in `text`, which starts at the first tag, or nil when they are only
    /// separators, a copy marker or a repeated file extension.
    private static func trailingText(_ text: String) -> String? {
        let words = text
            .replacingOccurrences(of: #"\([^()]*\)|\[[^\[\]]*\]"#, with: " ", options: .regularExpression)
            .replacingOccurrences(of: #"(?i)\.(?:gbc?|gba)\s*$"#, with: "", options: .regularExpression)
            .split(whereSeparator: { $0 == " " || $0 == "_" })
        let trailing = words.joined(separator: " ").trimmingCharacters(in: CharacterSet(charactersIn: " -+."))
        return trailing.isEmpty || isCopyMarker(trailing) ? nil : trailing
    }

    /// A credit joined by underscores, "Night_patch_by_Jane_v0.3", with its spaces back. Other tags
    /// keep their underscores, which GoodTools uses in "T+Eng1.03_Jane".
    static func spacedCredit(_ group: String) -> String {
        !group.contains(" ") && group.range(of: "_by_", options: .caseInsensitive) != nil
            ? group.replacingOccurrences(of: "_", with: " ") : group
    }

    /// The dots of a version that another app saved as underscores, "[v1_4_0-rc1]". Numbers
    /// need a "v", to fill the start of a tag, or to be three or more after a space or hyphen, so
    /// other underscores stay.
    private static func restoringVersionDots(_ name: String) -> String {
        let suffix = #"(?:-[0-9A-Za-z]+(?:_[0-9]{1,3})?)?(?:\+[0-9A-Za-z-]+(?:_[0-9]{1,3})?)?(?![0-9A-Za-z])"#
        let pattern = #"(?i)(?:(?<![0-9A-Z])v[0-9]+(?:_[0-9]{1,3}){1,3}|(?<=[\[(])[0-9]{1,3}(?:_[0-9]{1,3}){1,3}"#
            + #"|(?<=[ -])[0-9]{1,3}(?:_[0-9]{1,3}){2,3})"# + suffix
        guard let expression = try? NSRegularExpression(pattern: pattern) else { return name }
        var restored = name
        // One character replaces another, so each match keeps its place in the name.
        for match in expression.matches(in: name, range: NSRange(name.startIndex..<name.endIndex, in: name)) {
            guard let range = Range(match.range, in: restored) else { continue }
            restored.replaceSubrange(range, with: restored[range].replacingOccurrences(of: "_", with: "."))
        }
        return restored
    }

    /// A name joined by dots, as GitHub renames release files, "Moon.Garden.v1.2", with underscores
    /// for the dots around its version. Without a version or date the dots stay, so "Dr.Mario" keeps
    /// its title.
    private static func joiningDottedWords(_ title: String) -> String {
        guard !title.contains(" ") else { return title }
        let suffix = #"(?:-[0-9A-Za-z]+(?:\.[0-9]+)?)?(?:\+[0-9A-Za-z-]+)?"#
        for version in [#"[vV][0-9]+(?:\.[0-9]+){0,3}"# + suffix, #"(?:19|20)[0-9]{2}-[0-9]{2}-[0-9]{2}"#,
                        #"(?<![-._]v?[0-9]{1,8}\.)[0-9]+(?:\.[0-9]+){1,3}"# + suffix] {
            guard let parts = optionalMatchGroups(in: title, pattern: #"^(.*?[A-Za-z].*?)\.+("# + version + #")(?:\.+(.*))?$"#),
                  let name = parts[0], let stamp = parts[1] else { continue }
            return ([name, stamp] + [parts[2]].compactMap { $0 }.filter { !$0.isEmpty })
                .enumerated().map { $0.offset == 1 ? $0.element : $0.element.replacingOccurrences(of: ".", with: "_") }
                .joined(separator: "_")
        }
        return title
    }

    /// A "v" version word after at least one title word, separated by spaces or underscores, or by
    /// hyphens in a name that has no spaces, so "R-Type v2" keeps its title. The title words are
    /// joined with spaces, and the words after the version are the variant.
    private static func versionStamp(in title: String, legacy: Bool) -> (title: String, version: String, variant: String?)? {
        // A joined prerelease with build metadata must survive hyphen splitting.
        if !legacy, let parts = firstMatchGroups(in: title, pattern: #"(?i)^(.+)[_-]v("# + dottedVersionPattern + #")$"#),
           parts[1].contains("+") && parts[1].contains("-") {
            return (parts[0], parts[1], nil)
        }
        let words = joinedWords(title)
        guard words.count >= 2 else { return nil }
        // A bare number needs a dot to count, so "Mega Man 2" keeps its 2.
        let bareVersion = #"^("# + dottedVersionPattern + #")$"#
        for index in stride(from: words.count - 1, through: 1, by: -1) {
            let word = words[index].trimmingCharacters(in: stampEdges)
            guard let value = captures(in: word, pattern: #"(?i)^v("# + versionPattern + #")$"#).first
                ?? captures(in: word, pattern: bareVersion).first
            else { continue }
            var titleWords = Array(words[..<index])
            // "Rev" or "Version" naming the version isn't part of the title: "Pixel_Pond_Rev_0.4.0".
            if titleWords.count >= 2, ["rev", "revision", "version", "ver"].contains(titleWords[titleWords.count - 1].lowercased()) {
                titleWords.removeLast()
            }
            titleWords = capitalizedIfLowercase(titleWords, in: title)
            // In a joined name the separators stand in for the version's dots: "mole_mania_dx_v1_3" is 1.3.
            var version = value
            var variantStart = index + 1
            if !title.contains(" "), value.allSatisfy(\.isNumber) {
                while variantStart < words.count, variantStart - index < 4,
                      words[variantStart].count <= 3, words[variantStart].allSatisfy(\.isNumber) {
                    version += "." + words[variantStart]
                    variantStart += 1
                }
            }
            return (titleWords.joined(separator: " "), version, variantName(words[variantStart...], in: title))
        }
        return nil
    }

    /// A date stamp after at least one title word, as "20261006" or "2026-10-06", separated by
    /// spaces or underscores, or by hyphens in a name that has no spaces, as in
    /// "brainrot-port-2026-10-14". Words after it are the variant.
    private static func dateStamp(in title: String, legacy: Bool) -> (title: String, version: String, variant: String?)? {
        let words = joinedWords(title)
        guard words.count >= 2 else { return nil }
        for index in stride(from: words.count - 1, through: 1, by: -1) {
            // Split hyphens leave a date as three words: "2026", "10", "14".
            let isSplit = !title.contains(" ") && words[index].count == 4 && index + 2 < words.count
                && words[index + 1].count == 2 && words[index + 2].count == 2
            let word = words[index].trimmingCharacters(in: stampEdges)
            let dateWords = isSplit ? Array(words[index...(index + 2)]) : [word]
            let digits = dateWords.joined().replacingOccurrences(of: "-", with: "")
            guard digits.count == 8, digits.allSatisfy(\.isNumber),
                  isSplit || word.count == 8
                    || word.range(of: #"^[0-9]{4}-[0-9]{2}-[0-9]{2}$"#, options: .regularExpression) != nil
            else { continue }
            let version = "\(digits.prefix(4)).\(digits.dropFirst(4).prefix(2)).\(digits.suffix(2))"
            guard isDateVersion(version, legacy: legacy) else { continue }
            var titleWords = Array(words[..<index])
            titleWords = capitalizedIfLowercase(titleWords, in: title)
            return (titleWords.joined(separator: " "), version, variantName(words[(index + dateWords.count)...], in: title))
        }
        return nil
    }

    /// The words that end a joined name with a system, region or language, as in
    /// "Pixel_Pond_GBC_World_En", which are tags and not part of the title. They are only read when
    /// the run names a system, or both a region and a language: a lone "World", "It" or "No" could be
    /// part of a title, as in "Super Mario World".
    private static func tagTail(
        in title: String, regions: Set<String>, languages: Set<String>
    ) -> (title: String, region: String?, language: String?)? {
        let words = joinedWords(title)
        guard words.count >= 2 else { return nil }
        let systems: Set<String> = ["gb", "gbc", "dmg", "cgb"]
        var end = words.count
        var foundRegions: [String] = []
        var foundLanguages: [String] = []
        var sawSystem = false
        while end > 1 {
            let word = words[end - 1]
            if systems.contains(word.lowercased()) {
                sawSystem = true
            } else if let region = regions.first(where: { $0.caseInsensitiveCompare(word) == .orderedSame }) {
                foundRegions.insert(region, at: 0)
            } else if let language = languages.first(where: { $0.caseInsensitiveCompare(word) == .orderedSame }) {
                foundLanguages.insert(language, at: 0)
            } else {
                break
            }
            end -= 1
        }
        guard end < words.count, sawSystem || (!foundRegions.isEmpty && !foundLanguages.isEmpty) else { return nil }
        var titleWords = Array(words[..<end])
        titleWords = capitalizedIfLowercase(titleWords, in: title)
        return (
            titleWords.joined(separator: " "),
            foundRegions.isEmpty ? nil : foundRegions.joined(separator: ", "),
            foundLanguages.isEmpty ? nil : foundLanguages.joined(separator: ", ")
        )
    }

    /// A status word with its number, "alpha.21", "alpha-21", "alpha21" or "rc1", after at least one
    /// title word, separated by spaces or underscores, or by hyphens in a name that has no spaces.
    /// "alpha" and "beta" count without a number; the other words could end a title, so they need one.
    private static func statusStamp(in title: String) -> (title: String, status: String)? {
        let words = joinedWords(title)
        guard words.count >= 2 else { return nil }
        let statusWords = "alpha|beta|rc|proto|prototype|preview|demo"
        let pattern = #"(?i)^("# + statusWords + #")\.?([0-9]+)?$"#
        for index in (1..<words.count).reversed() {
            guard let parts = optionalMatchGroups(in: words[index], pattern: pattern),
                  let word = parts[0] else { continue }
            var tail = words[(index + 1)...]
            var number = parts[1]
            if number == nil, let next = tail.first, next.allSatisfy(\.isNumber) {
                number = tail.removeFirst()
            }
            // Only a numbered status can introduce a variant. "Beta Force" can be a title.
            guard number != nil || (tail.isEmpty && ["alpha", "beta"].contains(word.lowercased())),
                  let status = canonicalStatus(number.map { "\(word) \($0)" } ?? word)
            else { continue }
            let name = capitalizedIfLowercase(Array(words[..<index]), in: title).joined(separator: " ")
            let variant = variantName(tail, in: title).map {
                capitalizedIfLowercase($0.components(separatedBy: " "), in: $0).joined(separator: " ")
            }
            return (name, variant.map { "\(status) \($0)" } ?? status)
        }
        return nil
    }

    static func canonicalStatus(_ value: String) -> String? {
        if let parts = firstMatchGroups(
            in: value,
            pattern: #"(?i)^\s*(alpha|beta|demo|prototype|proto|preview|release candidate|rc|final)(?:\s+|\s*\.\s*)?([0-9]+)(?:\s+(.+?))?\s*$"#
        ), let status = canonicalStatus(parts[0]) {
            return ([status] + parts.dropFirst()).joined(separator: " ")
        }
        switch value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "alpha": return "Alpha"
        case "beta": return "Beta"
        case "demo": return "Demo"
        case "prototype", "proto": return "Prototype"
        case "preview": return "Preview"
        case "release candidate", "rc": return "RC"
        case "final": return "Final"
        case "sample": return "Sample"
        case "kiosk": return "Kiosk"
        case "debug": return "Debug"
        default: return nil
        }
    }

    private static func firstCapture(in value: String, patterns: [String]) -> String? {
        patterns.lazy.compactMap { captures(in: value, pattern: $0).first }.first
    }

    private enum GoodToolsDumpFlag { case modified, described }

    /// GoodTools' bracketed dump codes: [!] verified, [a1] alternate, [b1] bad, [o1] overdump,
    /// [p1] pirate, [x] bad checksum, [c] cracked, [BF] bung fix, and GoodGBx's [C] and [S]
    /// describe the copy; [t1] trained, [f1] fixed and hacks such as [h1], [h1C], [hI] or [hM04]
    /// modify it.
    private static func goodToolsDumpFlag(_ group: String) -> GoodToolsDumpFlag? {
        let code = group.trimmingCharacters(in: .whitespaces)
        if code.range(of: #"^(?:[tf][0-9]*|h[0-9A-Z]*)$"#, options: .regularExpression) != nil { return .modified }
        if code.range(of: #"^(?:!p?|[abop][0-9]*|x|c|BF|C|S)$"#, options: .regularExpression) != nil { return .described }
        return nil
    }

    /// GoodTools' translation code, "T+Eng1.03_Group", as [language, author, version]. The language
    /// can be any name the exporter wrote, as in "T+Vietnamese1.0_Jane". With neither a version nor
    /// GoodTools' underscore, the language must be a known code, so "T-Rex Runner" stays a title.
    private static func goodToolsTranslation(_ group: String) -> [String?]? {
        guard let parts = optionalMatchGroups(
            in: group,
            pattern: #"^\s*T[+\-]([A-Za-z]{2,}?)("# + versionPattern + #")?(?:([_ ])(.+?))?\s*$"#
        ), let language = parts[0] else { return nil }
        guard parts[1] != nil || parts[2] == "_" || goodToolsLanguageCodes[language.lowercased()] != nil else { return nil }
        return [language, parts[3], parts[1]]
    }

    /// GoodTools' short regions as No-Intro names them: "U" is "USA", and joined codes such as "UE"
    /// list each, in No-Intro's Japan, USA, Europe order, with all three being "World". "Nl" is left
    /// to No-Intro, which uses it for Dutch.
    private static func goodToolsRegion(_ group: String) -> String? {
        let code = group.trimmingCharacters(in: .whitespaces)
        let single: [String: String] = [
            "U": "USA", "E": "Europe", "J": "Japan", "W": "World", "A": "Australia", "B": "Brazil",
            "C": "China", "F": "France", "G": "Germany", "I": "Italy", "K": "Korea", "S": "Spain",
            "Sw": "Sweden", "D": "Netherlands", "UK": "United Kingdom",
            "As": "Asia", "Ca": "Canada", "Tw": "Taiwan",
        ]
        if let name = single[code] { return name }
        guard code.count > 1, code.allSatisfy({ "JUE".contains($0) }), Set(code).count == code.count else { return nil }
        if code.count == 3 { return "World" }
        return [("J", "Japan"), ("U", "USA"), ("E", "Europe")]
            .filter { code.contains($0.0) }.map(\.1).joined(separator: ", ")
    }

    /// Every capture group of the first match, nil where a group took no part in it.
    private static func optionalMatchGroups(in value: String, pattern: String) -> [String?]? {
        guard let expression = try? NSRegularExpression(pattern: pattern) else { return nil }
        let range = NSRange(value.startIndex..<value.endIndex, in: value)
        guard let match = expression.firstMatch(in: value, range: range) else { return nil }
        return (1..<match.numberOfRanges).map { index in
            Range(match.range(at: index), in: value).map { String(value[$0]) }
        }
    }

    private static func firstMatchGroups(in value: String, pattern: String) -> [String]? {
        guard let expression = try? NSRegularExpression(pattern: pattern) else { return nil }
        let range = NSRange(value.startIndex..<value.endIndex, in: value)
        guard let match = expression.firstMatch(in: value, range: range) else { return nil }
        return (1..<match.numberOfRanges).compactMap { index in
            guard let captureRange = Range(match.range(at: index), in: value) else { return nil }
            return String(value[captureRange])
        }
    }

    private static func captures(in value: String, pattern: String) -> [String] {
        guard let expression = try? NSRegularExpression(pattern: pattern) else { return [] }
        let range = NSRange(value.startIndex..<value.endIndex, in: value)
        return expression.matches(in: value, range: range).compactMap { match in
            guard match.numberOfRanges > 1,
                  let captureRange = Range(match.range(at: 1), in: value) else { return nil }
            return String(value[captureRange])
        }
    }
}
