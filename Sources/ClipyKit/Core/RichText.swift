import AppKit

/// The formatting of a copied rich-text clip, reduced to what a tile can show.
/// Parsed locally from RTF or HTML; nothing is ever fetched.
struct RichText: Equatable, Sendable {
    struct Style: OptionSet, Hashable, Sendable {
        let rawValue: Int
        static let bold = Style(rawValue: 1)
        static let italic = Style(rawValue: 2)
        static let underline = Style(rawValue: 4)
        static let highlight = Style(rawValue: 8)
        static let heading = Style(rawValue: 16)
        static let link = Style(rawValue: 32)
        static let code = Style(rawValue: 64)
    }

    struct Run: Equatable, Sendable {
        var text: String
        var style: Style
    }

    private(set) var runs: [Run] = []
    private var hasList = false

    /// Whether formatting tells parts of the clip apart. A style that covers
    /// all of it (a plain sentence copied from a web page) doesn't count.
    var isFormatted: Bool {
        hasList || Set(runs.filter { !$0.text.allSatisfy(\.isWhitespace) }.map(\.style)).count > 1
    }

    /// Whether the source marked all of it as code, as web pages do with snippets.
    var isCode: Bool {
        let visible = runs.filter { !$0.text.allSatisfy(\.isWhitespace) }
        return !visible.isEmpty && visible.allSatisfy { $0.style.contains(.code) }
    }

    private static let maxCharacters = 2_000

    init?(_ payload: PasteboardPayload) {
        if let rtf = payload.data(forType: PasteboardConventions.rtf),
           let string = NSAttributedString(rtf: rtf, documentAttributes: nil) {
            self.init(string)
        } else if let html = payload.data(forType: PasteboardConventions.html) {
            self.init(html: String(decoding: html.prefix(400_000), as: UTF8.self))
        } else {
            return nil
        }
    }

    // MARK: RTF

    init(_ string: NSAttributedString) {
        let range = NSRange(location: 0, length: min(string.length, Self.maxCharacters))
        string.enumerateAttributes(in: range) { attributes, range, _ in
            var style: Style = []
            let traits = (attributes[.font] as? NSFont)?.fontDescriptor.symbolicTraits ?? []
            if traits.contains(.bold) { style.insert(.bold) }
            if traits.contains(.italic) { style.insert(.italic) }
            if attributes[.link] != nil {
                style.insert(.link)
            } else if (attributes[.underlineStyle] as? Int ?? 0) != 0 {
                style.insert(.underline)
            }
            if let color = (attributes[.backgroundColor] as? NSColor)?.usingColorSpace(.sRGB),
               Self.isMarker(color.redComponent, color.greenComponent, color.blueComponent, color.alphaComponent) {
                style.insert(.highlight)
            }
            append(string.attributedSubstring(from: range).string, style)
        }
    }

    // MARK: HTML

    init(html: String) {
        var stack: [(tag: String, style: Style)] = []
        var hidden = 0
        var length = 0
        var rest = Substring(html)

        while !rest.isEmpty, length < Self.maxCharacters {
            guard rest.first == "<" else {
                let end = rest.firstIndex(of: "<") ?? rest.endIndex
                if hidden == 0 {
                    let words = Self.collapse(Self.decodeEntities(rest[..<end]), after: runs.last?.text.last)
                    append(words, stack.last?.style ?? [])
                    length += words.count
                }
                rest = rest[end...]
                continue
            }
            if rest.hasPrefix("<!--") {
                rest = rest.range(of: "-->").map { rest[$0.upperBound...] } ?? ""
                continue
            }
            guard let close = rest.firstIndex(of: ">") else { break }
            let tag = rest[rest.index(after: rest.startIndex)..<close]
            rest = rest[rest.index(after: close)...]
            let closing = tag.hasPrefix("/")
            let name = tag.drop { $0 == "/" }.prefix { $0.isLetter || $0.isNumber }.lowercased()
            guard !name.isEmpty else { continue }

            if Self.blocks.contains(name) { breakLine() }
            if Self.invisible.contains(name) {
                hidden = max(0, hidden + (closing ? -1 : 1))
            } else if closing {
                if let index = stack.lastIndex(where: { $0.tag == name }) { stack.removeSubrange(index...) }
            } else if !Self.void.contains(name), !tag.hasSuffix("/") {
                if name == "li" { hasList = true }
                stack.append((name, Self.style(of: name, tag, inheriting: stack.last?.style ?? [])))
            }
        }
        while let last = runs.last {
            let kept = last.text.prefix(last.text.count - last.text.reversed().prefix(while: \.isWhitespace).count)
            if kept.isEmpty { runs.removeLast(); continue }
            runs[runs.count - 1].text = String(kept)
            break
        }
    }

