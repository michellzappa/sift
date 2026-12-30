import Foundation

/// Shared with you (issue #48, ADR 0002): the posts and videos friends sent,
/// from the Instagram and TikTok exports (Storage/SharedReader.swift).
extension AppModel {
    var isShared: Bool { state.deviceID == SharedReader.sourceID }

    var sharedLinks: [SharedLink] { state.sharedWithYou ? shared?.links ?? [] : [] }

    /// "Sent by Anna and Ben" for a link friends sent. The names stay out of
    /// the preview text: that text goes to Claude when the user sorts.
    func sentBy(_ url: String) -> String? {
        guard state.sharedWithYou, let by = shared?.senders[url] else { return nil }
        return SharedLink.reason(by)
    }

    func sharedTabs() -> [SafariTab] {
        sharedLinks.map { SafariTab(url: $0.url, title: Self.sharedTitle($0.url), lastViewed: $0.date, source: SharedReader.sourceID) }
    }

    /// Instagram's export names no author for a sent post, so the row says
    /// what it is. TikTok videos get their caption from the page.
    private static func sharedTitle(_ url: String) -> String {
        guard url.contains("instagram.com/") else { return "" }
        return url.contains("/p/") ? "Instagram post" : "Instagram reel"
    }

    /// What Today and the phone show for the links.
    func sharedForToday() -> [TodayBuilder.Shared] {
        sharedLinks.map { l in
            let p = previews[l.url].flatMap { $0.failed ? nil : $0 }
            let fallback = Self.sharedTitle(l.url)
            let title = p?.title.isEmpty == false ? p!.title : fallback.isEmpty ? "TikTok video" : fallback
            return .init(url: l.url, title: title, summary: p?.text ?? "", image: p?.imageURL, by: l.by, date: l.date)
        }
    }

    var sharedStatus: String {
        if isReadingShared { return "Reading the exports…" }
        guard state.sharedWithYou else { return "Off" }
        if state.instagramExportPath == nil, state.tiktokExportPath == nil { return "No export chosen" }
        let n = sharedLinks.count
        return n == 1 ? "1 link" : "\(n) links"
    }

    var sharedProblem: String? {
        guard state.sharedWithYou, let problems = shared?.problems, !problems.isEmpty else { return nil }
        return problems.joined(separator: "\n")
    }

    func setSharedWithYou(_ on: Bool) {
        state.sharedWithYou = on
        if !on {
            shared = nil
            SharedStore.delete()
            if isShared { state.deviceID = Self.allSourcesID }
            refreshToday()
            writeSharedForPhone()
        }
        reload()
    }

    /// Reads the exports again when one of them changed. Runs with each reload.
    func refreshShared() {
        guard state.sharedWithYou, !Demo.isOn, !isReadingShared else { return }
        let instagram = state.instagramExportPath, tiktok = state.tiktokExportPath
        guard shared?.key != SharedStore.key(instagram: instagram, tiktok: tiktok) else { return }
        isReadingShared = true
        Task {
            let found = await Task.detached(priority: .utility) { SharedStore.read(instagram: instagram, tiktok: tiktok) }.value
            isReadingShared = false
            // Turned off while it was reading: keep nothing.
            guard state.sharedWithYou else { return }
            shared = found
            found.save()
            reload()
            refreshToday()
            writeSharedForPhone()
        }
    }

    /// The newest links for the phone: iCloud Drive/Sift/Deck/shared.json.
    /// Empty when the source is off, so the phone drops its copy.
    func writeSharedForPhone() {
        guard !Demo.isOn, CloseList.iCloudDriveAvailable else { return }
        struct Row: Encodable { var url, title, summary, sentBy: String; var image: String?; var date: Date }
        struct File: Encodable { var schema = 1; var links: [Row] }
        let dir = CloseList.folder.appending(path: "Deck", directoryHint: .isDirectory)
        let url = dir.appending(path: "shared.json")
        guard state.sharedWithYou || FileManager.default.fileExists(atPath: url.path(percentEncoded: false)) else { return }
        // A picture saved on this Mac has no address the phone can open.
        let rows = sharedForToday().prefix(300).map {
            Row(url: $0.url, title: $0.title, summary: $0.summary, sentBy: SharedLink.reason($0.by),
                image: $0.image.flatMap { $0.hasPrefix("http") ? $0 : nil }, date: $0.date)
        }
        let e = JSONEncoder(); e.dateEncodingStrategy = .iso8601; e.outputFormatting = [.sortedKeys]
        guard let data = try? e.encode(File(links: Array(rows))) else { return }
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        if (try? Data(contentsOf: url)) == data { return }
        try? data.write(to: url, options: .atomic)
    }
}
