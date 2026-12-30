import SwiftUI

enum SidebarItem: Hashable {
    /// The digest of offered items (Engine/Today.swift).
    case today
    /// Your Graph: the creators behind your saves (Views/CreatorsView.swift).
    case creators
    /// More Like This from one item (Engine/Trail.swift).
    case trail
    /// One followed feed, by id; one feed folder, by name.
    case feed(String)
    case feedFolder(String)
    /// A custom lane over feed items, by id (Engine/Lanes.swift).
    case lane(String)
    case overview
    case unsorted
    case closeQueue
    case archive
    case duplicates
    case broken
    /// Videos and reels with a transcript.
    case transcripts
    /// A saved full-text search.
    case saved(String)
    /// The overview, showing one source (see AppModel.selectDevice).
    case source(String)
    case site(String)
    /// Links sent to one destination.
    case destination(String)
    case project(String)
}

struct ContentView: View {
    @Environment(AppModel.self) private var model
    @State private var selection: SidebarItem? = .overview
    @Environment(\.openWindow) private var openWindow
    @Environment(\.openSettings) private var openSettings

    /// The detail column for a sidebar place.
    @ViewBuilder private func detail(_ item: SidebarItem) -> some View {
        if item == .today {
            TodayView()
        } else if item == .creators {
            CreatorsView()
        } else if item == .trail {
            TrailView()
        } else if case .feed(let id) = item, let feed = model.state.feeds.first(where: { $0.id == id }) {
            FeedItemsView(title: feed.title, feeds: [feed]).id(item)
        } else if case .lane(let id) = item, let lane = model.state.lanes.first(where: { $0.id == id }) {
            LaneView(lane: lane).id(item)
        } else if case .feedFolder(let name) = item {
            FeedItemsView(title: name, feeds: model.feeds(inFolder: name)).id(item)
        } else if !model.hasReadableSource {
            NoSourcesView()
        } else if showsGraph(item) {
            GraphView(selection: $selection)
        } else {
            TabList(item: item).id(item)
        }
    }