    private static let blocks: Set = ["p", "div", "br", "li", "ul", "ol", "h1", "h2", "h3", "h4", "h5", "h6", "tr", "blockquote", "pre", "section", "article", "header", "table"]
    private static let void: Set = ["br", "img", "hr", "meta", "link", "input", "wbr", "col", "source"]
    private static let invisible: Set = ["head", "style", "script", "title", "noscript", "svg"]

    private static func style(of name: String, _ tag: Substring, inheriting inherited: Style) -> Style {
        var style = inherited
        switch name {
        case "b", "strong", "th": style.insert(.bold)
        case "i", "em", "cite": style.insert(.italic)
        case "u", "ins": style.insert(.underline)
        case "mark": style.insert(.highlight)
        case "a": style.insert(.link)
        case "code", "pre", "kbd", "samp": style.insert(.code)
        case "h1", "h2", "h3", "h4", "h5", "h6": style.insert(.heading)
        default: break
        }
        guard let css = attribute("style", in: tag) else { return style }
        for rule in css.lowercased().split(separator: ";") {
            let pair = rule.split(separator: ":", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
            guard pair.count == 2 else { continue }
            switch pair[0] {
            case "font-weight":
                let heavy = pair[1].hasPrefix("bold") || (Int(pair[1].prefix(3)) ?? 0) >= 600
                if heavy { style.insert(.bold) } else { style.remove(.bold) }
            case "font-style":
                if pair[1].hasPrefix("italic") { style.insert(.italic) } else { style.remove(.italic) }
            case "background-color", "background":
                if let c = ClipColor(pair[1]) {
                    if isMarker(c.red, c.green, c.blue, 1) { style.insert(.highlight) } else { style.remove(.highlight) }
                }
            default:
                break
            }
        }
        return style
    }

    private static func attribute(_ name: String, in tag: Substring) -> String? {
        guard let start = tag.range(of: name + "=", options: .caseInsensitive)?.upperBound, start < tag.endIndex else { return nil }
        let quote = tag[start]
        guard quote == "\"" || quote == "'" else { return nil }
        let body = tag[tag.index(after: start)...]
        return decodeEntities(body.prefix { $0 != quote })
    }

    // MARK: Helpers

    /// A highlighter colour, as opposed to a white, grey or dark page background.
    private static func isMarker(_ r: Double, _ g: Double, _ b: Double, _ alpha: Double) -> Bool {
        let high = max(r, g, b), low = min(r, g, b)
        return alpha > 0.2 && high > 0.6 && high - low > 0.2
    }

    private mutating func append(_ text: String, _ style: Style) {
        guard !text.isEmpty else { return }
        if runs.last?.style == style { runs[runs.count - 1].text += text } else { runs.append(Run(text: text, style: style)) }
    }

    private mutating func breakLine() {
        guard let last = runs.last, last.text.last != "\n" else { return }
        runs[runs.count - 1].text += "\n"
    }

    private static func collapse(_ text: String, after previous: Character?) -> String {
        var result = ""
        var space = previous.map(\.isWhitespace) ?? true
        for c in text {
            if c.isWhitespace {
                if !space { result.append(" ") }
                space = true
            } else {
                result.append(c)
                space = false
            }
        }
        return result
    }

    private static let entities = ["amp": "&", "lt": "<", "gt": ">", "quot": "\"", "apos": "'", "nbsp": " ", "ndash": "–",
                                   "mdash": "—", "hellip": "…", "lsquo": "‘", "rsquo": "’", "ldquo": "“", "rdquo": "”", "bull": "•"]

    private static func decodeEntities(_ text: Substring) -> String {
        guard text.contains("&") else { return String(text) }
        var result = ""
        var rest = text
        while let amp = rest.firstIndex(of: "&") {
            result += rest[..<amp]
            let after = rest.index(after: amp)
            if let end = rest[after...].prefix(12).firstIndex(of: ";"), let decoded = entity(rest[after..<end]) {
                result += decoded
                rest = rest[rest.index(after: end)...]
            } else {
                result += "&"
                rest = rest[after...]
            }
        }
        return result + rest
    }

    private static func entity(_ name: Substring) -> String? {
        guard name.hasPrefix("#") else { return entities[String(name)] }
        let digits = name.dropFirst()
        let value = digits.lowercased().hasPrefix("x") ? UInt32(digits.dropFirst(), radix: 16) : UInt32(digits)
        return value.flatMap(Unicode.Scalar.init).map { String(Character($0)) }
    }
}
