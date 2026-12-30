import SwiftUI

/// What Today knows about one feed (AppModel.standings).
struct FeedStanding: Identifiable {
    let feed: Feed
    let priority: FeedPriority
    let auto: Bool
    let postsPerDay: Double
    /// -1…1 from your keeps, opens, reading time and skips (FeedSignals).
    let affinity: Double
    let signals: Int
    let keeps: Int
    var id: String { feed.id }

    /// "About 12 posts a day".
    var rate: String {
        let d = postsPerDay
        if d == 0 { return "No posts in the last 2 weeks" }
        if d >= 1.5 { return "About \(Int(d.rounded())) posts a day" }
        if d * 7 >= 1.5 { return "About \(Int((d * 7).rounded())) posts a week" }
        return "A few posts a month"
    }

    /// "Best Only (Auto)" or "Don't Miss".
    var place: String { auto ? "\(priority.label) (Auto)" : priority.label }

    /// Why Auto chose what it chose, or nil for a choice you made.
    var autoReason: String? {
        guard auto else { return nil }
        return priority == .best
            ? "Busy feed: over \(Int(FeedPriority.busyPerDay)) posts a day, so only its strongest items reach Today."
            : "Up to \(TodayBuilder.perFeed) new items at a time."
    }

    /// What Sift learned from your reading.
    var learned: String {
        if signals < 3 { return "Still learning: you have read little from it" }
        if affinity > 0.4 { return "You read it often: its items rank higher" }
        if affinity > 0.1 { return "You read it sometimes: a small lift" }
        if affinity < -0.1 { return "You mostly skip it: its items rank lower" }
        return "No lean either way"
    }
}

/// The Today ranking in plain words, with the live numbers per feed. Opened
/// from Today's toolbar (?) and Help > How Today Works. The text must match
/// `TodayBuilder.build`; change both together.
struct HowTodayWorks: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("How Today Works").font(.title2.weight(.semibold))
                Spacer()
                Button("Done") { dismiss() }.keyboardShortcut(.defaultAction)
            }
            .padding(20)
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    TodayRules()
                    Divider()
                    Text("Networks").font(.headline)
                    NetworkDialsSection()
                    Divider()
                    FeedStandingsList()
                }
                .padding(20)
            }
        }
        .frame(width: 640, height: 640)
    }
}

/// The Today rules in plain words. Shared by the sheet and Settings >
/// Algorithm.
struct TodayRules: View {
    var body: some View { rules }

