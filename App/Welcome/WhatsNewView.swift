import Foundation
import SwiftUI

/// What each version brought, newest first, in the App Store's own words. Nothing opens it but its
/// row in Settings, which shows a dot until the newest version's notes have been read.
struct WhatsNewView: View {
    private let releases = WhatsNew.releases()

    var body: some View {
        List {
            ForEach(releases) { release in
                Section("Version \(release.version)") {
                    ForEach(release.notes) { note in
                        VStack(alignment: .leading, spacing: 4) {
                            if note.text.isEmpty {
                                Text(note.title).foregroundStyle(.secondary)
                            } else {
                                Text(note.title).font(.headline)
                                Text(note.text).foregroundStyle(.secondary)
                            }
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
            }
        }
        .scrollOverflowCue()
        .navigationTitle("What’s New")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { WhatsNew.markRead() }
    }
}

enum WhatsNew {
    static let readVersionKey = "whatsNew.readVersion"

    struct Release: Identifiable, Equatable {
        let version: String
        let notes: [Note]
        var id: String { version }
    }

    struct Note: Identifiable, Equatable {
        let title: String
        let text: String
        var id: String { title }
    }

    /// The App Store texts in docs/app-store/whats-new, one file per version, which the app bundles.
    static func releases(in bundle: Bundle = .main) -> [Release] {
        (bundle.urls(forResourcesWithExtension: "txt", subdirectory: "whats-new") ?? [])
            .sorted { version(of: $0).compare(version(of: $1), options: .numeric) == .orderedDescending }
            .compactMap { url in
                (try? String(contentsOf: url, encoding: .utf8)).map { Release(version: version(of: url), notes: notes(in: $0)) }
            }
    }

    /// Each blank line starts a note: its title, then its text or a list. A line alone is all text.
    static func notes(in text: String) -> [Note] {
        text.components(separatedBy: "\n\n").compactMap { block in
            let lines = block.split(separator: "\n").map(String.init)
            guard let title = lines.first else { return nil }
            let body = lines.dropFirst().map { $0.hasPrefix("- ") ? "• " + $0.dropFirst(2) : $0 }
            return Note(title: title, text: body.joined(separator: "\n"))
        }
    }

    static func isUnread(defaults: UserDefaults = .standard) -> Bool {
        newestVersion.map { $0 != defaults.string(forKey: readVersionKey) } ?? false
    }

    static func markRead(defaults: UserDefaults = .standard) {
        defaults.set(newestVersion, forKey: readVersionKey)
    }

    private static var newestVersion: String? { releases().first?.version }

    private static func version(of url: URL) -> String { url.deletingPathExtension().lastPathComponent }
}
