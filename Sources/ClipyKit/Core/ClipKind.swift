import Foundation

/// What a clip *is* to the person who copied it — the badge on its tile.
///
/// `ClipboardContentType` records which formats the source app supplied, which
/// says little about text: browsers attach HTML to every copy. So text is
/// judged by its content, in this order:
/// 1. **Colour** – the whole clip is one colour value (`#F4B06C`, `rgb(…)`, `hsl(…)`).
/// 2. **Code** – the page it came from marked it as code, or it came from a
///    terminal or code editor and isn't prose, or it reads like code.
/// 3. **Rich text** – it carries formatting that varies within the clip (`RichText`).
/// 4. **Text** – everything else.
enum ClipKind: CaseIterable, Sendable {
    case text, rich, link, image, screenshot, file, code, color

    var title: String {
        switch self {
        case .text: return "Text"
        case .rich: return "Rich text"
        case .link: return "Link"
        case .image: return "Image"
        case .screenshot: return "Screenshot"
        case .file: return "File"
        case .code: return "Code"
        case .color: return "Colour"
        }
    }

    /// `rich`: the clip's formatting, once it has been read.
    static func of(_ item: ClipboardItem, rich: RichText?) -> ClipKind {
        switch item.type {
        case .url: return .link
        case .image: return .image
        case .screenshot: return .screenshot
        case .files: return .file
        case .text, .richText, .other:
            let text = item.textPreview ?? ""
            if ClipColor(text) != nil { return .color }
            if rich?.isCode == true || CodeDetector.isCode(text, sourceBundleID: item.sourceAppBundleID) { return .code }
            return rich?.isFormatted == true ? .rich : .text
        }
    }
}

/// A colour written as text.
struct ClipColor: Equatable, Sendable {
    var red, green, blue: Double

    /// Whether dark lettering reads better on it.
    var isLight: Bool { 0.299 * red + 0.587 * green + 0.114 * blue > 0.55 }

    init(red: Double, green: Double, blue: Double) {
        (self.red, self.green, self.blue) = (red, green, blue)
    }

    /// Nil unless `text` is nothing but a colour: `#RGB`, `#RRGGBB`,
    /// `#RRGGBBAA`, `rgb()/rgba()` or `hsl()/hsla()`.
    init?(_ text: String?) {
        guard let text = text?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
              text.count <= 40 else { return nil }
        if text.hasPrefix("#") { self.init(hex: String(text.dropFirst())) } else { self.init(function: text) }
    }

    private init?(hex: String) {
        guard hex.allSatisfy({ $0.isASCII && $0.isHexDigit }) else { return nil }
        var digits = hex
        if hex.count == 3 {
            // "#123" is far more often an issue number than a colour; "#333" is not.
            if hex.allSatisfy(\.isNumber), Set(hex).count > 1 { return nil }
            digits = hex.map { "\($0)\($0)" }.joined()
        }
        guard digits.count == 6 || digits.count == 8, let value = UInt32(digits.prefix(6), radix: 16) else { return nil }
        self.init(red: Double(value >> 16 & 0xFF) / 255, green: Double(value >> 8 & 0xFF) / 255, blue: Double(value & 0xFF) / 255)
    }

    private init?(function: String) {
        guard let open = function.firstIndex(of: "("), function.hasSuffix(")") else { return nil }
        let name = function[..<open]
        let parts = function[function.index(after: open)...].dropLast()
            .split { ", /".contains($0) }
            .map(String.init)
        guard parts.count == 3 || parts.count == 4 else { return nil }
        func number(_ s: String, percentOf full: Double = 1) -> Double? {
            s.hasSuffix("%") ? Double(s.dropLast()).map { $0 / 100 * full } : Double(s.replacingOccurrences(of: "deg", with: ""))
        }
        switch name {
        case "rgb", "rgba":
            let c = parts.prefix(3).compactMap { number($0, percentOf: 255) }
            guard c.count == 3, c.allSatisfy({ (0...255).contains($0) }) else { return nil }
            self.init(red: c[0] / 255, green: c[1] / 255, blue: c[2] / 255)
        case "hsl", "hsla":
            guard parts[1].hasSuffix("%"), parts[2].hasSuffix("%"), let h = number(parts[0]),
                  let s = number(parts[1]), let l = number(parts[2]),
                  (0...1).contains(s), (0...1).contains(l) else { return nil }
            let a = s * min(l, 1 - l)
            func channel(_ n: Double) -> Double {
                let k = (n + h / 30).truncatingRemainder(dividingBy: 12)
                return l - a * max(-1, min(k - 3, 9 - k, 1))
            }
            self.init(red: channel(0), green: channel(8), blue: channel(4))
        default:
            return nil
        }
    }
}

/// Tells code and commands from prose. Heuristic by nature: it needs either one
/// construct that only occurs in code, or two weaker hints.
enum CodeDetector {
    static func isCode(_ text: String, sourceBundleID: String?) -> Bool {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.count > 1 else { return false }
        if isCodeApp(sourceBundleID) { return !readsAsProse(text) }
        return looksLikeCode(text)
    }

