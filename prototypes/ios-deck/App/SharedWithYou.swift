import SwiftUI

// Shared with you on the phone: the posts and videos friends sent. The Mac
// reads them from the Instagram and TikTok exports (Sift/Storage/SharedReader.swift)
// and writes iCloud Drive/Sift/Deck/shared.json. Empty when it is off there.

struct SharedFile: Codable, Sendable {
    struct Row: Codable, Hashable, Sendable {
        var url, title, summary: String
        var image: String?
        /// "Sent by Anna and Ben" (the Mac's `SharedLink.reason`).
        var sentBy: String
        var date: Date

        var item: Item {
            let host = (URL(string: url)?.host() ?? "").replacingOccurrences(of: "www.", with: "")
            return Item(id: url, url: url, title: title, theme: "", kind: url.contains("/p/") ? "post" : "video", site: host,
                        summary: sentBy, passage: "", transcript: "", text: summary, image: image, also: [], neighbours: [])
        }
    }
    var schema: Int
    var links: [Row]
}

extension Store {
    static var sharedURL: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appending(path: "shared.json")
    }

    static func loadShared() -> [Item] {
        guard let data = try? Data(contentsOf: sharedURL) else { return [] }
        return (try? coder.1.decode(SharedFile.self, from: data))?.links.map(\.item) ?? []
    }

    /// Reads Deck/shared.json from the Sift folder (called from `sync`).
    func syncShared(_ folder: URL) {
        let url = folder.appending(path: "Deck/shared.json")
        try? FileManager.default.startDownloadingUbiquitousItem(at: url)
        guard let data = coordinatedData(url),
              let file = try? Self.coder.1.decode(SharedFile.self, from: data) else { return }
        shared = file.links.map(\.item)
        try? data.write(to: Self.sharedURL, options: .atomic)
    }
}
