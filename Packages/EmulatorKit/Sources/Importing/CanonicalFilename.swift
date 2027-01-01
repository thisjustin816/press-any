import Foundation

/// Names a ROM file the way No-Intro names a dump, then a hack or translation in brackets after
/// the base game's name, a translation in GoodTools' form:
/// "Title (Region) (Languages) (Rev X) (vX.Y) (Status) [Hack by Jane v0.3] [T+Eng1.03_Jane]".
/// A hack in a Game of its own, titled as the hack, is named by that title instead:
/// "Pokemon PureGreen (v2.7.8) [by Jane]".
extension FilenameMetadataParser {
    public static func canonicalFilename(
        fileExtension: String,
        title: String,
        metadata: BuildImportMetadata,
        unknownGroups: [String],
        separateBuildVersion: Bool = false
    ) -> String {
        let modified = isModification(metadata)
        // A hack without a recorded base is a hack of this title, so a hack title that repeats it
        // is no title of its own.
        var metadata = metadata
        if modified { metadata.baseTitle = metadata.baseTitle ?? title }
        if modified, let ownTitle = ownGameTitle(title, for: metadata) {
            // The region, languages and revision are the base dump's, so they stay out.
            let named = BuildImportMetadata(versionString: metadata.versionString, author: metadata.author, status: metadata.status)
            let translation = metadata.translation.map { ["T+\(goodToolsLanguage(for: $0))"] } ?? []
            return canonicalFilename(fileExtension: fileExtension, title: ownTitle, metadata: named,
                                     unknownGroups: translation + unknownGroups)
        }
        var groups: [String] = []
        if let region = metadata.region { groups.append("(\(region))") }
        if let language = metadata.language { groups.append("(\(noIntroLanguages(language)))") }
        if let revision = metadata.revision { groups.append("(Rev \(revision))") }
        if modified {
            if separateBuildVersion, let version = metadata.versionString {
                groups.append("(v\(version))")
                metadata.versionString = nil
            }
            groups += modificationGroups(for: metadata)
        } else {
            // No-Intro writes a date after the status, "(Beta) (2000-02-21)", which reads back as
            // the same date.
            let date = metadata.versionString.flatMap { isDateVersion($0) ? $0.replacingOccurrences(of: ".", with: "-") : nil }
            // Free-form variants are only meaningful next to their version or date.
            if let status = metadata.status, canonicalStatus(status) == nil, let version = metadata.versionString {
                groups.append(date.map { "(\(status) \($0))" } ?? "(v\(version) \(status))")
            } else {
                if let version = metadata.versionString, date == nil { groups.append("(v\(version))") }
                if let status = metadata.status { groups.append("(\(noIntroStatus(status)))") }
                if let date { groups.append("(\(date))") }
            }
            if let author = metadata.author { groups.append("[by \(author)]") }
        }
        groups += unknownGroups.map { "[\($0)]" }
        let name = noIntroTitle(metadata.baseTitle ?? title)
        let stem = ([name] + groups).filter { !$0.isEmpty }.joined(separator: " ")
        return fileExtension.isEmpty ? stem : "\(stem).\(fileExtension)"
    }

    /// The brackets that follow a base game's name for a hack or translation, then its status. A
    /// hack names itself with its author and version, "[Night patch by Jane v0.3]", or "[Hack by
    /// Jane v1.3]" without a title of its own. A translation takes GoodTools' form,
    /// "[T+Eng1.03_Jane]", and its credit goes with the hack when it's part of one.
    public static func modificationGroups(for metadata: BuildImportMetadata) -> [String] {
        let ownTitle = metadata.hackTitle.flatMap { hackTitle in
            metadata.baseTitle?.localizedCaseInsensitiveCompare(hackTitle) == .orderedSame ? nil : hackTitle
        }
        var groups: [String] = []
        if ownTitle != nil || metadata.translation == nil {
            let credit = [metadata.author.map { "by \($0)" }, metadata.versionString.map { "v\($0)" }]
            groups.append("[\(([ownTitle ?? "Hack"] + credit.compactMap { $0 }).joined(separator: " "))]")
            if let translation = metadata.translation { groups.append("[T+\(goodToolsLanguage(for: translation))]") }
        } else if let translation = metadata.translation {
            let version = metadata.versionString ?? ""
            let author = metadata.author.map { "_\($0)" } ?? ""
            groups.append("[T+\(goodToolsLanguage(for: translation))\(version)\(author)]")
        }
        if let status = metadata.status { groups.append("[\(noIntroStatus(status))]") }
        return groups
    }

    /// `title`, the Game's, when the hack lives in a Game of its own: one titled as the hack, not
    /// as its base game. A hack in its base game's Game, or a patch named for what it fixes, keeps
    /// the base game's name.
    static func ownGameTitle(_ title: String, for metadata: BuildImportMetadata) -> String? {
        guard let hackTitle = metadata.hackTitle, let baseTitle = metadata.baseTitle else { return nil }
        let key = GameMatcher.normalized(title)
        guard key == GameMatcher.normalized(hackTitle), key != GameMatcher.normalized(baseTitle) else { return nil }
        return title
    }

    private static func isModification(_ metadata: BuildImportMetadata) -> Bool {
        metadata.baseTitle != nil || metadata.hackTitle != nil || metadata.translation != nil
    }

