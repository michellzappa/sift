import Foundation

/// Seen and unseen (Storage/Seen.swift). A link is unseen until someone opens
/// it on any device or marks it; the newest mark from any device wins.
extension AppModel {
    func isSeen(_ url: String) -> Bool { seenMarks[url]?.seen ?? false }

    /// Links saved today and not seen yet: the count beside a theme.
    func newToday(_ tabs: [SafariTab]) -> Int {
        let start = Calendar.current.startOfDay(for: Date())
        return tabs.reduce(0) { n, tab in
            n + ((archive[tab.url]?.firstSeen ?? .distantPast) >= start && !isSeen(tab.url) ? 1 : 0)
        }
    }

    func setSeen(_ urls: [String], _ seen: Bool) {
        let now = Date()
        var changed = false
        for url in urls where isSeen(url) != seen {
            let mark = SeenMark(seen: seen, at: now)
            ownSeen[url] = mark
            seenMarks[url] = mark
            changed = true
        }
        guard changed else { return }
        scheduleSeenSave()
        updateSearchSignals(urls)
    }

    /// Reads every device's file again: on reload, with the library jobs and
    /// when Sift comes to the front.
    func loadSeen() {
        let (merged, own) = SeenStore.load()
        // Keep marks made here that are not on disk yet.
        var mine = own
        for (url, mark) in ownSeen where (mine[url]?.at ?? .distantPast) < mark.at { mine[url] = mark }
        var all = merged
        for (url, mark) in mine where (all[url]?.at ?? .distantPast) < mark.at { all[url] = mark }
        ownSeen = mine
        if all != seenMarks { seenMarks = all }
        loadPlaces()
        // Kept items from the phone travel the same way.
        mergeDeviceKept()
        // So do follows and unfollows made on the phone.
        mergeDeviceFollows()
    }

    private func scheduleSeenSave() {
        seenSaveTask?.cancel()
        seenSaveTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(2))
            guard let self, !Task.isCancelled else { return }
            SeenStore.save(self.ownSeen)
        }
    }
}