    var body: some View {
        NavigationSplitView {
            Sidebar(selection: $selection)
                .navigationSplitViewColumnWidth(min: 200, ideal: 240)
        } detail: {
            Group { detail(selection ?? .overview) }
            .onChange(of: selection) { _, new in
                if let new, !showsGraph(new) { model.graphTheme = nil }
            }
            .safeAreaInset(edge: .top, spacing: 0) {
                VStack(spacing: 0) {
                    SafariAccessBanner()
                    UnsortedBanner()
                }
            }
        }
        .toolbar { toolbar }
        // Shortcuts and the command palette move the sidebar through the model.
        .onChange(of: selection, initial: true) { _, new in model.currentSidebar = new }
        // An original asked for: show Sift's browser window.
        .onChange(of: model.browserRequest) { _, _ in openWindow(id: BrowserWindow.id) }
        .onAppear { KeyRouter.shared.install(model) }
        .sheet(isPresented: Binding(get: { model.showShortcuts }, set: { model.showShortcuts = $0 })) { ShortcutsSheet() }
        .sheet(isPresented: Binding(get: { model.showHowToday }, set: { model.showHowToday = $0 })) { HowTodayWorks() }
        .onChange(of: model.navigationRequest) { _, item in
            guard let item else { return }
            selection = item
            model.navigationRequest = nil
        }
        .overlay(alignment: .bottom) {
            if let notice = model.notice {
                Label(notice, systemImage: "dot.radiowaves.up.forward")
                    .font(.callout)
                    .padding(.horizontal, 14).padding(.vertical, 8)
                    .background(.regularMaterial, in: Capsule())
                    .shadow(color: .black.opacity(0.15), radius: 8, y: 2)
                    .padding(.bottom, 18)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.snappy, value: model.notice)
        .overlay { if model.showPalette { CommandPalette() } }
        .sheet(isPresented: Binding(get: { model.showAddFeed }, set: { model.showAddFeed = $0 })) { AddFeedSheet() }
        .sheet(item: Binding(get: { model.editingLane }, set: { model.editingLane = $0 })) { LaneEditor(lane: $0) }
        // With feeds, Today is the start view: it is the primary input.
        .onAppear { if selection == .overview, !model.state.feeds.isEmpty, !Demo.isOn { selection = .today } }
        // First run, or steps added since the user last saw the guide.
        .task {
            guard model.onboarding == nil, let pending = model.pendingOnboarding() else { return }
            model.onboarding = pending
            openWindow(id: Onboarding.windowID)
        }
        // Demo mode: window size, appearance and first view from the launch
        // arguments (see Demo.swift and scripts/screenshots.sh).
        .task {
            guard Demo.isOn else { return }
            Demo.applyAppearance()
            try? await Task.sleep(for: .milliseconds(300))
            Demo.sizeMainWindow()
            switch Demo.startView {
            case .theme(let name):
                model.graphTheme = name
                selection = .project(name)
            case .list(let id):
                selection = .source(id)
            case .settings:
                openSettings()
            case .graph, nil:
                break
            }
        }
        // Coming back from System Settings: check Full Disk Access again.
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            if model.loadError != nil, !model.onboardingOpen { model.reload() }
            // Seen marks from the phone and other Macs.
            model.loadSeen()
        }
        // While the Setup Guide is open, it shows the review itself.
        .sheet(isPresented: .init(get: { model.themeProposal != nil && !model.onboardingOpen }, set: { if !$0 { model.themeProposal = nil } })) {
            ThemeReview().environment(model)
        }
        .alert("Sift", isPresented: .init(get: { model.exportMessage != nil }, set: { if !$0 { model.exportMessage = nil } })) {
            Button("OK") { model.exportMessage = nil }
        } message: {
            Text(model.exportMessage ?? "")
        }
        .alert("Your Sift data", isPresented: .init(get: { model.dataProblem != nil }, set: { if !$0 { model.dataProblem = nil } })) {
            Button("Show Files") {
                NSWorkspace.shared.activateFileViewerSelecting([StateFile.url])
                model.dataProblem = nil
            }
            Button("OK") { model.dataProblem = nil }
        } message: {
            Text(model.dataProblem ?? "")
        }
        .alert("Not sent", isPresented: .init(get: { model.sendError != nil }, set: { if !$0 { model.sendError = nil } })) {
            Button("OK") { model.sendError = nil }
        } message: {
            Text(model.sendError ?? "")
        }
        .alert(model.sortError == ClaudeCodeRunner.loginMessage ? "Sign in to Claude Code" : "Sorting stopped",
               isPresented: .init(get: { model.sortError != nil }, set: { if !$0 { model.sortError = nil } })) {
            if model.sortError == ClaudeCodeRunner.loginMessage {
                Button("Open Terminal") {
                    model.sortError = nil
                    NSWorkspace.shared.open(URL(filePath: "/System/Applications/Utilities/Terminal.app"))
                }
                Button("Cancel", role: .cancel) { model.sortError = nil }
            } else {
                Button("OK") { model.sortError = nil }
            }
        } message: {
            Text(model.sortError ?? "")
        }
    }

    /// The overview, a source, or the theme the graph is zoomed into.
    private func showsGraph(_ item: SidebarItem) -> Bool {
        switch item {
        case .overview: true
        case .project(let p): p == model.graphTheme
        default: false
        }
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        // Toolbar items keep one size: their content must not change while
        // Claude works (AppKit aborts when toolbar layout changes every
        // frame). Progress shows in the banner instead.
        ToolbarItem(placement: .primaryAction) {
            Button {
                Task { await model.discoverThemes() }
            } label: {
                Label("Discover Themes", systemImage: "circle.hexagongrid.circle")
            }
            .help("Ask Claude to find the themes in all your links. You review them before anything changes.")
            .disabled(model.isSorting || model.isDiscovering)
        }
        ToolbarItem(placement: .primaryAction) {
            Button {
                Task { await model.sortUnsorted() }
            } label: {
                Label("Sort with Claude", systemImage: "sparkles")
            }
            .help(model.themes.isEmpty ? "Discover your themes first." : "Sort the links that are in no theme yet into your themes.")
            .disabled(model.unsortedCount == 0 || model.themes.isEmpty || model.isSorting || model.isDiscovering)
        }
        ToolbarItem(placement: .primaryAction) {
            Menu {
                ForEach(Exporters.all, id: \.id) { exporter in
                    Button(exporter.name) { model.runExport(exporter) }
                }
            } label: {
                Label("Export", systemImage: "square.and.arrow.up")
            }
            .help("Export your themes and links: Obsidian, Markdown, CSV or JSON.")
        }
        ToolbarItem(placement: .primaryAction) {
            Button { model.showAddFeed = true } label: { Label("Follow", systemImage: "plus") }
                .help("Follow a site, a subreddit, a Bluesky or Mastodon account, a YouTube channel, a podcast…")
        }
        ToolbarItem(placement: .primaryAction) {
            Button { model.reload() } label: { Label("Reload", systemImage: "arrow.clockwise") }
        }
        // Shows once Sparkle found a newer release (daily check).
        if let version = Updates.shared.availableVersion, Updates.shared.canInstall {
            ToolbarItem(placement: .primaryAction) {
                Button { try? Updates.shared.installUpdate() } label: {
                    Label("Update to \(version)", systemImage: "arrow.down.circle")
                        .labelStyle(.titleAndIcon)
                }
                .help("Sift \(version) is available. Sparkle shows what changed, then installs it and opens Sift again.")
            }
        }
    }
}

