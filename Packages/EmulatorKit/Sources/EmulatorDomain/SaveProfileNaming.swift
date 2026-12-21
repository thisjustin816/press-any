import Foundation

/// Names a Save Profile made from another one for a Build, such as Play with a Copy or Migrate a
/// Copy. The name comes from the save the lineage started at, so a copy of "Main for A" made for B
/// is "Main for B", never "Main for A for B".
public enum SaveProfileNaming {
    public static let buildSeparator = " for "

    /// "<base> for <Build>", where the base is `source`'s name with any " for <Build>" parts its
    /// lineage added taken off.
    public static func copyName(
        of source: SaveProfile,
        for build: Build,
        parent: (UUID) throws -> SaveProfile?
    ) rethrows -> String {
        try baseName(of: source, parent: parent) + buildSeparator + build.displayName
    }

    /// The name a save inherited from the start of its lineage. Each step up is taken only while
    /// the name is still exactly "<parent's base> for <something>", so a save the player renamed
    /// keeps the name they gave it, and a missing parent ends the walk.
    public static func baseName(
        of profile: SaveProfile,
        parent: (UUID) throws -> SaveProfile?
    ) rethrows -> String {
        var chain = [profile]
        var seen: Set<UUID> = [profile.id]
        while let id = lineageParentID(of: chain[chain.count - 1]), seen.insert(id).inserted,
              let next = try parent(id) {
            chain.append(next)
        }
        var base = chain.removeLast().displayName
        while let child = chain.popLast() {
            base = child.displayName.hasPrefix(base + buildSeparator) ? base : child.displayName
        }
        return base
    }

    static let copySuffix = " Copy"

    /// The name Duplicate gives a copy of a save named `name`: "<base> Copy", then "<base> Copy 2"
    /// and on, where the base is `name` without a " Copy" or " Copy N" ending, so a copy of a copy
    /// is never "Main Copy Copy". `existing` holds the Game's names in use.
    public static func duplicateName(of name: String, existing: [String]) -> String {
        var base = name
        if let range = name.range(of: copySuffix, options: .backwards) {
            let rest = name[range.upperBound...]
            if rest.isEmpty || (rest.first == " " && rest.dropFirst().allSatisfy(\.isNumber) && rest.count > 1) {
                base = String(name[..<range.lowerBound])
            }
        }
        return availableName(base + copySuffix, existing: existing)
    }

    /// `name`, or "<name> N" from 2 on when a save in `existing` already has it.
    public static func availableName(_ name: String, existing: [String]) -> String {
        let taken = Set(existing)
        guard taken.contains(name) else { return name }
        var number = 2
        while taken.contains("\(name) \(number)") { number += 1 }
        return "\(name) \(number)"
    }

    /// The profile this one was made from: the GB Studio migration source, otherwise the copy
    /// source.
    public static func lineageParentID(of profile: SaveProfile) -> UUID? {
        profile.migratedFromProfileID ?? profile.pendingMigrationFromProfileID ?? profile.copiedFromProfileID
    }
}
