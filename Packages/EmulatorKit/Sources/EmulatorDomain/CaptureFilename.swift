import Foundation

/// The name a capture is shared under: the Game's title, the kind of capture and when it was made,
/// as in "Tetris Screenshot 2026-12-19 at 23.55.12.png", so shared files sort by game and then by
/// time.
public enum CaptureFilename {
    /// Longest the title part runs, in characters, which keeps the whole name well within what Files
    /// and Photos accept.
    static let maximumTitleLength = 80

    /// `fileExtension` is the shared file's, which for prints and recordings differs from the one
    /// they are kept in.
    public static func name(
        game: String?, kind: CaptureKind, takenAt: Date, fileExtension: String, timeZone: TimeZone = .current
    ) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let parts = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: takenAt)
        let stamp = String(
            format: "%04d-%02d-%02d at %02d.%02d.%02d",
            parts.year ?? 0, parts.month ?? 0, parts.day ?? 0, parts.hour ?? 0, parts.minute ?? 0, parts.second ?? 0
        )
        let title = game.map(cleanTitle) ?? ""
        let base = [title, kind.displayName, stamp].filter { !$0.isEmpty }.joined(separator: " ")
        return "\(base).\(fileExtension)"
    }

    /// `names` with a number added before the extension of each repeat, as in "Tetris Print
    /// 2026-12-19 at 23.55.12 2.png", since files shared together can't share a name.
    public static func unique(_ names: [String]) -> [String] {
        var used: Set<String> = []
        return names.map { name in
            guard used.contains(name) else {
                used.insert(name)
                return name
            }
            let url = URL(fileURLWithPath: name)
            let base = url.deletingPathExtension().lastPathComponent
            let suffix = url.pathExtension.isEmpty ? "" : ".\(url.pathExtension)"
            var number = 2
            while used.contains("\(base) \(number)\(suffix)") { number += 1 }
            let numbered = "\(base) \(number)\(suffix)"
            used.insert(numbered)
            return numbered
        }
    }

    /// A slash or colon would split the name into folders, and a leading dot would hide the file.
    private static func cleanTitle(_ title: String) -> String {
        let replaced = title.unicodeScalars.map { scalar -> String in
            if scalar == "/" || scalar == ":" || scalar == "\\" { return "-" }
            if CharacterSet.controlCharacters.contains(scalar) || CharacterSet.newlines.contains(scalar) { return " " }
            return String(scalar)
        }.joined()
        let words = replaced.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        var cleaned = String(words.drop { $0 == "." || $0 == " " })
        if cleaned.count > maximumTitleLength {
            cleaned = String(cleaned.prefix(maximumTitleLength)).trimmingCharacters(in: .whitespaces)
        }
        return cleaned
    }
}