private struct Sidebar: View {
    @Environment(AppModel.self) private var model
    @Binding var selection: SidebarItem?
    // Each section folds; the choice is remembered.
    @AppStorage("sidebar.themes") private var showThemes = true
    @AppStorage("sidebar.feeds") private var showFeeds = true
    // Read here so a new order redraws the sidebar; `model.feeds(inFolder:)` sorts.
    @AppStorage(FeedSort.key) private var feedSort = FeedSort.name
    // Folder names typed in the New Folder and Rename alerts.
    @State private var folderDraft = ""
    @State private var newFolderFor: String?
    @State private var renamingFolder: String?
    @State private var mergeRequest: MergeRequest?
    @AppStorage("sidebar.library") private var showLibrary = true
    @AppStorage("sidebar.actions") private var showActions = true
    @AppStorage("sidebar.sites") private var showSites = true
    @AppStorage("sidebar.outside") private var showOutside = true

    var body: some View {
        List(selection: $selection) {
            // Feeds: Today, then followed feeds like a reader (folders, then
            // feeds without one). No unread counts: each row says how long ago the
            // feed last posted. Always shown, so following
            // is one click away; a link dropped here is followed.
            Section(isExpanded: $showFeeds) {
                if !model.state.feeds.isEmpty {
                    // What your feeds offer, as a digest that ends. Not a source:
                    // nothing here is saved until you keep it.
                    Label {
                        HStack {
                            Text("Today").fontWeight(model.todayOpenCount > 0 ? .semibold : .regular)
                            Spacer()
                            count(model.todayOpenCount)
                        }
                    } icon: { Image(systemName: "sun.max") }
                        .tag(SidebarItem.today)
                }
                // Your Graph: who you save from, to follow from here.
                if !model.creators.isEmpty {
                    Label("Your Graph", systemImage: "person.2").tag(SidebarItem.creators)
                        .help("The channels, writers and communities behind what you saved")
                }
                // The trail opened with More Like This, while there is one.
                if let trail = model.trail {
                    Label {
                        Text("Trail: \(trail.seed.title)").lineLimit(1)
                    } icon: { Image(systemName: "point.topleft.down.to.point.bottomright.curvepath") }
                        .tag(SidebarItem.trail)
                        .help("More like the item you started from. It ends after \(Trail.size) items.")
                }
                ForEach(model.feedFolders, id: \.self) { folder in
                    DisclosureGroup {
                        ForEach(model.feeds(inFolder: folder)) { feedRow($0) }
                    } label: {
                        Label {
                            HStack { Text(folder); Spacer(); age(model.lastPost(folder: folder)) }
                        } icon: { Image(systemName: "folder") }
                        .tag(SidebarItem.feedFolder(folder))
                        // Drop a feed here to move it into this folder.
                        .dropDestination(for: String.self) { ids, _ in
                            let feeds = ids.filter { id in model.state.feeds.contains { $0.id == id } }
                            for id in feeds { model.moveFeed(id, to: folder) }
                            return !feeds.isEmpty
                        }
                        .contextMenu {
                            Button("Rename…") { folderDraft = folder; renamingFolder = folder }
                            Button("Delete Folder") { model.deleteFolder(folder) }
                        }
                    }
                }
                ForEach(model.feeds(inFolder: "")) { feedRow($0) }
                // Custom lanes: saved rules over feed items.
                ForEach(model.state.lanes) { lane in
                    Label(lane.name, systemImage: "line.3.horizontal.decrease.circle")
                        .tag(SidebarItem.lane(lane.id))
                        .help(lane.rule)
                        .contextMenu {
                            Button("Edit Lane…") { model.editingLane = lane }
                            Button("Delete Lane", role: .destructive) { model.deleteLane(lane) }
                        }
                }
                Button { model.editingLane = Lane(id: UUID().uuidString.prefix(8).lowercased(), name: "") } label: {
                    Label("New Lane…", systemImage: "plus.square.on.square")
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                .help("A saved rule over your feed items: words, a folder, a theme or a type.")
                Button { model.showAddFeed = true } label: {
                    Label("Follow…", systemImage: "plus.circle")
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                .help("Follow a site, a subreddit, a Bluesky or Mastodon account, a YouTube channel, a podcast… Or drop a link here.")
            } header: {
                HStack {
                    Text("Feeds")
                    Spacer()
                    Menu {
                        Picker("Sort Feeds By", selection: $feedSort) {
                            ForEach(FeedSort.allCases) { Text($0.title).tag($0) }
                        }
                        .pickerStyle(.inline)
                    } label: { Image(systemName: "arrow.up.arrow.down") }
                        .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                        .help("Sort feeds by name or by latest post")
                }
            }
            .dropDestination(for: URL.self) { urls, _ in
                for url in urls { if let input = AppModel.followInput(forLink: url.absoluteString) { model.followQuick(input) } }
                return !urls.isEmpty
            }
            .alert("New Folder", isPresented: Binding(get: { newFolderFor != nil }, set: { if !$0 { newFolderFor = nil } })) {
                TextField("Name", text: $folderDraft)
                Button("Create") { if let id = newFolderFor { model.moveFeed(id, to: folderDraft) }; newFolderFor = nil }
                Button("Cancel", role: .cancel) { newFolderFor = nil }
            } message: { Text("The feed moves into the new folder.") }
            .alert("Rename Folder", isPresented: Binding(get: { renamingFolder != nil }, set: { if !$0 { renamingFolder = nil } })) {
                TextField("Name", text: $folderDraft)
                Button("Rename") { if let old = renamingFolder { model.renameFolder(old, to: folderDraft) }; renamingFolder = nil }
                Button("Cancel", role: .cancel) { renamingFolder = nil }
            }
            // What you saved: the graph, its sources and the upkeep lists.
            Section("Library", isExpanded: $showLibrary) {
                Label { HStack { Text("Overview"); Spacer(); count(model.allSourcesCount) } } icon: { Image(systemName: "circle.hexagongrid") }
                    .tag(SidebarItem.overview)
                // The sources behind the overview, with counts. Click one to show
                // only that source; All Sources shows everything.
                ForEach(sourceRows, id: \.id) { row in
                    HStack(spacing: 8) {
                        Image(systemName: row.symbol).frame(width: 16).foregroundStyle(.secondary)
                        HStack(spacing: 5) {
                            Text(row.name)
                            if let detail = row.detail { Text(detail).foregroundStyle(.tertiary) }
                        }
                        .lineLimit(1)
                        Spacer()
                        count(row.count)
                    }
                    .font(.callout)
                    .padding(.leading, 18)
                    .tag(SidebarItem.source(row.id))
                    .contextMenu {
                        if row.id.hasPrefix(AppModel.listPrefix), let feed = model.state.feeds.first(where: { AppModel.listPrefix + $0.id == row.id }) {
                            Button("Show in Today Instead") { model.setMine(feed, false) }
                            Button("Copy Feed Address") { model.copy(feed.url) }
                            Divider()
                            Button("Remove", role: .destructive) { model.removeFeed(feed) }
                        }
                    }
                }
                Label { HStack { Text("Unsorted"); Spacer(); count(model.unsortedCount) } } icon: { Image(systemName: "tray") }
                    .tag(SidebarItem.unsorted)
                Label { HStack { Text("Closed or Removed"); Spacer(); count(model.archivedTabs.count) } } icon: { Image(systemName: "archivebox") }
                    .tag(SidebarItem.archive)
                    .help("Tabs you closed and saves you removed. Sift keeps their text, theme and notes.")
                let dupes = model.duplicateTabs.count
                if dupes > 0 {
                    Label { HStack { Text("Duplicates"); Spacer(); count(dupes) } } icon: { Image(systemName: "square.on.square") }
                        .tag(SidebarItem.duplicates)
                        .help("The same page saved more than once, from different sources or with tracking parameters.")
                }
                let transcripts = model.transcriptTabs.count
                if transcripts > 0 {
                    Label { HStack { Text("Transcripts"); Spacer(); count(transcripts) } } icon: { Image(systemName: "captions.bubble") }
                        .tag(SidebarItem.transcripts)
                        .help("Videos and reels whose words Sift saved. Select one to read its transcript.")
                }
                let broken = model.brokenTabs.count
                if broken > 0 {
                    Label { HStack { Text("Broken Links"); Spacer(); count(broken) } } icon: { Image(systemName: "link.badge.plus") }
                        .tag(SidebarItem.broken)
                        .help("Pages that are gone: not found, or the site no longer exists. Sift keeps what it saved.")
                }
                if !model.isSavedList {
                    Label { HStack { Text("To Close"); Spacer(); count(model.state.closeQueue.count) } } icon: { Image(systemName: "xmark.square") }
                        .tag(SidebarItem.closeQueue)
                }
            }

            if !model.state.savedSearches.isEmpty {
                Section("Saved searches") {
                    ForEach(model.state.savedSearches, id: \.self) { q in
                        Label(q, systemImage: "magnifyingglass")
                            .tag(SidebarItem.saved(q))
                            .contextMenu { Button("Remove Saved Search", role: .destructive) { model.removeSavedSearch(q) } }
                    }
                }
            }
            Section("Themes", isExpanded: $showThemes) {
                ForEach(model.activeProjects, id: \.project) { item in
                    // Only what came in today: an unseen total never goes
                    // down and reads as a debt (2026-12-30).
                    let new = model.newToday(model.tabs(in: item.project))
                    HStack {
                        Text(item.project).fontWeight(new > 0 ? .semibold : .regular)
                        Spacer()
                        if new > 0 { Text("\(new) new today").font(.caption).foregroundStyle(.secondary).monospacedDigit() }
                    }
                        .tag(SidebarItem.project(item.project))
                        .help("\(item.count) links")
                        .contextMenu {
                            if model.themes.contains(where: { $0.name == item.project }) {
                                Menu("In Today") {
                                    ForEach(ThemeDial.allCases) { d in
                                        Button { model.setDial(d, for: item.project) } label: {
                                            if model.dial(of: item.project) == d { Label(d.title, systemImage: "checkmark") } else { Text(d.title) }
                                        }
                                    }
                                }
                                MergeThemeMenu(theme: item.project, pending: $mergeRequest)
                            }
                        }
                }
            }
            Section("Sent to", isExpanded: $showActions) {
                ForEach(model.destinations) { d in
                    Label { HStack { Text(d.name).lineLimit(1); Spacer(); count(model.sentTabs(to: d.id).count) } } icon: { d.image }
                        .help(d.detail.isEmpty ? d.name : "\(d.name) · \(d.detail)")
                        .tag(SidebarItem.destination(d.id))
                }
                if model.destinations.isEmpty {
                    SettingsLink { Label("Add a Destination…", systemImage: "plus") }
                        .buttonStyle(.plain)
                        .foregroundStyle(.secondary)
                }
            }
            Section("Sites", isExpanded: $showSites) {
                ForEach(model.sites, id: \.host) { site in
                    HStack { Text(site.host).lineLimit(1); Spacer(); count(site.count) }
                        .tag(SidebarItem.site(site.host))
                }
            }
            Section("Outside your themes", isExpanded: $showOutside) {
                ForEach(Project.buckets, id: \.self) { bucket in
                    HStack { Text(Project.displayName(bucket)); Spacer(); count(model.count(bucket)) }
                        .tag(SidebarItem.project(bucket))
                }
            }
        }
        .listStyle(.sidebar)
        .mergeConfirmation($mergeRequest, model: model)
        // A source row switches the source; the canvas then shows only it.
        .onChange(of: selection) { _, new in
            if case .source(let id) = new, model.state.deviceID != id { model.selectDevice(id) }
            if new == .overview, !model.isAll { model.selectDevice(AppModel.allSourcesID) }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) { LibraryStatus() }
    }

    private struct SourceRow {
        let id: String; let name: String; let symbol: String; let count: Int
        /// Quieter text after the name: the device of a Safari source.
        var detail: String? = nil
    }

    private var sourceRows: [SourceRow] {
        // Overview itself is All Sources; these rows narrow it to one source.
        var rows: [SourceRow] = []
        for d in model.devices where d.tabCount > 0 {
            rows.append(.init(id: d.id, name: "Safari", symbol: "safari", count: d.tabCount, detail: d.name))
        }
        for p in model.chromeProfiles {
            // A profile that has not reported for a day says so.
            let name = model.chromeProfileName(p)
            let detail = p.isStale ? [name, "last seen \(p.updated.formatted(.relative(presentation: .named)))"].compactMap { $0 }.joined(separator: ", ") : name
            rows.append(.init(id: p.id, name: p.browser, symbol: "globe", count: p.tabs.count, detail: detail))
        }
        if model.readingListCount > 0 { rows.append(.init(id: ReadingListReader.sourceID, name: "Reading List", symbol: "eyeglasses", count: model.readingListCount)) }
        if model.instagramCount > 0 { rows.append(.init(id: InstagramReader.sourceID, name: "Instagram Saved", symbol: "camera", count: model.instagramCount)) }
        if model.tiktokCount > 0 { rows.append(.init(id: TikTokReader.sourceID, name: "TikTok", symbol: "music.note", count: model.tiktokCount)) }
        if !model.sharedLinks.isEmpty { rows.append(.init(id: SharedReader.sourceID, name: "Shared with You", symbol: "person.2", count: model.sharedLinks.count)) }
        if model.xConnected { rows.append(.init(id: AppModel.xBookmarksSourceID, name: "X Bookmarks", symbol: "bookmark", count: model.xBookmarkIDs.count)) }
        if !model.state.kept.isEmpty { rows.append(.init(id: TodayStore.keptSourceID, name: "Kept", symbol: "star", count: model.state.kept.count)) }
        for f in model.myLists {
            rows.append(.init(id: AppModel.listPrefix + f.id, name: f.title, symbol: "play.rectangle.on.rectangle", count: FeedStore.members(f.id)?.count ?? 0))
        }
        for i in model.state.importedSources {
            rows.append(.init(id: LinkImporter.sourcePrefix + i.id, name: i.name, symbol: "tray.and.arrow.down", count: model.importCounts[i.id] ?? 0))
        }
        return rows
    }

    private func feedRow(_ feed: Feed) -> some View {
        Label {
            HStack {
                Text(feed.title).lineLimit(1).foregroundStyle(feed.enabled ? .primary : .tertiary)
                Spacer()
                age(model.feedLastPosts[feed.id])
            }
        } icon: {
            if feed.lastError != nil {
                Image(systemName: "exclamationmark.triangle").foregroundStyle(.orange)
            } else {
                FeedIconView(feedID: feed.id, symbol: FeedProviders.provider(id: feed.provider)?.symbol ?? "dot.radiowaves.up.forward", size: 14)
                    .id(model.feedIconVersion)
            }
        }
        .tag(SidebarItem.feed(feed.id))
        .help(feed.lastError ?? [model.feedLastPosts[feed.id].map { "Last post " + $0.formatted(.iso8601.year().month().day()) }, feed.url].compactMap { $0 }.joined(separator: "\n"))
        // Drag a feed onto a folder to move it there.
        .draggable(feed.id)
        .contextMenu {
            Button("Forget What Sift Learned") { model.forgetSignals(feed) }
                .help("What you did with this feed's items no longer counts in Today.")
            Menu("Move to Folder") {
                ForEach(model.feedFolders.filter { $0 != feed.category }, id: \.self) { folder in
                    Button(folder) { model.moveFeed(feed.id, to: folder) }
                }
                if !model.feedFolders.isEmpty { Divider() }
                Button("New Folder…") { folderDraft = ""; newFolderFor = feed.id }
                if feed.category != nil { Button("No Folder") { model.moveFeed(feed.id, to: nil) } }
            }
            // How the feed takes part in Today. Auto: Best Only for busy feeds.
            Menu("In Today") {
                let p = model.priority(of: feed)
                Button { model.setPriority(feed, nil) } label: {
                    Text("Auto (\(TodayBuilder.priority(Feed(id: feed.id, url: feed.url, title: feed.title, added: feed.added), postsPerDay: TodayBuilder.postsPerDay(FeedStore.entries(feed.id))).label))")
                    if p.auto { Image(systemName: "checkmark") }
                }
                Divider()
                ForEach(FeedPriority.allCases, id: \.self) { value in
                    Button { model.setPriority(feed, value) } label: {
                        Text(value.label)
                        if !p.auto && p.value == value { Image(systemName: "checkmark") }
                    }
                }
            }
            // Scan, Watch or Read for every item of this feed.
            Menu("Mode") {
                let set = model.mode(of: feed)
                Button { model.setMode(feed, nil) } label: {
                    Text("Auto (\(model.autoMode(of: feed).title))")
                    if set == nil { Image(systemName: "checkmark") }
                }
                Divider()
                ForEach(ReadingMode.allCases) { m in
                    Button { model.setMode(feed, m) } label: {
                        Text(m.title)
                        if set == m { Image(systemName: "checkmark") }
                    }
                }
            }
            Button("Move to Library as My List") { model.setMine(feed, true) }
                .help("For a list of your own picks, like a YouTube playlist you add to: it leaves Today and becomes a Library source.")
            Button(feed.enabled ? "Pause" : "Resume") { model.setFeed(feed, enabled: !feed.enabled) }
            Button("Copy Feed Address") { model.copy(feed.url) }
            Divider()
            Button("Unfollow", role: .destructive) { model.removeFeed(feed) }
        }
    }

    /// "2d": how long ago the feed last posted.
    @ViewBuilder private func age(_ date: Date?) -> some View {
        if let date { Text(FeedAge.short(date)).foregroundStyle(.secondary).monospacedDigit() }
    }

    private func count(_ n: Int) -> some View {
        Text("\(n)").foregroundStyle(.secondary).monospacedDigit()
    }
}

/// The detail pane when no source has links yet.
private struct NoSourcesView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        ContentUnavailableView {
            Label("No links yet", systemImage: "tray")
        } description: {
            Text("Add a source, like your Safari tabs or an export from a read-later app, and your links show up here.")
        } actions: {
            Button("Open Setup Guide") {
                model.startSetupGuide()
                model.onboardingGo(to: "sources")
                openWindow(id: Onboarding.windowID)
            }
            .buttonStyle(.borderedProminent)
            Button("Import Links File…") { model.importLinksFile() }
        }
    }
}

