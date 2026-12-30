import Foundation

/// A post or video friends sent in direct messages: the link, who sent it
/// and when it was last sent. Never the message.
struct SharedLink: Codable, Hashable, Sendable {
    var url: String
    /// Display names on Instagram, user names on TikTok, A to Z.
    var by: [String]
    var date: Date

    /// "Sent by Anna and Ben", "Sent by Anna, Ben and 3 more".
    static func reason(_ by: [String]) -> String {
        switch by.count {
        case 0: ""
        case 1: "Sent by \(by[0])"
        case 2: "Sent by \(by[0]) and \(by[1])"
        default: "Sent by \(by[0]), \(by[1]) and \(by.count - 2) more"
        }
    }
}

/// Reads the links friends sent from the Instagram and TikTok data exports,
/// read-only (ADR 0002, decision 1; issue #48). Off until the user turns it
/// on in Settings > Inputs.
///
/// It takes three things from a message: the link, the sender's name and the
/// date. It never looks at the message text for links, and it returns no
/// text. Only Instagram posts and reels and TikTok videos count: other links
/// can be private or work once, and Sift would open them.
///
/// Instagram: `your_instagram_activity/messages/inbox/<thread>/message_*.json`
/// with `participants[].name` and `messages[]` (`sender_name`,
/// `timestamp_ms`, `share.link`). Message requests are left out.
/// TikTok: the lists named "Chat History with <user>:" in the one JSON file,
/// with `Date`, `From` and `Content`. A shared video is a message that is
/// only its link.
enum SharedReader {
    static let sourceID = "shared"

    struct Failure: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }

    struct Sent: Equatable, Sendable { var url: String; var by: String; var date: Date }

    /// One entry per link, with everyone who sent it. Newest first.
    static func merge(_ sent: [Sent]) -> [SharedLink] {
        var names: [String: Set<String>] = [:]
        var dates: [String: Date] = [:]
        for s in sent {
            names[s.url, default: []].insert(s.by)
            dates[s.url] = max(dates[s.url] ?? .distantPast, s.date)
        }
        return names.map { url, by in
            SharedLink(url: url, by: by.sorted { $0.localizedStandardCompare($1) == .orderedAscending }, date: dates[url] ?? .distantPast)
        }
        .sorted { $0.date == $1.date ? $0.url < $1.url : $0.date > $1.date }
    }

    // MARK: Instagram

    static func instagram(at path: String) throws -> [Sent] {
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: path, isDirectory: &isDir) else {
            throw Failure(message: "The Instagram export was not found.")
        }
        // One thread file at a time, so only one is in memory.
        let threads: [() -> Data?]
        if isDir.boolValue {
            threads = ExportFile.files(in: path, where: isThread).map { file in { try? Data(contentsOf: file) } }
        } else {
            threads = ExportFile.members(path).filter { isThread("/" + $0.lowercased()) }
                .map { member in { (try? ExportFile.unzip(path, member: literal(member))) ?? nil } }
        }
        guard !threads.isEmpty else {
            throw Failure(message: "The Instagram export has no messages. Request a new one in JSON format and include Messages.")
        }
        var people: [Set<String>] = []
        var sent: [Sent] = []
        for read in threads {
            autoreleasepool {
                guard let data = read(), let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return }
                let names = (json["participants"] as? [[String: Any]] ?? []).compactMap { $0["name"] as? String }.map(InstagramReader.fix)
                people.append(Set(names))
                for m in json["messages"] as? [[String: Any]] ?? [] where m["is_unsent"] as? Bool != true {
                    guard let link = (m["share"] as? [String: Any])?["link"] as? String, let url = InstagramReader.canonical(link),
                          let name = (m["sender_name"] as? String).map(InstagramReader.fix), !name.isEmpty,
                          let ms = (m["timestamp_ms"] as? NSNumber)?.doubleValue else { continue }
                    sent.append(Sent(url: url, by: name, date: Date(timeIntervalSince1970: ms / 1000)))
                }
            }
        }
        guard !sent.isEmpty else { return [] }
        guard let me = ownName(profile: ownNames(at: path), threads: people) else {
            throw Failure(message: "Sift cannot tell which messages in the Instagram export are yours. Request a new one and include Personal information.")
        }
        return sent.filter { $0.by != me }
    }

    /// A message file of an accepted conversation (`path` is lowercased).
    private static func isThread(_ path: String) -> Bool {
        path.contains("/messages/inbox/") && path.range(of: #"/message_\d+\.json$"#, options: .regularExpression) != nil
    }

    /// A member name for unzip, which reads `*`, `?` and `[` as patterns.
    private static func literal(_ member: String) -> String {
        member.reduce(into: "") { out, c in
            if "\\*?[]".contains(c) { out.append("\\") }
            out.append(c)
        }
    }

    /// The user's name and user name from the export's profile file.
    private static func ownNames(at path: String) -> [String] {
        let file = "personal_information/personal_information.json"
        guard let data = try? ExportFile.data(at: path, folderPaths: ["personal_information/" + file, file], zipMember: "*" + file),
              let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let user = (json["profile_user"] as? [[String: Any]])?.first?["string_map_data"] as? [String: Any] else { return [] }
        return ["Name", "Username"].compactMap { (user[$0] as? [String: Any])?["value"] as? String }
            .map(InstagramReader.fix).filter { !$0.isEmpty }
    }

    /// The user's name as the threads write it: the profile's, when a thread
    /// has it; else the one name in more than half of the threads and in
    /// more of them than any other. Nil when neither is sure, so Sift never
    /// takes the user's own links for a friend's.
    static func ownName(profile: [String], threads: [Set<String>]) -> String? {
        if let name = profile.first(where: { n in threads.contains { $0.contains(n) } }) { return name }
        var count: [String: Int] = [:]
        for t in threads { for n in t { count[n, default: 0] += 1 } }
        let top = count.sorted { $0.value > $1.value }
        guard threads.count >= 3, let first = top.first, first.value * 2 > threads.count,
              top.count < 2 || top[1].value < first.value else { return nil }
        return first.key
    }

    // MARK: TikTok

    static func tiktok(at path: String) throws -> [Sent] {
        let json = try TikTokReader.read(path)
        let me = string("userName", in: json)
        let prefix = "Chat History with "
        var found = false
        var sent: [Sent] = []
        TikTokReader.walk(json) { key, list in
            guard key.hasPrefix(prefix) else { return }
            found = true
            let chat = key.dropFirst(prefix.count).trimmingCharacters(in: CharacterSet(charactersIn: ": "))
            for m in list {
                guard let from = TikTokReader.value(m, ["from"]),
                      // Without the user's own name, only the other person in the chat is surely not them.
                      me.map({ from != $0 }) ?? (from == chat),
                      let content = TikTokReader.value(m, ["content"])?.trimmingCharacters(in: .whitespacesAndNewlines),
                      !content.contains(where: \.isWhitespace), TikTokReader.videoID(content) != nil,
                      let url = TikTokReader.canonical(content),
                      let date = TikTokReader.value(m, ["date"]).flatMap(TikTokReader.parseDate) else { continue }
                sent.append(Sent(url: url, by: from, date: date))
            }
        }
        guard found else {
            throw Failure(message: "The TikTok export has no messages. Request a new one in JSON format with all data.")
        }
        return sent
    }

    /// The first text under `key`, anywhere in the tree.
    private static func string(_ key: String, in node: Any) -> String? {
        if let dict = node as? [String: Any] {
            if let s = dict[key] as? String, !s.isEmpty { return s }
            for v in dict.values { if let s = string(key, in: v) { return s } }
        } else if let list = node as? [Any] {
            for v in list { if let s = string(key, in: v) { return s } }
        }
        return nil
    }
}

