import Foundation

// The app and its Share extension compile this file. The extension runs
// outside the app, so what they share is in the App Group: the bookmark of
// iCloud Drive/Sift and an inbox. The extension writes each share to the
// inbox, then moves it to the Sift folder. When it cannot reach the folder
// the file waits, and the app moves it on its next sync.

/// An item kept on this phone, for the Mac's library (kept/ in the Sift folder).
struct KeptItem: Codable, Hashable, Sendable {
    var url: String
    var title: String
    var date: Date?
    var kept: Date
    var feedID: String?
    var feedTitle: String
    var summary: String
    var image: String?
}

/// A feed change asked for on this phone (follows/ in the Sift folder).
struct PhoneFeedRequest: Codable, Hashable, Identifiable, Sendable {
    var id: String
    var kind: String
    var input: String?
    var feedID: String?
    var folder: String?
    var priority: String?
    /// Your Graph: the creator a follow comes from, or the one to hide or show.
    var creator: String? = nil
    var at: Date
}

enum ShareInbox {
    static let group = "group.com.centaur-labs.sift"
    static let bookmarkKey = "siftFolderBookmark"

    static var defaults: UserDefaults? { UserDefaults(suiteName: group) }

    /// inbox/kept and inbox/follows: the same names as in the Sift folder.
    private static func inbox(_ kind: String) -> URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group)?
            .appending(path: "inbox/\(kind)", directoryHint: .isDirectory)
    }

    static func keep(url: String, title: String) -> Bool {
        let host = (URL(string: url)?.host() ?? "").replacingOccurrences(of: "www.", with: "")
        return write([KeptItem(url: url, title: title.isEmpty ? host : title, date: nil, kept: Date(), feedID: nil,
                               feedTitle: host, summary: "", image: nil)], to: "kept")
    }

    static func follow(_ url: String) -> Bool {
        write([PhoneFeedRequest(id: UUID().uuidString.lowercased(), kind: "follow", input: url, at: Date())], to: "follows")
    }

    private static func write(_ list: some Encodable, to kind: String) -> Bool {
        let e = JSONEncoder(); e.dateEncodingStrategy = .iso8601; e.outputFormatting = [.sortedKeys]
        guard let dir = inbox(kind), let data = try? e.encode(list) else { return false }
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return (try? data.write(to: dir.appending(path: "share-\(UUID().uuidString.lowercased()).json"), options: .atomic)) != nil
    }

    /// Moves everything that waits into the Sift folder. A file leaves the
    /// inbox only after its copy is written.
    static func deliver(to folder: URL) {
        let fm = FileManager.default
        for kind in ["kept", "follows"] {
            guard let dir = inbox(kind) else { return }
            let target = folder.appending(path: kind, directoryHint: .isDirectory)
            for file in (try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? [] where file.pathExtension == "json" {
                guard let data = try? Data(contentsOf: file) else { continue }
                try? fm.createDirectory(at: target, withIntermediateDirectories: true)
                if (try? data.write(to: target.appending(path: file.lastPathComponent), options: .atomic)) != nil { try? fm.removeItem(at: file) }
            }
        }
    }

    /// From the extension: opens the folder with the app's bookmark.
    static func deliver() {
        guard let data = defaults?.data(forKey: bookmarkKey) else { return }
        var stale = false
        guard let folder = try? URL(resolvingBookmarkData: data, bookmarkDataIsStale: &stale) else { return }
        let scoped = folder.startAccessingSecurityScopedResource()
        defer { if scoped { folder.stopAccessingSecurityScopedResource() } }
        deliver(to: folder)
    }
}