/// Safari's files cannot be read. Not modal: the other sources keep
/// working. Full Disk Access is set up in the Setup Guide's Sources step.
private struct SafariAccessBanner: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openWindow) private var openWindow
    @AppStorage("banner.safariAccess.hidden") private var hidden = false

    var body: some View {
        if let error = model.loadError, !hidden {
            HStack(spacing: 10) {
                Image(systemName: "lock.shield").foregroundStyle(.orange)
                Text(model.needsDiskAccess
                     ? "Sift cannot read your Safari tabs or Reading List without Full Disk Access."
                     : error.localizedDescription)
                    .lineLimit(2)
                Spacer()
                if model.needsDiskAccess {
                    Button("Set Up…") {
                        model.startSetupGuide()
                        model.onboardingGo(to: "sources")
                        openWindow(id: Onboarding.windowID)
                    }
                    .buttonStyle(.borderedProminent)
                }
                Button("Check Again") { model.reload() }
                Button { hidden = true } label: { Image(systemName: "xmark") }
                    .buttonStyle(.borderless)
                    .help("Hide this. Settings > Inputs still shows Safari's status.")
            }
            .font(.callout)
            .padding(.horizontal, 14).padding(.vertical, 8)
            .background(.bar)
            .overlay(alignment: .bottom) { Divider() }
        }
    }
}

