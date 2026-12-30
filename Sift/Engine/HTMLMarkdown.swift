import Foundation

/// HTML to the Markdown the reader draws (Views/ReaderStyle.swift), for feed
/// items and for full articles. No dependencies: a small forgiving parser
/// makes a tree, then the tree is written out block by block.
///
/// What it keeps: paragraphs, headings (h1 to h4, one level down), emphasis,
/// links, images (each a block of its own), bulleted and numbered lists with
/// their nesting, quotes, code, data tables, rules and footnotes. Addresses
/// are resolved against the item's own page. Scripts, embeds, 1-pixel
/// trackers, emoji pictures and layout tables are dropped or flattened.
enum HTMLMarkdown {
    /// `page` is a whole web page's body, not a feed item: menus, headers,
    /// footers, forms and buttons go too.
    static func convert(_ html: String, base: URL?, page: Bool = false) -> String {
        blocks(html, base: base, page: page).joined(separator: "\n\n")
    }

    static func blocks(_ html: String, base: URL?, page: Bool = false) -> [String] {
        let root = Parser(html, dropping: page ? always.union(pageNoise) : always).parse()
        return Writer(root: root, base: base, page: page).run()
    }

    private static let always: Set<String> = ["script", "style", "noscript", "iframe", "svg", "template", "head", "object", "video", "audio", "math"]
    private static let pageNoise: Set<String> = ["nav", "header", "footer", "aside", "form", "button", "select"]

    // MARK: Reading the result

    /// A block that is one image, `![alt](address)`.
    static func isImage(_ block: String) -> Bool { block.hasPrefix("![") && block.hasSuffix(")") && !block.contains("\n") }

    /// A footnote's own block, `[^1]: text`.
    static func isNote(_ block: String) -> Bool { block.hasPrefix("[^") && block.contains("]: ") }

    /// A table block: every line starts with a bar.
    static func isTable(_ block: String) -> Bool { block.hasPrefix("|") && block.contains("\n|") }