/// What the reader found, kept in Sift's folder so the exports are read once
/// and not on every reload: `shared.json`, deleted when the source is off.
struct SharedStore: Codable, Sendable {
    /// The exports it was read from: path and date of each.
    let key: String
    let links: [SharedLink]
    /// Why an export gave nothing, for Settings.
    let problems: [String]
    /// Who sent each link, for the rows. Made from `links`, not saved.
    let senders: [String: [String]]

    private enum CodingKeys: String, CodingKey { case key, links, problems }

    init(key: String, links: [SharedLink], problems: [String]) {
        self.key = key
        self.links = links
        self.problems = problems
        senders = Dictionary(links.map { ($0.url, $0.by) }, uniquingKeysWith: { a, _ in a })
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(key: try c.decode(String.self, forKey: .key), links: try c.decode([SharedLink].self, forKey: .links),
                  problems: try c.decode([String].self, forKey: .problems))
    }

    static var url: URL { StateFile.url.deletingLastPathComponent().appending(path: "shared.json") }

    static func key(instagram: String?, tiktok: String?) -> String {
        [instagram, tiktok].map { p in
            p.map { "\($0)@\(Int(ExportFile.date(of: $0)?.timeIntervalSince1970 ?? 0))" } ?? ""
        }.joined(separator: "|")
    }

    static func load() -> SharedStore? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(SharedStore.self, from: data)
    }

    func save() {
        guard let data = try? JSONEncoder().encode(self) else { return }
        try? data.write(to: Self.url, options: .atomic)
    }

    static func delete() { try? FileManager.default.removeItem(at: url) }

    /// Reads both exports. Slow for a large one: call it off the main actor.
    static func read(instagram: String?, tiktok: String?) -> SharedStore {
        var sent: [SharedReader.Sent] = []
        var problems: [String] = []
        for (path, reader) in [(instagram, SharedReader.instagram), (tiktok, SharedReader.tiktok)] {
            guard let path else { continue }
            do { sent += try reader(path) } catch { problems.append(error.localizedDescription) }
        }
        return SharedStore(key: key(instagram: instagram, tiktok: tiktok), links: SharedReader.merge(sent), problems: problems)
    }
}