/// Says when the current source has links that are in no theme yet (for
/// example right after adding Instagram or the Reading List), and offers the
/// two ways to sort them. Decisions only: no progress here.
private struct UnsortedBanner: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        let count = model.unsortedCount
        // Only a decision shows here. While Claude sorts or finds themes, the
        // progress is in the sidebar footer with the other jobs.
        // Only the first run shows here (no themes yet). Once themes exist,
        // unsorted links are a Library matter: the Library box at the foot
        // of the sidebar shows the count and Sort.
        if count > 0, model.themes.isEmpty, !model.isSorting, !model.isDiscovering {
            HStack(spacing: 10) {
                Image(systemName: "circle.dotted").foregroundStyle(.tint)
                if model.themes.isEmpty {
                    Text("\(count) links, no themes yet. Claude reads them and proposes the themes you keep coming back to.")
                    Spacer()
                    Button("Setup Guide") {
                        model.startSetupGuide()
                        model.onboardingGo(to: "themes")
                        openWindow(id: Onboarding.windowID)
                    }
                    Button("Discover Themes") { Task { await model.discoverThemes() } }
                        .buttonStyle(.borderedProminent)
                }
            }
            .font(.callout)
            .padding(.horizontal, 14).padding(.vertical, 8)
            .background(.bar)
            .overlay(alignment: .bottom) { Divider() }
        }
    }
}