    /// No-Intro titles are plain ASCII, with a subtitle after " - " and a leading article moved to
    /// the end of the main title: "Legend of Zelda, The - Link's Awakening".
    static func noIntroTitle(_ title: String) -> String {
        let plain = foldingLatinDiacritics(title).replacingOccurrences(of: ": ", with: " - ")
        let mainEnd = plain.range(of: " - ")?.lowerBound ?? plain.endIndex
        let main = plain[..<mainEnd]
        for article in ["The", "A", "An"] where main.hasPrefix("\(article) ") && main.count > article.count + 1 {
            return "\(main.dropFirst(article.count + 1)), \(article)\(plain[mainEnd...])"
        }
        return plain
    }

    /// "é" as "e", for each letter that folds to ASCII. Other scripts stay as written, since
    /// folding would strip the dakuten from kana and turn "ガ" into "カ".
    static func foldingLatinDiacritics(_ title: String) -> String {
        title.map { character in
            let folded = String(character).folding(options: .diacriticInsensitive, locale: nil)
            return folded.allSatisfy(\.isASCII) ? folded : String(character)
        }.joined()
    }

    /// No-Intro lists languages with a comma and no space: "En,Fr,De".
    private static func noIntroLanguages(_ languages: String) -> String {
        languages.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.joined(separator: ",")
    }

    /// No-Intro writes "Proto" where filenames often say "Prototype".
    private static func noIntroStatus(_ status: String) -> String {
        guard status.lowercased().hasPrefix("prototype") else { return status }
        return "Proto" + status.dropFirst("prototype".count)
    }

    /// GoodTools' three-letter language code for a translation tag: "Spanish", "Es" and "Spa" all
    /// become "Spa". An unknown name stays as written.
    static func goodToolsLanguage(for language: String) -> String {
        goodToolsLanguageCodes[language.trimmingCharacters(in: .whitespaces).lowercased()] ?? language
    }

    /// Language names and codes, lowercased, to GoodTools' three-letter code.
    static let goodToolsLanguageCodes: [String: String] = [
        "english": "Eng", "en": "Eng", "eng": "Eng",
        "japanese": "Jap", "ja": "Jap", "jap": "Jap", "jpn": "Jap",
        "french": "Fre", "fr": "Fre", "fre": "Fre", "fra": "Fre",
        "german": "Ger", "de": "Ger", "ger": "Ger", "deu": "Ger",
        "spanish": "Spa", "es": "Spa", "spa": "Spa",
        "italian": "Ita", "it": "Ita", "ita": "Ita",
        "portuguese": "Por", "pt": "Por", "por": "Por",
        "brazilian portuguese": "Bra", "pt-br": "Bra", "bra": "Bra",
        "dutch": "Dut", "nl": "Dut", "dut": "Dut", "nld": "Dut",
        "swedish": "Swe", "sv": "Swe", "swe": "Swe",
        "norwegian": "Nor", "no": "Nor", "nor": "Nor",
        "danish": "Dan", "da": "Dan", "dan": "Dan",
        "finnish": "Fin", "fi": "Fin", "fin": "Fin",
        "russian": "Rus", "ru": "Rus", "rus": "Rus",
        "polish": "Pol", "pl": "Pol", "pol": "Pol",
        "greek": "Gre", "el": "Gre", "gre": "Gre",
        "turkish": "Tur", "tr": "Tur", "tur": "Tur",
        "hungarian": "Hun", "hu": "Hun", "hun": "Hun",
        "catalan": "Cat", "ca": "Cat", "cat": "Cat",
        "hebrew": "Heb", "he": "Heb", "heb": "Heb",
        "arabic": "Ara", "ar": "Ara", "ara": "Ara",
        "chinese": "Chi", "zh": "Chi", "chi": "Chi",
        "korean": "Kor", "ko": "Kor", "kor": "Kor",
    ]
}

extension FilenameMetadata {
    /// Layered credits describe separate patches. Keep their text with the exported file, even
    /// when the Build only has room to store a single structured author and version.
    public func filenamePreservingLayeredCredits(
        fileExtension: String, title: String, metadata: BuildImportMetadata, includePatchNotes: Bool = false
    ) -> String? {
        guard !layeredCreditGroups.isEmpty else { return nil }
        let stem: String
        if title == suggestedTitle && metadata == buildMetadata {
            stem = originalBaseName
        } else {
            var reviewed = metadata
            // The source groups already carry their own credit. Only write changed values in
            // the reviewed portion, so an updated version cannot be attributed to the first layer.
            if reviewed.versionString == buildMetadata.versionString, !explicitFields.contains(.versionString) {
                reviewed.versionString = nil
            }
            if reviewed.author == buildMetadata.author, !explicitFields.contains(.author) { reviewed.author = nil }
            var edits: [String] = []
            if let hack = reviewed.hackTitle, hack != buildMetadata.hackTitle || explicitFields.contains(.hackTitle) {
                edits.append("[Hack - \(hack)]")
            }
            if let language = reviewed.translation,
               language != buildMetadata.translation || explicitFields.contains(.translation) {
                edits.append("[Translation - \(language)]")
            }
            reviewed.hackTitle = nil
            reviewed.translation = nil
            if reviewed.baseTitle == buildMetadata.baseTitle { reviewed.baseTitle = nil }
            // After reopening a patch, the suggested title may name the hack instead of the base.
            let base = title == suggestedTitle ? (buildMetadata.baseTitle ?? title) : title
            let name = FilenameMetadataParser.canonicalFilename(
                fileExtension: "", title: base, metadata: reviewed, unknownGroups: [], separateBuildVersion: true)
            let literals = includePatchNotes ? patchLiteralGroups : layeredCreditGroups
            stem = ([name] + edits + literals).joined(separator: " ")
        }
        return fileExtension.isEmpty ? stem : "\(stem).\(fileExtension)"
    }
}
