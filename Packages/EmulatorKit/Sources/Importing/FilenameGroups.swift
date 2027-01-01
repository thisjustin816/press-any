import EmulatorDomain
import Foundation

extension FilenameMetadataParser {
    struct Group {
        let text: String
        let parenthesized: Bool
        var trailing = false

        var literal: String {
            parenthesized ? "(\(text))" : "[\(text)]"
        }
    }

    /// Scan balanced outer groups only. A parenthesis in a patch credit belongs to that credit.
    struct Scan {
        var title = ""
        var groups: [Group] = []
        var remainder = ""
        var malformed: String?

        init(_ name: String) {
            var closers: [Character] = []
            var token = ""
            for index in name.indices {
                let character = name[index]
                if character == "(" || character == "[" {
                    closers.append(character == "(" ? ")" : "]")
                } else if character == ")" || character == "]" {
                    guard closers.popLast() == character else {
                        malformed = token + name[index...]
                        break
                    }
                    if closers.isEmpty {
                        groups.append(Group(text: String(token.dropFirst()), parenthesized: token.first == "("))
                        remainder.append(" ")
                        token = ""
                        continue
                    }
                }
                if !closers.isEmpty {
                    token.append(character)
                } else if groups.isEmpty {
                    title.append(character)
                } else {
                    remainder.append(character)
                }
            }
            if malformed == nil && !closers.isEmpty { malformed = token }
            if malformed != nil && groups.isEmpty { title = name }
        }
    }

    struct Recognition {
        var values: [MetadataField: String] = [:]
        var isHack = false
        var describesModification = false
        var recognized = false
        var credit = false
        var note: String?
    }

    /// Resolve occurrences, not tag strings. A conflict invalidates every candidate for that
    /// field. Two independent credits cannot share a single author, title and version slot.
    struct Resolution {
        var values: [MetadataField: String] = [:]
        var conflicts = Set<MetadataField>()
        var unknown: [String] = []
        var uncertainFields = Set<MetadataField>()
        var layeredCreditIndices: [Int] = []
        var patchLiteralIndices: [Int] = []
        var preserveOriginal = false
        var isHack = false
        var describesModification = false
        var trailing: String?

        init(_ groups: [Group], legacy: Bool, hasTitleVersion: Bool) {
            var candidates = groups.map { recognize($0, legacy: legacy) }
            if legacy {
                for (group, candidate) in zip(groups, candidates) {
                    if group.trailing && !candidate.recognized { trailing = group.text }
                    values.merge(candidate.values) { first, _ in first }
                    isHack = isHack || candidate.isHack
                    describesModification = describesModification || candidate.describesModification
                }
                return
            }
            let creditIndices = groups.indices.filter { !groups[$0].trailing && candidates[$0].credit }
            if creditIndices.count > 1 {
                // Preserve occurrences in source order, including repeated notes between credits.
                layeredCreditIndices = creditIndices
                patchLiteralIndices = groups.indices.filter {
                    !groups[$0].trailing && (candidates[$0].credit || !candidates[$0].recognized)
                }
                // Explicit Build fields describe the whole file. Credits keep their own literal values.
                for field in [MetadataField.versionString, .hackTitle, .translation, .author] {
                    if (field == .versionString && hasTitleVersion)
                        || candidates.contains(where: { !$0.credit && $0.values[field] != nil }) {
                        for index in creditIndices { candidates[index].values[field] = nil }
                    }
                }
            }
            let creditVersions = Set(creditIndices.compactMap { candidates[$0].values[.versionString] })
            var firstCredit: Recognition?
            for (group, candidate) in zip(groups, candidates) {
                if candidate.credit {
                    // Keep one coherent suggestion. Later credits stay verbatim in the filename.
                    if let firstCredit {
                        uncertainFields.formUnion(firstCredit.values.keys)
                        preserveOriginal = true
                        unknown.append(group.text)
                        continue
                    }
                    firstCredit = candidate
                }
                if !candidate.recognized {
                    if group.trailing {
                        trailing = group.text
                    } else {
                        unknown.append(group.text)
                        // Moving a parenthetical to brackets can turn it into a hack or dump flag.
                        if group.parenthesized && recognize(Group(text: group.text, parenthesized: false)).recognized {
                            preserveOriginal = true
                        }
                    }
                    continue
                }
                if let note = candidate.note {
                    unknown.append(note)
                    preserveOriginal = true
                }
                isHack = isHack || candidate.isHack
                describesModification = describesModification || candidate.describesModification
                for (field, value) in candidate.values {
                    if let previous = values[field], previous != value {
                        // A kiosk distribution tag can accompany a numbered release status.
                        if field == .status && value == "Kiosk" { continue }
                        conflicts.insert(field)
                        preserveOriginal = true
                    }
                    values[field] = value
                }
            }
            // The layers supply their own versions. The filename does not say which one names the Build.
            if creditVersions.count > 1 { conflicts.insert(.versionString) }
            for field in conflicts { values[field] = nil }
            if !conflicts.isEmpty {
                unknown = zip(groups, candidates).compactMap { group, candidate in
                    if !candidate.recognized || (!uncertainFields.isEmpty && candidate.credit)
                        || !conflicts.isDisjoint(with: candidate.values.keys) {
                        return group.text
                    }
                    return candidate.note
                }
            }
        }
    }
}