/// One job: its name and count on one line, the bar under them. A paused
/// job says until when instead of showing a bar.
private struct ActivityRow: View {
    let activity: Activity

    var body: some View {
        switch activity.state {
        case .running(let done, let total):
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 4) {
                    Text(activity.title)
                    Spacer()
                    if let total { Text("\(done) of \(total)").monospacedDigit() }
                }
                .font(.caption2).foregroundStyle(.secondary)
                if let total {
                    ProgressView(value: Double(min(done, total)), total: Double(max(total, 1)))
                        .progressViewStyle(.linear).controlSize(.small)
                } else {
                    ProgressView().progressViewStyle(.linear).controlSize(.small)
                }
            }
            .padding(.top, 3)
        case .paused(let until):
            HStack(spacing: 4) {
                Image(systemName: "pause.circle")
                Text(activity.title)
                Spacer()
                Text("paused until \(until.formatted(date: until.timeIntervalSinceNow > 20 * 3600 ? .abbreviated : .omitted, time: .shortened))")
            }
            .font(.caption2).foregroundStyle(.secondary)
            .help("The site refused too many requests. Sift waits, then tries again by itself.")
            .padding(.top, 3)
        }
    }
}

/// The foot of the sidebar: how many links have their text saved, then
/// everything Sift is doing or waiting on (`model.activities`). This is the
/// only place progress shows; the banner above the list only asks for
/// decisions.
private struct LibraryStatus: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let total = model.archive.count
        let saved = model.capturedCount
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                Image(systemName: "books.vertical").foregroundStyle(.secondary)
                Text("Library").font(.caption.weight(.semibold))
                DemoBadge()
                Spacer()
                Text("\(saved) of \(total)").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
            }
            // Links in no theme: the decision lives here, with the library.
            let unsorted = model.unsortedCount
            if unsorted > 0, !model.themes.isEmpty, !model.isSorting, !model.isDiscovering {
                HStack(spacing: 6) {
                    Text("\(unsorted) not in a theme").font(.caption2).foregroundStyle(.secondary)
                    Spacer()
                    Menu("Sort") {
                        Button("Sort into Themes") { Task { await model.sortUnsorted() } }
                        Button("New Themes from Unsorted") { Task { await model.discoverNewThemes() } }
                        Divider()
                        Button("Discover Themes Again") { Task { await model.discoverThemes() } }
                    } primaryAction: { Task { await model.sortUnsorted() } }
                    .menuStyle(.button).controlSize(.mini).fixedSize()
                    .help("Sort puts each link into one of your themes. New Themes from Unsorted proposes themes for links that fit none and keeps your themes. Discover Themes Again is rare: Claude reads everything and rebuilds the theme set.")
                }
            }
            // A stale export, once a month per network (FollowingSettings.swift).
            ExportReminderRow()
            // Every running or paused job, from the one list (Activity.swift).
            ForEach(model.activities) { ActivityRow(activity: $0) }
        }
        .padding(.horizontal, 14).padding(.vertical, 10)
        .background(.bar)
        .overlay(alignment: .top) { Divider() }
        .help("Sift saves the readable text of your links on this Mac, so it stays when a tab closes.")
    }
}