    /// The words of a text, without images and footnote marks: for lengths,
    /// first lines and the links an author chose.
    static func prose(_ markdown: String) -> String {
        guard markdown.contains("![") || markdown.contains("[^") else { return markdown }
        return markdown
            .replacingOccurrences(of: #"!\[[^\]\n]*\]\([^)\n]*\)"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"\[\^\d+\]:?"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"\n{3,}"#, with: "\n\n", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: Entities

    private static let named: [String: String] = [
        "amp": "&", "lt": "<", "gt": ">", "quot": "\"", "apos": "'", "nbsp": " ", "mdash": "—", "ndash": "–",
        "hellip": "…", "lsquo": "‘", "rsquo": "’", "ldquo": "“", "rdquo": "”", "sbquo": "‚", "bdquo": "„",
        "laquo": "«", "raquo": "»", "lsaquo": "‹", "rsaquo": "›", "bull": "•", "middot": "·", "copy": "©",
        "reg": "®", "trade": "™", "deg": "°", "plusmn": "±", "times": "×", "divide": "÷", "frac12": "½",
        "frac14": "¼", "frac34": "¾", "euro": "€", "pound": "£", "yen": "¥", "cent": "¢", "sect": "§", "para": "¶",
        "larr": "←", "rarr": "→", "uarr": "↑", "darr": "↓", "harr": "↔", "ne": "≠", "le": "≤", "ge": "≥",
        "asymp": "≈", "minus": "−", "infin": "∞", "sup2": "²", "sup3": "³", "micro": "µ", "dagger": "†", "Dagger": "‡",
        "ensp": " ", "emsp": " ", "thinsp": " ", "shy": "", "zwnj": "", "zwj": "\u{200D}",
        "aacute": "á", "agrave": "à", "acirc": "â", "atilde": "ã", "auml": "ä", "aring": "å", "aelig": "æ",
        "ccedil": "ç", "eacute": "é", "egrave": "è", "ecirc": "ê", "euml": "ë", "iacute": "í", "igrave": "ì",
        "icirc": "î", "iuml": "ï", "ntilde": "ñ", "oacute": "ó", "ograve": "ò", "ocirc": "ô", "otilde": "õ",
        "ouml": "ö", "oslash": "ø", "uacute": "ú", "ugrave": "ù", "ucirc": "û", "uuml": "ü", "szlig": "ß",
        "Aacute": "Á", "Atilde": "Ã", "Auml": "Ä", "Aring": "Å", "Ccedil": "Ç", "Eacute": "É", "Ouml": "Ö",
        "Oslash": "Ø", "Uuml": "Ü", "Ntilde": "Ñ",
    ]
    private static let entity = try! NSRegularExpression(pattern: "&(?:#([0-9]{1,7})|#[xX]([0-9a-fA-F]{1,6})|([a-zA-Z][a-zA-Z0-9]{1,9}));")

    /// Decodes entities once: "&amp;lt;" stays "&lt;".
    static func decode(_ s: String) -> String {
        guard s.contains("&") else { return s }
        let ns = s as NSString
        var out = "", last = 0
        for m in entity.matches(in: s, range: NSRange(location: 0, length: ns.length)) {
            func group(_ i: Int) -> String? { m.range(at: i).location == NSNotFound ? nil : ns.substring(with: m.range(at: i)) }
            let value: String? = if let d = group(1) { UInt32(d).flatMap(Unicode.Scalar.init).map { String(Character($0)) } }
                else if let x = group(2) { UInt32(x, radix: 16).flatMap(Unicode.Scalar.init).map { String(Character($0)) } }
                else { group(3).flatMap { named[$0] } }
            guard let value else { continue }
            out += ns.substring(with: NSRange(location: last, length: m.range.location - last)) + value
            last = m.range.location + m.range.length
        }
        return out + ns.substring(from: last)
    }
}

// MARK: - Tree

private final class HTMLNode {
    /// Empty for text.
    let tag: String
    let attrs: [String: String]
    /// Raw text, entities already decoded.
    let text: String
    var children: [HTMLNode] = []
    weak var parent: HTMLNode?
    /// Place in the document, for "is this link before its target?".
    let order: Int

    init(tag: String, attrs: [String: String] = [:], text: String = "", order: Int) {
        self.tag = tag; self.attrs = attrs; self.text = text; self.order = order
    }

    /// This node or something in it starts a block of its own.
    lazy var hasBlock: Bool = HTMLNode.block.contains(tag) || tag == "img" || children.contains { $0.hasBlock }

    static let block: Set<String> = [
        "p", "div", "section", "article", "main", "figure", "figcaption", "header", "footer", "aside", "nav", "address",
        "h1", "h2", "h3", "h4", "h5", "h6", "ul", "ol", "li", "dl", "dt", "dd", "blockquote", "pre", "table", "caption",
        "thead", "tbody", "tfoot", "tr", "td", "th", "hr", "details", "summary", "center", "fieldset", "body", "html", "root",
    ]
    static let void: Set<String> = ["br", "hr", "img", "input", "meta", "link", "source", "wbr", "col", "area", "base", "embed", "track", "param"]

    var plain: String {
        if tag.isEmpty { return text }
        if tag == "br" { return " " }
        return children.map(\.plain).joined()
    }

    func all(_ match: (HTMLNode) -> Bool) -> [HTMLNode] {
        (match(self) ? [self] : []) + children.flatMap { $0.all(match) }
    }
}

/// Reads tags one after the other and closes what the author left open.
private struct Parser {
    /// Deeper tags join the level above, so a hostile page cannot overflow
    /// the stack.
    static let maxDepth = 120
    private let b: [UInt8]
    private let dropping: Set<String>

    init(_ html: String, dropping: Set<String>) { b = Array(html.utf8); self.dropping = dropping }

    private func string(_ r: Range<Int>) -> String { String(decoding: b[r], as: UTF8.self) }
    private static func isLetter(_ c: UInt8) -> Bool { (65...90).contains(c) || (97...122).contains(c) }
    private static func isSpace(_ c: UInt8) -> Bool { c == 32 || (9...13).contains(c) }

    func parse() -> HTMLNode {
        let root = HTMLNode(tag: "root", order: 0)
        var stack = [root]
        var count = 0
        var i = 0
        func add(_ node: HTMLNode) { node.parent = stack.last; stack.last!.children.append(node) }
        func addText(_ r: Range<Int>) {
            guard !r.isEmpty else { return }
            count += 1
            add(HTMLNode(tag: "", text: HTMLMarkdown.decode(string(r)), order: count))
        }
        /// Closes the nearest open `tags` unless one of `walls` stands before it.
        func close(_ tags: Set<String>, walls: Set<String>) {
            for j in stride(from: stack.count - 1, to: 0, by: -1) {
                if tags.contains(stack[j].tag) { stack.removeSubrange(j...); return }
                if walls.contains(stack[j].tag) { return }
            }
        }
        while i < b.count {
            guard let lt = b[i...].firstIndex(of: 60), lt + 1 < b.count else { addText(i..<b.count); break }
            let next = b[lt + 1]
            if next == 33 || next == 63 { // "<!" or "<?"
                addText(i..<lt)
                if string(lt..<min(lt + 9, b.count)) == "<![CDATA[" { i = lt + 9; continue }
                if b[lt...].starts(with: Array("<!--".utf8)) {
                    i = find("-->", from: lt + 4).map { $0 + 3 } ?? b.count
                } else {
                    i = (b[lt...].firstIndex(of: 62) ?? b.count - 1) + 1
                }
                continue
            }
            let closing = next == 47
            let nameStart = closing ? lt + 2 : lt + 1
            guard nameStart < b.count, Self.isLetter(b[nameStart]) else { addText(i..<(lt + 1)); i = lt + 1; continue }
            addText(i..<lt)
            var k = nameStart
            while k < b.count, !Self.isSpace(b[k]), b[k] != 62, b[k] != 47 { k += 1 }
            let name = string(nameStart..<k).lowercased()
            let (attrs, end) = attributes(from: k)
            i = end
            if closing {
                // An inline end tag never closes a block around it.
                close([name], walls: HTMLNode.block.contains(name) ? (["li", "td", "th"].contains(name) ? ["table", "ul", "ol"] : (name == "table" ? [] : ["td", "th"])) : HTMLNode.block)
                continue
            }
            if dropping.contains(name) {
                if !HTMLNode.void.contains(name) { i = skip(name, from: end) }
                continue
            }
            switch name {
            case "li": close(["li"], walls: ["ul", "ol", "table"])
            case "td", "th": close(["td", "th"], walls: ["table", "tr"])
            case "tr": close(["tr"], walls: ["table"])
            case "tbody", "thead", "tfoot": close(["tbody", "thead", "tfoot"], walls: ["table"])
            case "dt", "dd": close(["dt", "dd"], walls: ["dl"])
            default: break
            }
            if HTMLNode.block.contains(name) { close(["p"], walls: HTMLNode.block.subtracting(["p"])) }
            count += 1
            let node = HTMLNode(tag: name, attrs: attrs, order: count)
            add(node)
            if !HTMLNode.void.contains(name), stack.count < Self.maxDepth { stack.append(node) }
        }
        return root
    }

    private func find(_ s: String, from: Int) -> Int? {
        let needle = Array(s.utf8)
        var i = from
        while i + needle.count <= b.count {
            guard let hit = b[i...].firstIndex(of: needle[0]), hit + needle.count <= b.count else { return nil }
            if b[hit..<(hit + needle.count)].elementsEqual(needle) { return hit }
            i = hit + 1
        }
        return nil
    }

    /// Past the end tag of `name`, counting the same tag inside.
    private func skip(_ name: String, from: Int) -> Int {
        let n = Array(name.utf8)
        var i = from, depth = 1
        while let lt = i < b.count ? b[i...].firstIndex(of: 60) : nil {
            let closing = lt + 1 < b.count && b[lt + 1] == 47
            let s = closing ? lt + 2 : lt + 1
            i = lt + 1
            guard s + n.count <= b.count, zip(b[s..<(s + n.count)], n).allSatisfy({ ($0 | 32) == $1 }) else { continue }
            let after = s + n.count < b.count ? b[s + n.count] : 62
            guard after == 62 || after == 47 || Self.isSpace(after) else { continue }
            // Script and style hold no tags, only text that can look like one.
            if closing { depth -= 1 } else if name != "script", name != "style" { depth += 1 }
            i = (b[s...].firstIndex(of: 62) ?? b.count - 1) + 1
            if depth == 0 { return i }
        }
        // Never closed: drop the tag only, not the rest of the article.
        return from
    }

    private func attributes(from start: Int) -> ([String: String], Int) {
        var out: [String: String] = [:]
        var i = start
        while i < b.count, b[i] != 62 {
            if Self.isSpace(b[i]) || b[i] == 47 { i += 1; continue }
            let n = i
            while i < b.count, !Self.isSpace(b[i]), b[i] != 61, b[i] != 62, b[i] != 47 { i += 1 }
            if i == n { i += 1; continue }
            let name = string(n..<i).lowercased()
            while i < b.count, Self.isSpace(b[i]) { i += 1 }
            guard i < b.count, b[i] == 61 else { if out[name] == nil { out[name] = "" }; continue }
            i += 1
            while i < b.count, Self.isSpace(b[i]) { i += 1 }
            guard i < b.count else { break }
            var v = i
            if b[i] == 34 || b[i] == 39 {
                let quote = b[i]
                v = i + 1
                i = b[v...].firstIndex(of: quote) ?? b.count
                if out[name] == nil { out[name] = HTMLMarkdown.decode(string(v..<i)) }
                i = min(i + 1, b.count)
            } else {
                while i < b.count, !Self.isSpace(b[i]), b[i] != 62 { i += 1 }
                if out[name] == nil { out[name] = HTMLMarkdown.decode(string(v..<i)) }
            }
        }
        return (out, min(i + 1, b.count))
    }
}

// MARK: - Writer

private final class Writer {
    private let root: HTMLNode
    private let base: URL?
    private let page: Bool
    /// Footnotes: the number of each link to a note, and each note's text node.
    private var refs: [ObjectIdentifier: Int] = [:]
    private var notes: [(number: Int, node: HTMLNode)] = []
    private var noteNodes: Set<ObjectIdentifier> = []

    init(root: HTMLNode, base: URL?, page: Bool) { self.root = root; self.base = base; self.page = page }

    func run() -> [String] {
        findNotes()
        var out = blocks(root)
        if !notes.isEmpty {
            // The notes moved into the text: their heading and rule go.
            while let last = out.last, last == "---" || last.range(of: #"^#+ (foot|end)?notes?:?$"#, options: [.regularExpression, .caseInsensitive]) != nil {
                out.removeLast()
            }
            for note in notes {
                noteNodes.remove(ObjectIdentifier(note.node))
                var text = blocks(note.node).filter { $0 != "---" }.joined(separator: "\n").replacingOccurrences(of: "```\n", with: "")
                text = text.replacingOccurrences(of: #"^\s*(?:[-*] |[\[(]?\#(note.number)[\]).:]+\s+)"#, with: "", options: .regularExpression)
                    .replacingOccurrences(of: #"\n{2,}"#, with: "\n", options: .regularExpression)
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                noteNodes.insert(ObjectIdentifier(note.node))
                if !text.isEmpty { out.append("[^\(note.number)]: \(text)") }
            }
        }
        return out
    }

    // MARK: Footnotes

    /// A link to somewhere on the same page: the part after "#".
    private func fragment(_ node: HTMLNode) -> String? {
        guard node.tag == "a", let href = node.attrs["href"], let hash = href.firstIndex(of: "#") else { return nil }
        let id = String(href[href.index(after: hash)...])
        guard !id.isEmpty else { return nil }
        if hash != href.startIndex {
            guard let base, let url = URL(string: String(href[..<hash]), relativeTo: base) else { return nil }
            func key(_ u: URL) -> String { "\(u.host() ?? "")\(u.path())".trimmingCharacters(in: CharacterSet(charactersIn: "/")).lowercased() }
            guard key(url) == key(base) else { return nil }
        }
        return id.removingPercentEncoding ?? id
    }

    /// A footnote is a short link ("1", "[1]", "*") to a small block further
    /// down the same page.
    private func findNotes() {
        var ids: [String: HTMLNode] = [:]
        for n in root.all({ $0.attrs["id"] != nil || ($0.tag == "a" && $0.attrs["name"] != nil) }) {
            for key in ["id", "name"] { if let id = n.attrs[key], !id.isEmpty, ids[id] == nil { ids[id] = n } }
        }
        guard !ids.isEmpty else { return }
        var numbers: [ObjectIdentifier: Int] = [:]
        var target: [ObjectIdentifier: String] = [:]
        for a in root.all({ $0.tag == "a" }) {
            guard let id = fragment(a), let hit = ids[id], hit.order > a.order else { continue }
            let label = a.plain.trimmingCharacters(in: .whitespacesAndNewlines)
            guard label.range(of: #"^[\[(]?(\d{1,3}|[a-z]|[*†‡§¶]{1,3})[\])]?$"#, options: [.regularExpression, .caseInsensitive]) != nil else { continue }
            var node = hit
            while !["li", "p", "div", "dd", "td", "section", "aside", "blockquote"].contains(node.tag) {
                guard let up = node.parent, up.tag != "root" else { break }
                node = up
            }
            let key = ObjectIdentifier(node)
            // Not a note when the link sits inside it, when it is a chapter,
            // or when two notes share one block.
            var up: HTMLNode? = a, inside = false
            while let u = up { if u === node { inside = true; break }; up = u.parent }
            guard !inside, HTMLNode.block.contains(node.tag), !node.tag.hasPrefix("h"), node.plain.utf8.count < 4_000,
                  target[key] == nil || target[key] == id else { continue }
            if numbers[key] == nil {
                numbers[key] = numbers.count + 1
                target[key] = id
                notes.append((numbers.count, node))
                noteNodes.insert(key)
            }
            refs[ObjectIdentifier(a)] = numbers[key]
        }
    }

    // MARK: Blocks

    private func blocks(_ node: HTMLNode) -> [String] {
        var out: [String] = []
        var line = ""
        func flush() {
            // Two line breaks in a row are how older blogs start a paragraph.
            for part in line.replacingOccurrences(of: #"\n\s*\n"#, with: "\u{1E}", options: .regularExpression).split(separator: "\u{1E}") {
                let text = Self.tidy(String(part))
                if !text.isEmpty { out.append(text) }
            }
            line = ""
        }
        for child in node.children {
            if noteNodes.contains(ObjectIdentifier(child)) { flush(); continue }
            guard child.hasBlock else { line += inline(child); continue }
            // An emoji picture stays in its sentence.
            if child.tag == "img" {
                switch image(child) {
                case .inline(let s): line += s
                case .block(let s): flush(); out.append(s)
                case .none: break
                }
                continue
            }
            // Small inline wrappers around only an emoji picture.
            if !HTMLNode.block.contains(child.tag), child.all({ HTMLNode.block.contains($0.tag) }).isEmpty,
               child.all({ $0.tag == "img" }).allSatisfy({ if case .block = image($0) { false } else { true } }) {
                line += inline(child); continue
            }
            flush()
            out += block(child)
        }
        flush()
        return out
    }

    private func block(_ node: HTMLNode) -> [String] {
        switch node.tag {
        case "h1", "h2", "h3", "h4", "h5", "h6":
            let level = min(Int(node.tag.dropFirst())! + 1, 4)
            let text = Self.tidy(inline(node)).replacingOccurrences(of: "\n", with: " ").replacingOccurrences(of: "**", with: "")
            return (text.isEmpty ? [] : [String(repeating: "#", count: level) + " " + text]) + images(in: node)
        case "pre":
            let code = raw(node).replacingOccurrences(of: "```", with: "'''").trimmingCharacters(in: .newlines)
            return code.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? [] : ["```\n\(code)\n```"]
        case "blockquote":
            let inner = blocks(node)
            guard !inner.isEmpty else { return [] }
            return [inner.joined(separator: "\n\n").split(separator: "\n", omittingEmptySubsequences: false)
                .map { $0.isEmpty ? ">" : "> " + $0 }.joined(separator: "\n")]
        case "ul", "ol": return list(node, level: 0)
        case "table": return table(node)
        case "hr": return ["---"]
        case "dt", "summary":
            let text = Self.tidy(inline(node)).replacingOccurrences(of: "**", with: "")
            return text.isEmpty ? [] : ["**\(text)**"]
        case "figcaption", "caption":
            return blocks(node).map { HTMLMarkdown.isImage($0) || $0.contains("*") || $0.contains("\n") ? $0 : "*\($0)*" }
        case "a":
            // A link around whole blocks: the pictures, then the words as one link.
            let pictures = images(in: node)
            let text = Self.tidy(inline(node)).replacingOccurrences(of: "\n", with: " ")
            return pictures + (text.isEmpty ? [] : [text])
        default:
            return blocks(node)
        }
    }

    private func images(in node: HTMLNode) -> [String] {
        node.all { $0.tag == "img" }.compactMap { if case .block(let s) = image($0) { s } else { nil } }
    }

    /// A list as one block, a line per item, four spaces per level. A picture,
    /// table, quote or code block inside an item stands alone, and the list
    /// goes on after it.
    private func list(_ node: HTMLNode, level: Int) -> [String] {
        var out: [String] = []
        var lines: [String] = []
        func flush() { if !lines.isEmpty { out.append(lines.joined(separator: "\n")); lines = [] } }
        let ordered = node.tag == "ol"
        var number = node.attrs["start"].flatMap { Int($0) } ?? 1
        let pad = String(repeating: "    ", count: min(level, 5))
        for child in node.children {
            guard !noteNodes.contains(ObjectIdentifier(child)) else { number += 1; continue }
            if child.tag == "ul" || child.tag == "ol" {
                // A list straight inside a list, without its item.
                for b in list(child, level: level + 1) { Self.isList(b) ? lines.append(b) : { flush(); out.append(b) }() }
                continue
            }
            guard child.tag == "li" || !Self.tidy(inline(child)).isEmpty || child.hasBlock else { continue }
            if let v = child.attrs["value"].flatMap({ Int($0) }) { number = v }
            let marker = ordered ? "\(number). " : "- "
            var first = true
            func add(_ text: String) {
                for part in text.split(separator: "\n") where !part.allSatisfy(\.isWhitespace) {
                    lines.append(pad + (first ? marker : "    ") + part.trimmingCharacters(in: .whitespaces))
                    first = false
                }
            }
            // The item's own text, with lists inside it one level down.
            var run = HTMLNode(tag: "div", order: 0)
            func flushRun() {
                for b in blocks(run) {
                    if b.hasPrefix("```") || b.hasPrefix(">") || HTMLMarkdown.isImage(b) || HTMLMarkdown.isTable(b) || b == "---" { flush(); out.append(b) } else { add(b.hasPrefix("#") ? "**" + b.drop { $0 == "#" || $0 == " " } + "**" : b) }
                }
                run = HTMLNode(tag: "div", order: 0)
            }
            for part in child.tag == "li" ? child.children : [child] {
                if part.tag == "ul" || part.tag == "ol" {
                    flushRun()
                    for b in list(part, level: level + 1) {
                        if Self.isList(b) { lines.append(b) } else { flush(); out.append(b) }
                    }
                } else {
                    run.children.append(part)
                }
            }
            flushRun()
            number += 1
        }
        flush()
        return out
    }

    private static func isList(_ b: String) -> Bool {
        b.range(of: #"^\s*(?:[-*]|\d+\.) "#, options: .regularExpression) != nil && !b.hasPrefix("---")
    }

    /// A data table as a pipe table; a layout table as its cells' blocks.
    private func table(_ node: HTMLNode) -> [String] {
        func own(_ n: HTMLNode, _ tags: Set<String>) -> [HTMLNode] {
            n.children.flatMap { tags.contains($0.tag) ? [$0] : ($0.tag == "table" ? [] : own($0, tags)) }
        }
        let caption = own(node, ["caption"]).flatMap { block($0) }
        let rows = own(node, ["tr"]).map { own($0, ["td", "th"]) }.filter { !$0.isEmpty }
        let columns = rows.map(\.count).max() ?? 0
        let nested = !node.children.flatMap { $0.all { ["table", "pre", "ul", "ol", "blockquote"].contains($0.tag) } }.isEmpty
        let long = rows.joined().contains { $0.plain.utf8.count > 400 }
        guard rows.count >= 2, columns >= 2, columns <= 12, rows.count <= 200, !nested, !long,
              node.attrs["role"] != "presentation", images(in: node).isEmpty else {
            return caption + rows.joined().flatMap { blocks($0) }
        }
        func row(_ cells: [String]) -> String { "| " + (cells + Array(repeating: "", count: columns - cells.count)).joined(separator: " | ") + " |" }
        var lines = rows.map { cells in
            row(cells.map { Self.tidy(blocks($0).joined(separator: " ")).replacingOccurrences(of: "\n", with: " ").replacingOccurrences(of: "|", with: "\\|") })
        }
        // Markdown needs a header row; a table without one gets an empty one.
        let headed = rows[0].allSatisfy { $0.tag == "th" } || rows[0][0].parent?.parent?.tag == "thead"
        if !headed { lines.insert(row([]), at: 0) }
        lines.insert("|" + String(repeating: " --- |", count: columns), at: 1)
        return caption + [lines.joined(separator: "\n")]
    }

    private func raw(_ node: HTMLNode) -> String {
        if node.tag.isEmpty { return node.text.replacingOccurrences(of: "\r\n", with: "\n") }
        if node.tag == "br" { return "\n" }
        let inner = node.children.map(raw).joined()
        return ["div", "p", "li", "tr"].contains(node.tag) && !inner.hasSuffix("\n") ? inner + "\n" : inner
    }

    // MARK: Inline

    private func inline(_ node: HTMLNode) -> String {
        switch node.tag {
        case "": return Self.fold(node.text)
        case "br": return "\n"
        case "img":
            if case .inline(let s) = image(node) { return s }
            return ""
        case "strong", "b": return wrap(node, "**")
        case "em", "i", "cite", "dfn": return wrap(node, "*")
        case "del", "s", "strike": return wrap(node, "~~")
        case "q": return "“" + inner(node) + "”"
        case "code", "kbd", "samp", "tt":
            let code = Self.fold(node.plain).trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "`", with: "'")
            return code.isEmpty ? "" : "`\(code)`"
        case "sup", "sub":
            let text = inner(node)
            guard !text.contains("[^") else { return text.trimmingCharacters(in: .whitespaces) }
            let small = node.tag == "sup" ? Self.superscript : Self.subscript_
            let mapped = text.map { small[$0] }
            return mapped.contains { $0 == nil } ? text : String(mapped.compactMap { $0 })
        case "a": return link(node)
        default: return inner(node)
        }
    }

    private func inner(_ node: HTMLNode) -> String {
        node.children.filter { !noteNodes.contains(ObjectIdentifier($0)) }.map {
            HTMLNode.block.contains($0.tag) ? " " + inline($0) + " " : inline($0)
        }.joined()
    }

    /// Spaces inside the tags go outside the markers: "<strong>1: </strong>"
    /// must become "**1:** ", because "**1: **" is not Markdown.
    private func wrap(_ node: HTMLNode, _ mark: String) -> String {
        let text = inner(node)
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return text }
        let lead = text.prefix { $0.isWhitespace }, tail = String(text.reversed().prefix { $0.isWhitespace }.reversed())
        guard !trimmed.contains(mark) || (mark == "*" && !trimmed.hasPrefix("*")) else { return text }
        // A line break ends emphasis: mark each line.
        let marked = trimmed.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            .map { mark + $0 + mark }.joined(separator: "\n")
        return lead + marked + tail
    }

    private func link(_ node: HTMLNode) -> String {
        if let n = refs[ObjectIdentifier(node)] { return "[^\(n)]" }
        let text = inner(node)
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        // The way back from a footnote, and links within the page: words only.
        if fragment(node) != nil { return trimmed.count <= 3 || "↩↑⤴".contains(where: trimmed.contains) ? "" : text }
        guard !trimmed.isEmpty, let href = node.attrs["href"], let url = Self.address(href, base, mail: true) else { return text }
        let lead = text.prefix { $0.isWhitespace }.isEmpty ? "" : " ", tail = text.last?.isWhitespace == true ? " " : ""
        return "\(lead)[\(trimmed.replacingOccurrences(of: "\n", with: " "))](\(url))\(tail)"
    }

    // MARK: Images

    private enum Picture { case none, inline(String), block(String) }

    private func image(_ node: HTMLNode) -> Picture {
        let a = node.attrs
        let alt = Self.fold(a["alt"] ?? "").trimmingCharacters(in: .whitespaces)
        let kind = (a["class"] ?? "").lowercased()
        func size(_ k: String) -> Int? { a[k].flatMap { Int($0.prefix { $0.isNumber }) } }
        let w = size("width"), h = size("height")
        if kind.contains("emoji") || kind.contains("smiley") || (h ?? 99) <= 24 && (w ?? 99) <= 24 && (h ?? 0) > 3 { return .inline(alt.count <= 12 ? alt : "") }
        if (w ?? 99) <= 3 || (h ?? 99) <= 3 { return .none }
        // On a page a small picture is a face or a button.
        if page, let w, w < 100 { return .none }
        let candidates = [a["data-src"], a["data-original"], a["data-lazy-src"], a["src"]].compactMap { $0 }
            .filter { !$0.isEmpty && !$0.hasPrefix("data:") && $0.range(of: #"(blank|spacer|placeholder|pixel|transparent)[\w-]*\.(gif|png|svg)"#, options: [.regularExpression, .caseInsensitive]) == nil }
        guard let found = candidates.first ?? Self.best(a["srcset"] ?? a["data-srcset"]) ,
              let url = Self.address(found, base, mail: false) else { return .none }
        if ["feeds.feedburner.com/~", "pixel.wp.com", "stats.wordpress.com", "/open.gif", "feedsportal.com"].contains(where: url.contains) { return .none }
        let label = String(alt.replacingOccurrences(of: #"[\[\]]"#, with: "", options: .regularExpression).prefix(300))
        return .block("![\(label)](\(url))")
    }

    /// The widest picture of a srcset, up to 1,600 pixels.
    private static func best(_ srcset: String?) -> String? {
        guard let srcset, let re = try? NSRegularExpression(pattern: #"([^\s,]\S*)\s+(\d+(?:\.\d+)?)[wx]"#) else { return nil }
        let ns = srcset as NSString
        let all = re.matches(in: srcset, range: NSRange(location: 0, length: ns.length))
            .map { (ns.substring(with: $0.range(at: 1)), Double(ns.substring(with: $0.range(at: 2))) ?? 0) }
        return (all.filter { $0.1 <= 1600 }.max { $0.1 < $1.1 } ?? all.min { $0.1 < $1.1 })?.0
    }

    // MARK: Text

    /// An absolute web address that is safe inside Markdown's brackets.
    private static func address(_ s: String, _ base: URL?, mail: Bool) -> String? {
        let t = s.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: " ", with: "%20")
        guard let url = URL(string: t, relativeTo: base)?.absoluteURL, let scheme = url.scheme?.lowercased() else { return nil }
        guard scheme == "http" || scheme == "https" ? url.host() != nil : (mail && scheme == "mailto") else { return nil }
        return url.absoluteString.replacingOccurrences(of: "(", with: "%28").replacingOccurrences(of: ")", with: "%29")
    }

    /// Runs of white space become one space.
    private static func fold(_ s: String) -> String {
        s.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
    }

    private static func tidy(_ s: String) -> String {
        s.replacingOccurrences(of: #"[ \t]*\n[ \t]*"#, with: "\n", options: .regularExpression)
            .replacingOccurrences(of: #"[ \t]{2,}"#, with: " ", options: .regularExpression)
            .replacingOccurrences(of: #"\n{2,}"#, with: "\n", options: .regularExpression)
            .replacingOccurrences(of: #"[\[(](\[\^\d+\])[\])]"#, with: "$1", options: .regularExpression)
            .replacingOccurrences(of: #"\s+(\[\^\d+\])"#, with: "$1", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static let superscript = Dictionary(uniqueKeysWithValues: zip("0123456789+-n", "⁰¹²³⁴⁵⁶⁷⁸⁹⁺⁻ⁿ"))
    private static let subscript_ = Dictionary(uniqueKeysWithValues: zip("0123456789+-", "₀₁₂₃₄₅₆₇₈₉₊₋"))
}