    private var rules: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Today picks from your feeds on this Mac. Nothing goes to a server and no Claude call is made. The one model it uses is Apple's on-device embeddings, for closeness in meaning. Every pick says why it is there.")
                .foregroundStyle(.secondary)
            rule("1", "What can come in", "Items from the last \(Int(TodayBuilder.windowDays)) days that you have not seen or kept. Don't Miss feeds: \(Int(TodayBuilder.mustWindowDays)) days.")
            rule("2", "Don't Miss first", "Every new item from a feed set to Don't Miss, newest first.")
            rule("3", "Hot", "A link that is in two or more of your feeds right now (a Hacker News post about an article another feed has, for example). The more feeds, the higher.")
            rule("4", "Then by score", "Newer is higher: an item loses about half its weight in a day. A rare post counts more than the 30th post of a busy feed. Feeds you read often get up to 80% more. Items that share words with one of your themes, or are close in meaning to it (Apple's embeddings, on this Mac), get a lift. A creator from Your Graph gets a lift by how many of their links you saved (14 saves: about +0.47).")
            rule("5", "Fair shares", "A Normal feed has at most \(TodayBuilder.perFeed) unseen items in Today at a time; its next one comes in as you read. A Best Only feed gets 1, and only when the item is Hot, fits a theme or comes from a feed you read often. Not in Today: none.")
            rule("6", "Every mode gets its share", "Scan, Watch and Read each get at least \(TodayBuilder.perMode) picks when there are enough. If a mode has fewer, Sift adds unseen items of that mode from the last \(Int(TodayBuilder.fillWindowDays)) days. So on a quiet day for your video feeds, Watch still has something.")
            rule("7", "Two extra slots per mode", "\"New to you\": one item from a feed Sift knows little about yet, so new feeds get a chance. \"Something different\": one item from a feed not in Today yet.")
            rule("8", "It updates", "New picks go on top after each feed check. Items you have seen stay in their place until they are \(Int(TodayBuilder.windowDays)) days old (older picks that filled a mode: \(Int(TodayBuilder.fillWindowDays)) days). Rebuild Today starts again from nothing.")
            rule("9", "What it learns", "Keeping, opening, reading time and playing raise a feed; a quick skip lowers it a little. It counts the last month most, on this Mac and your iPhone.")
            rule("10", "Your Graph", "The channels, writers and communities behind what you saved, ranked by your saves (a save counts half after \(Int(Creators.halfLifeDays)) days). Sift only proposes them. A creator reaches Today only after you follow it.")
            rule("11", "Linked by your feeds", "When another feed you follow links to an item in its posts this week, the item gets a lift (+0.3 per feed, up to +0.9). A link that \(TodayBuilder.linkedMinFeeds) or more of your feeds point to, but none carries, gets a place of its own, at most \(TodayBuilder.linkedMaxPicks) at a time.")
            rule("12", "Trails", "More Like This (T, or the context menu) on any item opens a trail: up to \(Trail.size) unseen items from the same creator, the same theme or close in meaning, from your saves and your feeds. It ends. Start a new trail from any item on it.")
            rule("13", "Theme dials", "Each theme is Stay, Lean In or Explore. Lean In doubles its lift and tries up to 2 creators you save from there. Explore tries up to 3 sources one step out (Next Door, the directory, Farther). Tried sources are not follows: their items say \"Trying for\", at most a few per theme, and they go after \(Int(Trials.days)) days unless you follow them.")
            rule("14", "Not interested", "In an item's menu: less from its source (its feed's affinity drops by 1.5, fading over a month), less about its theme (30 days), or seen enough of the story (7 days). Snooze Discovery in the toolbar turns off everything but your feeds' own picks for a week. Forget What Sift Learned on a feed resets it.")
            rule("15", "Network dials", "Each network (YouTube, Bluesky, Reddit, blogs and newsletters…) is More, Normal, Less or Off, in Today's toolbar or Settings > Algorithm. More multiplies the score by 1.5 and lets a feed have up to \(NetworkDial.morePerFeed) unseen items. Less multiplies it by 0.5, allows 1 item per feed and no extra slots. Off shows nothing from it. Sift also learns from use: a network you open and keep more than the others gets up to \(Int(NetworkDial.learnedWeight * 100))% more, one you skip up to \(Int(NetworkDial.learnedWeight * 100))% less.")
            rule("16", "Shared with You", "Off until you turn it on in Settings > Inputs. A post or video that friends sent you gets a place of its own for \(Int(TodayBuilder.sharedDays)) days, at most \(TodayBuilder.sharedMaxPicks) at a time. More friends put it higher (+0.3 each, up to +0.9).")
            rule("17", "Check what is missing", "Open a feed in the sidebar. An unseen item that Today left out says why under its title.")
            rule("18", "Check any pick", "Open a pick and look under \"Why this is here\": every number of its score, and which rule gave it its place.")
        }
    }

    private func rule(_ n: String, _ title: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Text(n).font(.callout.weight(.semibold).monospacedDigit())
                .frame(width: 22, height: 22).background(Circle().fill(Color.accentColor.opacity(0.15)))
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline)
                Text(text).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

}

/// Every followed feed with its place in Today and what Sift learned.
struct FeedStandingsList: View {
    @Environment(AppModel.self) private var model
    @State private var rows: [FeedStanding] = []

    var body: some View {
        feedTable
            .onAppear { rows = model.standings().sorted { $0.feed.title.localizedCaseInsensitiveCompare($1.feed.title) == .orderedAscending } }
    }

    private var feedTable: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Your feeds").font(.headline)
            Text("Change how a feed takes part with the menu, or right-click it in the sidebar.")
                .font(.callout).foregroundStyle(.secondary)
            ForEach(rows) { r in
                HStack(alignment: .top, spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(r.feed.title).lineLimit(1)
                        Text("\(r.rate) · \(r.learned)").font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    PriorityMenu(standing: r) { rows = model.standings().sorted { $0.feed.title.localizedCaseInsensitiveCompare($1.feed.title) == .orderedAscending } }
                }
                .padding(.vertical, 4)
            }
            if rows.isEmpty { Text("You follow no feeds yet.").foregroundStyle(.secondary) }
        }
    }
}

/// Auto (with what Auto chose), Don't Miss, Normal, Best Only, Not in Today.
struct PriorityMenu: View {
    @Environment(AppModel.self) private var model
    let standing: FeedStanding
    var changed: () -> Void = {}

    var body: some View {
        Menu(standing.place) {
            Button("Auto") { model.setPriority(standing.feed, nil); changed() }
            Divider()
            ForEach(FeedPriority.allCases, id: \.self) { p in
                Button(p.label) { model.setPriority(standing.feed, p); changed() }
            }
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .help(standing.autoReason ?? "You chose this.")
    }
}

/// One line above a single feed's list: its place in Today and what Sift
/// learned, with the menu to change it.
struct FeedStandingBar: View {
    @Environment(AppModel.self) private var model
    let feed: Feed

    var body: some View {
        if let s = model.standings([feed]).first {
            HStack(spacing: 8) {
                Text("In Today:").foregroundStyle(.secondary)
                PriorityMenu(standing: s)
                Text("· \(s.rate) · \(s.learned)").foregroundStyle(.secondary).lineLimit(1)
                Button { model.showHowToday = true } label: { Image(systemName: "questionmark.circle") }
                    .buttonStyle(.borderless).help("How Today Works")
            }
            .font(.callout)
        }
    }
}