    static func isCodeApp(_ bundleID: String?) -> Bool {
        guard let id = bundleID?.lowercased() else { return false }
        return ["com.apple.terminal", "iterm", "warp", "ghostty", "kitty", "alacritty", "com.apple.dt.xcode",
                "vscode", "jetbrains", "sublimetext", "dev.zed", "todesktop"].contains { id.contains($0) }
    }

    /// A sentence: several words, a capital first, closing punctuation last.
    private static func readsAsProse(_ text: String) -> Bool {
        guard let first = text.first, first.isUppercase, let last = text.last, ".!?".contains(last) else { return false }
        return text.split(whereSeparator: \.isWhitespace).count >= 5 && !looksLikeCode(text)
    }

    static func looksLikeCode(_ text: String) -> Bool {
        if certain.contains(where: { matches($0, text) }) { return true }
        if let c = text.first, c == "{" || c == "[", matches(#""[^"\n]+"\s*:\s*["\d\[{tfn-]"#, text) { return true } // JSON
        return hints.lazy.filter { matches($0, text) }.prefix(2).count == 2
    }

    private static func matches(_ regex: NSRegularExpression, _ text: String) -> Bool {
        regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil
    }

    private static func matches(_ pattern: String, _ text: String) -> Bool {
        text.range(of: pattern, options: .regularExpression) != nil
    }

    private static func compile(_ patterns: [String]) -> [NSRegularExpression] {
        patterns.map { try! NSRegularExpression(pattern: $0, options: .anchorsMatchLines) }
    }

    private static let certain = compile([
        #"\A#!/|^```"#,
        #"^\s*(export\s+)?(let|var|const)\s+[\w$]+\s*(:\s*[\w\[<]+.*)?="#,
        #"^\s*((public|private|internal|static|async|export|override|final)\s+)*(func|fn|function)\s+[\w$]*\s*[(<]"#,
        #"^\s*(async\s+)?def\s+\w+\s*\("#,
        #"^\s*((public|private|final|abstract|export|data)\s+)*(class|struct|enum|interface|protocol|extension|trait|impl)\s+\w+[^.\n]*[{:]\s*$"#,
        #"^\s*import\s+.+\s+from\s+['"]|^\s*from\s+[\w.]+\s+import\s+\w|^\s*#include\s*[<"]|^\s*import\s+[\w.*]+;"#,
        #"</[A-Za-z][\w-]*>|<[A-Za-z][\w-]*(\s+[\w-]+=("|')[^>]*)?/>|<!DOCTYPE|<\?xml"#,
        #"\bSELECT\b[\s\S]+\bFROM\b|\bINSERT INTO\b|\b(CREATE|ALTER|DROP) (TABLE|INDEX|VIEW|POLICY|FUNCTION)\b"#,
        #"\([^()\n]*\)\s*=>|=>\s*\{"#,
        // Shell: unmistakable tools…
        #"^\s*[$%]?\s*(sudo\s+\S+|git\s+(add|branch|checkout|cherry-pick|clone|commit|diff|fetch|init|log|merge|pull|push|rebase|remote|reset|restore|revert|show|stash|status|switch|tag|worktree)\b|(npm|pnpm|yarn|npx|bun|pip3?|brew|cargo|gem|apt|apt-get)\s+(i|install|add|run|exec|create|build|start|test|update|upgrade|init|remove|uninstall)\b|(docker|kubectl|xcodebuild|xcrun|codesign|terraform|psql|ssh|scp|rsync|chmod|chown)\s+\S+|curl\s+(-|http|['"]))"#,
        // …and everyday words that are only commands when given flags or paths.
        #"^\s*[$%]?\s*(cd|ls|cat|cp|mv|rm|mkdir|open|echo|grep|find|make|go|node|python3?|swift|kill|defaults|az|aws|gh|gcloud|tar|sed|awk|export|source|which|touch)\s+(\S+\s+)*(-{1,2}[A-Za-z][\w-]*|\.{0,2}/\S+|~/\S*|\w+=\S+)"#
    ])

    private static let hints = compile([
        #"[;{}]\s*$"#,
        #"\b[A-Za-z_$][\w$]*(\.[A-Za-z_$][\w$]*)*\([^)\n]*\)"#,
        #"==|!=|&&|\|\||\+=|-=|::|->|=>|<=|>="#,
        #"\b(return|if|else|for|while|switch|try|catch|throw|await|guard|self|this|null|nil|undefined|None|elif)\b[^.\n]*[({:;]"#,
        #"^\s*(//|/\*|\*/|<!--)"#,
        #"^\s*[\w.$-]+\s*[:=]\s*['"\d\[{][^\n]*[,;]?\s*$"#,
        #"^( {2,}|\t+)\S"#,
        #"\b[a-z]+[A-Z]\w*\b[^\n]*[=(.]|\b[a-z]+_[a-z_]+\b"#
    ])
}
