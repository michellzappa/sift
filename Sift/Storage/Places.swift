import Foundation

/// Where you stopped reading, shared by every device through plain files, the
/// same way as seen marks: iCloud Drive/Sift/places/<device>.json, one file
/// per device (URL → mark), newest mark per URL wins. The Mac and the phone
/// compile this file.
struct PlaceMark: Codable, Sendable, Equatable {
    /// How far through the text: 0 the top, 1 the end. 0 also means finished.
    var place: Double
    var at: Date
}

struct Places: Sendable, Equatable {
    static let folderName = "places"
    /// Newest marks a device keeps.
    static let limit = 500

    private(set) var merged: [String: PlaceMark] = [:]
    private(set) var own: [String: PlaceMark] = [:]

    /// Where to open this text; nil for the top.
    func place(_ url: String) -> Double? {
        guard let p = merged[url]?.place, p > 0 else { return nil }
        return p
    }

    /// Remembers a place. The first lines and the last count as the top, so
    /// a finished article opens at its start. False when nothing changed.
    mutating func set(_ place: Double, for url: String, at: Date = Date()) -> Bool {
        let p = place < 0.02 || place > 0.97 ? 0 : (place * 1_000).rounded() / 1_000
        guard p.isFinite, p != (merged[url]?.place ?? 0) else { return false }
        let mark = PlaceMark(place: p, at: at)
        own[url] = mark
        merged[url] = mark
        if own.count > Self.limit {
            own = Dictionary(uniqueKeysWithValues: own.sorted { $0.value.at > $1.value.at }.prefix(Self.limit).map { ($0.key, $0.value) })
        }
        return true
    }

    mutating func merge(_ marks: [String: PlaceMark], isOwn: Bool = false) {
        for (url, mark) in marks where (0...1).contains(mark.place) {
            if (merged[url]?.at ?? .distantPast) < mark.at { merged[url] = mark }
            if isOwn, (own[url]?.at ?? .distantPast) < mark.at { own[url] = mark }
        }
    }

    static func decode(_ data: Data) -> [String: PlaceMark]? {
        let d = JSONDecoder(); d.dateDecodingStrategy = .iso8601
        return try? d.decode([String: PlaceMark].self, from: data)
    }

    func encodedOwn() -> Data? {
        let e = JSONEncoder(); e.dateEncodingStrategy = .iso8601; e.outputFormatting = [.sortedKeys]
        return try? e.encode(own)
    }
}
