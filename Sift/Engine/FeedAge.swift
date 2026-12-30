import Foundation

/// How long ago a feed last posted, and the order of the feed list. Shared by
/// the Mac's sidebar and the phone's Feeds list.
enum FeedAge {
    /// "now", "5h", "2d", "7w", "2y".
    static func short(_ date: Date, now: Date = Date()) -> String {
        let hours = max(now.timeIntervalSince(date) / 3600, 0)
        let days = hours / 24
        if hours < 1 { return "now" }
        if days < 1 { return "\(Int(hours))h" }
        if days < 14 { return "\(Int(days))d" }
        if days < 365 { return "\(Int(days / 7))w" }
        return "\(Int(days / 365))y"
    }

    /// The newest date that is not in the future (some feeds announce ahead).
    static func latest(_ dates: some Sequence<Date>, now: Date = Date()) -> Date? {
        dates.filter { $0 <= now.addingTimeInterval(3600) }.max()
    }
}

enum FeedSort: String, CaseIterable, Identifiable, Sendable {
    /// The setting both apps keep.
    static let key = "feeds.sort"
    case name, latest
    var id: String { rawValue }
    var title: String { self == .name ? "Name" : "Latest Post" }

    /// Is `a` before `b`? Feeds with no date go last in Latest Post.
    func before(_ a: (title: String, last: Date?), _ b: (title: String, last: Date?)) -> Bool {
        if self == .latest, a.last != b.last { return (a.last ?? .distantPast) > (b.last ?? .distantPast) }
        return a.title.localizedCaseInsensitiveCompare(b.title) == .orderedAscending
    }
}
