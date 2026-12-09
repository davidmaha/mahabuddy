import Foundation

// MARK: - HTML helpers

func esc(_ s: String) -> String {
    var o = ""
    o.reserveCapacity(s.count)
    for c in s {
        switch c {
        case "&": o += "&amp;"
        case "<": o += "&lt;"
        case ">": o += "&gt;"
        case "\"": o += "&quot;"
        default: o.append(c)
        }
    }
    return o
}

let baseCSS = """
:root{color-scheme:light dark;--bg:#fff;--fg:#1f2328;--mut:#656d76;--bd:#d0d7de;--code:#f6f8fa;--link:#0969da;--c:#6e7781;--s:#0a3069;--k:#0550ae;--n:#0550ae;--kw:#cf222e;--f:#8250df;--t:#953800;--zebra:#f6f8fa}
@media (prefers-color-scheme:dark){:root{--bg:#252528;--fg:#e6edf3;--mut:#9198a1;--bd:#3d444d;--code:#1b1b1d;--link:#58a6ff;--c:#8b949e;--s:#a5d6ff;--k:#79c0ff;--n:#79c0ff;--kw:#ff7b72;--f:#d2a8ff;--t:#ffa657;--zebra:#2b2b2e}}
*{box-sizing:border-box}
html,body{margin:0;background:var(--bg);color:var(--fg);font:14px/1.6 -apple-system,BlinkMacSystemFont,"Helvetica Neue",sans-serif}
body{padding:24px 32px 48px}
a{color:var(--link);text-decoration:none}a:hover{text-decoration:underline}
.md{max-width:900px;margin:0 auto}
.md h1,.md h2{border-bottom:1px solid var(--bd);padding-bottom:.3em}
.md h1{font-size:1.9em}.md h2{font-size:1.45em}.md h3{font-size:1.2em}
.md h1,.md h2,.md h3,.md h4{margin:1.4em 0 .6em;line-height:1.25}
.md img{max-width:100%}
.md blockquote{margin:1em 0;padding:0 1em;color:var(--mut);border-left:.25em solid var(--bd)}
.md code{font:12.5px ui-monospace,SFMono-Regular,Menlo,monospace;background:var(--code);padding:.15em .4em;border-radius:5px}
.md pre{background:var(--code);padding:14px 16px;border-radius:8px;overflow:auto;line-height:1.5}
.md pre code{background:none;padding:0;white-space:pre}
.md table{border-collapse:collapse;margin:1em 0}
.md th,.md td{border:1px solid var(--bd);padding:6px 12px}
.md th{background:var(--code)}
.md hr{border:0;border-top:1px solid var(--bd);margin:1.5em 0}
.md ul,.md ol{padding-left:1.6em}.md li{margin:.2em 0}
.md li.task{list-style:none;margin-left:-1.4em}
.code{font:12.5px/1.55 ui-monospace,SFMono-Regular,Menlo,monospace;padding:0;margin:-24px -32px}
.l{display:flex;min-height:1.55em}
.l:hover{background:var(--zebra)}
.n{flex:0 0 4.2em;text-align:right;padding-right:1.2em;color:var(--mut);user-select:none}
.x{white-space:pre;flex:1}
.c{color:var(--c);font-style:italic}.s{color:var(--s)}.k{color:var(--k)}.nu{color:var(--n)}.kw{color:var(--kw)}.f{color:var(--f)}.t{color:var(--t)}
.csv{margin:-24px -32px}
.csv table{border-collapse:collapse;font-size:12.5px;width:100%}
.csv th{position:sticky;top:0;background:var(--code);text-align:left;border-bottom:1px solid var(--bd);padding:6px 12px;white-space:nowrap}
.csv td{padding:5px 12px;border-bottom:1px solid var(--bd);white-space:nowrap;max-width:420px;overflow:hidden;text-overflow:ellipsis}
.csv tr:nth-child(even) td{background:var(--zebra)}
.csv .i{color:var(--mut);text-align:right;user-select:none}
.img{display:flex;align-items:center;justify-content:center;min-height:90vh;margin:-24px -32px}
.img img{max-width:96%;max-height:94vh;box-shadow:0 2px 20px rgba(0,0,0,.25);border-radius:6px;background:repeating-conic-gradient(#80808022 0 25%,transparent 0 50%) 50%/16px 16px}
.note{color:var(--mut);font-size:12px;padding:10px 20px}
"""

func wrapPage(_ body: String) -> String {
    "<!doctype html><html><head><meta charset=\"utf-8\"><style>\(baseCSS)</style></head><body>\(body)</body></html>"
}

// MARK: - Destaque de sintaxe (genérico)

let keywordSet: Set<String> = {
    let words = """
    if else elif for while do return import from class def function const let var func struct enum switch case default break continue try catch except finally throw throws raise async await public private protected static final void int long float double string bool boolean char true false null nil none None True False self this super new in is not and or as with lambda yield interface extends implements package use mod pub fn impl trait match type typealias export module require include define namespace using where select join insert into update delete create table alter drop values set order by group having limit union primary key foreign references index begin end then guard defer inout some any actor extension protocol init deinit override open internal fileprivate operator subscript mutating weak unowned lazy get willSet didSet rethrows typeof instanceof of readonly declare abstract constructor unsafe loop mut ref move dyn crate echo fi done esac elif local
    SELECT FROM WHERE JOIN INSERT INTO UPDATE DELETE CREATE TABLE ALTER DROP VALUES SET ORDER BY GROUP HAVING LIMIT UNION AND OR NOT NULL PRIMARY KEY FOREIGN REFERENCES INDEX BEGIN END THEN CASE WHEN ELSE LEFT RIGHT INNER OUTER ON AS IN IS DISTINCT
    """
    return Set(words.split(whereSeparator: { $0 == " " || $0 == "\n" }).map(String.init))
}()

struct LangSpec {
    var line: [String]
    var block: (String, String)?
    var singleQuote: Bool
}

func langSpec(_ ext: String) -> LangSpec {
    switch ext {
    case "py", "rb", "sh", "bash", "zsh", "yml", "yaml", "toml", "conf", "ini", "env", "r", "pl", "ps1", "dockerfile", "makefile", "mk", "gitignore", "gitattributes", "txt", "cfg", "properties":
        return LangSpec(line: ["#"], block: nil, singleQuote: ext != "txt")
    case "sql", "lua", "hs":
        return LangSpec(line: ["--"], block: ("/*", "*/"), singleQuote: true)
    case "json", "jsonc", "csv", "tsv", "log":
        return LangSpec(line: [], block: nil, singleQuote: false)
    case "css", "scss", "less":
        return LangSpec(line: ["//"], block: ("/*", "*/"), singleQuote: true)
    default:
        return LangSpec(line: ["//"], block: ("/*", "*/"), singleQuote: true)
    }
}

/// Divide texto em linhas de HTML, mantendo spans fechados por linha.
struct LineBuilder {
    var lines: [String] = []
    var cur = ""
    mutating func emit(_ text: String, _ cls: String?) {
        let parts = text.split(separator: "\n", omittingEmptySubsequences: false)
        for (idx, p) in parts.enumerated() {
            if idx > 0 { lines.append(cur); cur = "" }
            if p.isEmpty { continue }
            let e = esc(String(p))
            if let cls { cur += "<span class=\"\(cls)\">\(e)</span>" } else { cur += e }
        }
    }
    mutating func finish() -> [String] { lines.append(cur); return lines }
}

func highlightMarkup(_ code: String) -> [String] {
    let ch = Array(code)
    let n = ch.count
    var b = LineBuilder()
    var plain = ""
    var i = 0
    while i < n {
        if ch[i] == "<" {
            if !plain.isEmpty { b.emit(plain, nil); plain = "" }
            if i + 3 < n, ch[i + 1] == "!", ch[i + 2] == "-", ch[i + 3] == "-" {
                var j = i + 4
                while j + 2 < n && !(ch[j] == "-" && ch[j + 1] == "-" && ch[j + 2] == ">") { j += 1 }
                j = min(n, j + 3)
                b.emit(String(ch[i..<j]), "c")
                i = j
                continue
            }
            var j = i + 1
            var quote: Character? = nil
            while j < n {
                let d = ch[j]
                if let q = quote { if d == q { quote = nil } }
                else if d == "\"" || d == "'" { quote = d }
                else if d == ">" { break }
                j += 1
            }
            j = min(n, j + 1)
            let tag = Array(ch[i..<j])
            var k = 0
            var tp = ""
            func flushTP() { if !tp.isEmpty { b.emit(tp, nil); tp = "" } }
            // "<" e "/" iniciais
            while k < tag.count, tag[k] == "<" || tag[k] == "/" || tag[k] == "!" || tag[k] == "?" { tp.append(tag[k]); k += 1 }
            flushTP()
            var name = ""
            while k < tag.count, !(tag[k].isWhitespace || tag[k] == ">" || tag[k] == "/") { name.append(tag[k]); k += 1 }
            if !name.isEmpty { b.emit(name, "kw") }
            while k < tag.count {
                let d = tag[k]
                if d == "\"" || d == "'" {
                    var e = k + 1
                    while e < tag.count && tag[e] != d { e += 1 }
                    e = min(tag.count, e + 1)
                    flushTP()
                    b.emit(String(tag[k..<e]), "s")
                    k = e
                } else if d.isLetter || d == "_" || d == ":" || d == "@" || d == "-" {
                    var e = k
                    while e < tag.count, tag[e].isLetter || tag[e].isNumber || tag[e] == "_" || tag[e] == ":" || tag[e] == "-" || tag[e] == "@" || tag[e] == "." { e += 1 }
                    flushTP()
                    b.emit(String(tag[k..<e]), "t")
                    k = e
                } else {
                    tp.append(d); k += 1
                }
            }
            flushTP()
            i = j
            continue
        }
        plain.append(ch[i])
        i += 1
    }
    if !plain.isEmpty { b.emit(plain, nil) }
    return b.finish()
}

func highlightLines(_ code: String, ext: String) -> [String] {
    if ["html", "htm", "xml", "svg", "vue", "xhtml", "plist"].contains(ext) { return highlightMarkup(code) }
    let spec = langSpec(ext)
    let ch = Array(code)
    let n = ch.count
    var b = LineBuilder()
    var plain = ""
    func flush() { if !plain.isEmpty { b.emit(plain, nil); plain = "" } }
    func starts(_ s: String, at k: Int) -> Bool {
        let a = Array(s)
        if k + a.count > n { return false }
        for j in 0..<a.count where ch[k + j] != a[j] { return false }
        return true
    }
    let jsonLike = ["json", "jsonc", "yml", "yaml"].contains(ext)
    var i = 0
    while i < n {
        let c = ch[i]
        if let bl = spec.block, starts(bl.0, at: i) {
            flush()
            var j = i + bl.0.count
            while j < n && !starts(bl.1, at: j) { j += 1 }
            j = min(n, j + bl.1.count)
            b.emit(String(ch[i..<j]), "c")
            i = j
            continue
        }
        if spec.line.contains(where: { starts($0, at: i) }) {
            flush()
            var j = i
            while j < n && ch[j] != "\n" { j += 1 }
            b.emit(String(ch[i..<j]), "c")
            i = j
            continue
        }
        if c == "\"" || c == "`" || (c == "'" && spec.singleQuote) {
            flush()
            var j = i + 1
            let triple = String(repeating: String(c), count: 3)
            if ext == "py" && c != "`" && starts(triple, at: i) {
                j = i + 3
                while j < n && !starts(triple, at: j) { j += 1 }
                j = min(n, j + 3)
            } else {
                while j < n {
                    let d = ch[j]
                    if d == "\\" { j += 2; continue }
                    if d == c { j += 1; break }
                    if d == "\n" && c != "`" { break }
                    j += 1
                }
                j = min(j, n)
            }
            var k = j
            while k < n && ch[k] == " " { k += 1 }
            let isKey = jsonLike && k < n && ch[k] == ":"
            b.emit(String(ch[i..<j]), isKey ? "k" : "s")
            i = j
            continue
        }
        if c.isNumber && (i == 0 || !(ch[i - 1].isLetter || ch[i - 1] == "_")) {
            flush()
            var j = i
            while j < n, ch[j].isLetter || ch[j].isNumber || ch[j] == "." || ch[j] == "_" { j += 1 }
            b.emit(String(ch[i..<j]), "nu")
            i = j
            continue
        }
        if c.isLetter || c == "_" || c == "$" {
            var j = i
            while j < n, ch[j].isLetter || ch[j].isNumber || ch[j] == "_" || ch[j] == "$" { j += 1 }
            let word = String(ch[i..<j])
            var cls: String? = nil
            if keywordSet.contains(word) { cls = "kw" }
            else {
                var k = j
                while k < n && ch[k] == " " { k += 1 }
                if k < n && ch[k] == "(" { cls = "f" }
                else if let f = word.first, f.isUppercase, word.count > 1 { cls = "t" }
            }
            if let cls { flush(); b.emit(word, cls) } else { plain += word }
            i = j
            continue
        }
        plain.append(c)
        i += 1
    }
    flush()
    return b.finish()
}

func codeView(_ code: String, ext: String, note: String? = nil) -> String {
    let lines = highlightLines(code, ext: ext)
    var h = "<div class=\"code\">"
    for (i, l) in lines.enumerated() { h += "<div class=\"l\"><span class=\"n\">\(i + 1)</span><span class=\"x\">\(l.isEmpty ? " " : l)</span></div>" }
    h += "</div>"
    if let note { h += "<div class=\"note\">\(esc(note))</div>" }
    return wrapPage(h)
}

// MARK: - Markdown

func rxSub(_ s: String, _ pattern: String, options: NSRegularExpression.Options = [], _ f: ([String]) -> String) -> String {
    guard let re = try? NSRegularExpression(pattern: pattern, options: options) else { return s }
    let ns = s as NSString
    var out = ""
    var last = 0
    for m in re.matches(in: s, range: NSRange(location: 0, length: ns.length)) {
        out += ns.substring(with: NSRange(location: last, length: m.range.location - last))
        var g: [String] = []
        for k in 0..<m.numberOfRanges {
            let r = m.range(at: k)
            g.append(r.location == NSNotFound ? "" : ns.substring(with: r))
        }
        out += f(g)
        last = m.range.location + m.range.length
    }
    out += ns.substring(from: last)
    return out
}

func resolveURL(_ u: String, base: URL) -> String {
    let raw = u.replacingOccurrences(of: "&amp;", with: "&")
    if raw.hasPrefix("http://") || raw.hasPrefix("https://") || raw.hasPrefix("mailto:") || raw.hasPrefix("#") || raw.hasPrefix("data:") { return u }
    let decoded = raw.removingPercentEncoding ?? raw
    let url = decoded.hasPrefix("/") ? URL(fileURLWithPath: decoded) : URL(fileURLWithPath: decoded, relativeTo: base).standardized
    return esc(url.absoluteString)
}

func inlineMD(_ text: String, base: URL) -> String {
    var s = esc(text)
    var codes: [String] = []
    s = rxSub(s, "`([^`]+)`") { g in codes.append(g[1]); return "\u{1}\(codes.count - 1)\u{1}" }
    s = rxSub(s, "!\\[([^\\]]*)\\]\\(([^)\\s]+)(?:\\s+&quot;[^&]*&quot;)?\\)") { g in "<img src=\"\(resolveURL(g[2], base: base))\" alt=\"\(g[1])\">" }
    s = rxSub(s, "\\[([^\\]]+)\\]\\(([^)\\s]+)(?:\\s+&quot;[^&]*&quot;)?\\)") { g in "<a href=\"\(resolveURL(g[2], base: base))\">\(g[1])</a>" }
    s = rxSub(s, "\\*\\*(.+?)\\*\\*") { g in "<strong>\(g[1])</strong>" }
    s = rxSub(s, "__(.+?)__") { g in "<strong>\(g[1])</strong>" }
    s = rxSub(s, "(?<![\\w*])\\*(?!\\s)(.+?)(?<!\\s)\\*(?![\\w*])") { g in "<em>\(g[1])</em>" }
    s = rxSub(s, "(?<![\\w])_(?!\\s)(.+?)(?<!\\s)_(?![\\w])") { g in "<em>\(g[1])</em>" }
    s = rxSub(s, "~~(.+?)~~") { g in "<del>\(g[1])</del>" }
    s = rxSub(s, "(?<![\"=>/\\w])(https?://[^\\s<]+)") { g in "<a href=\"\(g[1])\">\(g[1])</a>" }
    s = rxSub(s, "\u{1}(\\d+)\u{1}") { g in "<code>\(codes[Int(g[1]) ?? 0])</code>" }
    return s
}

func splitRow(_ line: String) -> [String] {
    var t = line.trimmingCharacters(in: .whitespaces)
    if t.hasPrefix("|") { t.removeFirst() }
    if t.hasSuffix("|") { t.removeLast() }
    return t.components(separatedBy: "|").map { $0.trimmingCharacters(in: .whitespaces) }
}

func isTableSeparator(_ line: String) -> Bool {
    let t = line.trimmingCharacters(in: .whitespaces)
    guard t.contains("-"), t.contains("|") || t.hasPrefix(":") else { return false }
    return t.range(of: "^\\|?\\s*:?-{1,}:?\\s*(\\|\\s*:?-{1,}:?\\s*)*\\|?$", options: .regularExpression) != nil
}

func markdownBody(_ md: String, base: URL) -> String {
    let lines = md.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")
    var html = ""
    var i = 0
    var stack: [(indent: Int, tag: String)] = []
    func closeLists(downTo indent: Int = -1) {
        while let top = stack.last, top.indent > indent { html += "</li></\(top.tag)>"; stack.removeLast() }
    }
    func listMatch(_ l: String) -> (indent: Int, ordered: Bool, text: String)? {
        guard let re = try? NSRegularExpression(pattern: "^(\\s*)([-*+]|\\d+[.)])\\s+(.*)$") else { return nil }
        let ns = l as NSString
        guard let m = re.firstMatch(in: l, range: NSRange(location: 0, length: ns.length)) else { return nil }
        let ind = ns.substring(with: m.range(at: 1)).replacingOccurrences(of: "\t", with: "    ").count
        let marker = ns.substring(with: m.range(at: 2))
        return (ind, marker.first!.isNumber, ns.substring(with: m.range(at: 3)))
    }
    // front matter
    if lines.first == "---", let end = lines.dropFirst().firstIndex(of: "---") {
        let fm = lines[1..<end].joined(separator: "\n")
        html += "<pre><code>\(highlightLines(fm, ext: "yml").joined(separator: "\n"))</code></pre>"
        i = end + 1
    }
    while i < lines.count {
        let line = lines[i]
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        if trimmed.isEmpty {
            // dentro de lista, só fecha se o próximo conteúdo não pertencer a ela
            var k = i + 1
            while k < lines.count && lines[k].trimmingCharacters(in: .whitespaces).isEmpty { k += 1 }
            if !stack.isEmpty, k < lines.count, listMatch(lines[k]) != nil || lines[k].hasPrefix("  ") { i += 1; continue }
            closeLists()
            i += 1
            continue
        }
        // cercas de código
        if trimmed.hasPrefix("```") || trimmed.hasPrefix("~~~") {
            closeLists()
            let fence = String(trimmed.prefix(3))
            let lang = trimmed.dropFirst(3).trimmingCharacters(in: .whitespaces).lowercased()
            var code: [String] = []
            i += 1
            while i < lines.count && !lines[i].trimmingCharacters(in: .whitespaces).hasPrefix(fence) { code.append(lines[i]); i += 1 }
            i += 1
            let ext = ["js": "js", "javascript": "js", "typescript": "ts", "python": "py", "bash": "sh", "shell": "sh", "yaml": "yml"][lang] ?? lang
            html += "<pre><code>\(highlightLines(code.joined(separator: "\n"), ext: ext).joined(separator: "\n"))</code></pre>"
            continue
        }
        if let m = trimmed.range(of: "^(#{1,6})\\s+", options: .regularExpression) {
            closeLists()
            let level = trimmed.distance(from: m.lowerBound, to: m.upperBound) - 1
            var content = String(trimmed[m.upperBound...])
            content = content.replacingOccurrences(of: "\\s+#+$", with: "", options: .regularExpression)
            html += "<h\(level)>\(inlineMD(content, base: base))</h\(level)>"
            i += 1
            continue
        }
        if trimmed.range(of: "^([-*_])(\\s*\\1){2,}$", options: .regularExpression) != nil {
            closeLists(); html += "<hr>"; i += 1; continue
        }
        if trimmed.hasPrefix(">") {
            closeLists()
            var q: [String] = []
            while i < lines.count, lines[i].trimmingCharacters(in: .whitespaces).hasPrefix(">") {
                var l = lines[i].trimmingCharacters(in: .whitespaces)
                l.removeFirst()
                if l.hasPrefix(" ") { l.removeFirst() }
                q.append(l)
                i += 1
            }
            html += "<blockquote>\(markdownBody(q.joined(separator: "\n"), base: base))</blockquote>"
            continue
        }
        if trimmed.contains("|"), i + 1 < lines.count, isTableSeparator(lines[i + 1]) {
            closeLists()
            let head = splitRow(line)
            let aligns = splitRow(lines[i + 1]).map { c -> String in
                if c.hasPrefix(":") && c.hasSuffix(":") { return "center" }
                if c.hasSuffix(":") { return "right" }
                return "left"
            }
            html += "<table><thead><tr>" + head.enumerated().map { "<th style=\"text-align:\(aligns[min($0.offset, aligns.count - 1)])\">\(inlineMD($0.element, base: base))</th>" }.joined() + "</tr></thead><tbody>"
            i += 2
            while i < lines.count, lines[i].contains("|"), !lines[i].trimmingCharacters(in: .whitespaces).isEmpty {
                let cells = splitRow(lines[i])
                html += "<tr>" + cells.enumerated().map { "<td style=\"text-align:\(aligns[min($0.offset, aligns.count - 1)])\">\(inlineMD($0.element, base: base))</td>" }.joined() + "</tr>"
                i += 1
            }
            html += "</tbody></table>"
            continue
        }
        if let lm = listMatch(line) {
            let tag = lm.ordered ? "ol" : "ul"
            if let top = stack.last, lm.indent > top.indent { html += "<\(tag)>"; stack.append((lm.indent, tag)) }
            else if stack.isEmpty { html += "<\(tag)>"; stack.append((lm.indent, tag)) }
            else {
                closeLists(downTo: lm.indent)
                if stack.isEmpty || stack.last!.indent < lm.indent { html += "<\(tag)>"; stack.append((lm.indent, tag)) }
                else { html += "</li>" }
            }
            var text = lm.text
            var cls = ""
            if text.hasPrefix("[ ] ") { text = "<input type=\"checkbox\" disabled> " + inlineMD(String(text.dropFirst(4)), base: base); cls = " class=\"task\"" }
            else if text.lowercased().hasPrefix("[x] ") { text = "<input type=\"checkbox\" checked disabled> " + inlineMD(String(text.dropFirst(4)), base: base); cls = " class=\"task\"" }
            else { text = inlineMD(text, base: base) }
            html += "<li\(cls)>\(text)"
            i += 1
            continue
        }
        if !stack.isEmpty && line.hasPrefix(" ") {
            html += " " + inlineMD(trimmed, base: base)
            i += 1
            continue
        }
        // parágrafo
        closeLists()
        var para: [String] = [trimmed]
        i += 1
        while i < lines.count {
            let t = lines[i].trimmingCharacters(in: .whitespaces)
            if t.isEmpty || t.hasPrefix("#") || t.hasPrefix("```") || t.hasPrefix(">") || listMatch(lines[i]) != nil || (t.contains("|") && i + 1 < lines.count && isTableSeparator(lines[i + 1])) { break }
            para.append(t)
            i += 1
        }
        html += "<p>\(inlineMD(para.joined(separator: "\n"), base: base))</p>"
    }
    closeLists()
    return html
}

func markdownPage(_ md: String, base: URL) -> String {
    wrapPage("<div class=\"md\">\(markdownBody(md, base: base))</div>")
}

// MARK: - CSV

func parseCSV(_ text: String, limit: Int) -> [[String]] {
    let first = text.split(separator: "\n", maxSplits: 1, omittingEmptySubsequences: false).first.map(String.init) ?? ""
    let counts: [(Character, Int)] = [(",", first.filter { $0 == "," }.count), (";", first.filter { $0 == ";" }.count), ("\t", first.filter { $0 == "\t" }.count)]
    let sep = counts.max { $0.1 < $1.1 }?.0 ?? ","
    var rows: [[String]] = []
    var row: [String] = []
    var cell = ""
    var quoted = false
    let ch = Array(text)
    var i = 0
    while i < ch.count && rows.count < limit {
        let c = ch[i]
        if quoted {
            if c == "\"" && i + 1 < ch.count && ch[i + 1] == "\"" { cell.append("\""); i += 1 }
            else if c == "\"" { quoted = false }
            else { cell.append(c) }
        } else if c == "\"" { quoted = true }
        else if c == sep { row.append(cell); cell = "" }
        else if c == "\n" || c == "\r\n" { row.append(cell); rows.append(row); row = []; cell = "" }
        else if c == "\r" { }
        else { cell.append(c) }
        i += 1
    }
    if !cell.isEmpty || !row.isEmpty { row.append(cell); rows.append(row) }
    return rows
}

func csvPage(_ text: String) -> String {
    let rows = parseCSV(text, limit: 3000)
    guard let head = rows.first else { return wrapPage("<div class=\"note\">" + tr("Arquivo vazio.") + "</div>") }
    var h = "<div class=\"csv\"><table><thead><tr><th class=\"i\">#</th>" + head.map { "<th>\(esc($0))</th>" }.joined() + "</tr></thead><tbody>"
    for (i, r) in rows.dropFirst().enumerated() {
        h += "<tr><td class=\"i\">\(i + 1)</td>" + r.map { "<td title=\"\(esc($0))\">\(esc($0))</td>" }.joined() + "</tr>"
    }
    h += "</tbody></table></div>"
    if rows.count >= 3000 { h += "<div class=\"note\">" + tr("Mostrando as primeiras 3000 linhas.") + "</div>" }
    return wrapPage(h)
}

// MARK: - Prévia

enum Preview {
    case none
    case message(String)
    case web(file: URL, readAccess: URL, js: Bool)
    case ql(URL)
}

let imageExts: Set<String> = ["png", "jpg", "jpeg", "gif", "webp", "bmp", "svg", "ico", "tiff", "tif", "heic"]
let quickLookExts: Set<String> = ["pdf", "docx", "doc", "xlsx", "xls", "pptx", "ppt", "key", "pages", "numbers", "mp4", "mov", "m4v", "mp3", "wav", "m4a", "zip", "rtf", "usdz", "epub"]

func writeTempHTML(_ html: String) -> URL? {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("ClaudeExplorer")
    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    for f in (try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? [] { try? FileManager.default.removeItem(at: dir.appendingPathComponent(f)) }
    let url = dir.appendingPathComponent("p-\(UUID().uuidString).html")
    do { try html.write(to: url, atomically: true, encoding: .utf8); return url } catch { return nil }
}

/// Devolve a prévia e se existe alternância Visual/Código para esse tipo.
func makePreview(_ url: URL, showSource: Bool, runScripts: Bool = false) -> (Preview, Bool) {
    let ext = url.pathExtension.lowercased()
    let name = url.lastPathComponent.lowercased()
    let base = url.deletingLastPathComponent()
    let root = URL(fileURLWithPath: "/")

    if imageExts.contains(ext) {
        let h = wrapPage("<div class=\"img\"><img src=\"\(esc(url.absoluteString))\"></div>")
        if let f = writeTempHTML(h) { return (.web(file: f, readAccess: root, js: false), false) }
    }
    if quickLookExts.contains(ext) { return (.ql(url), false) }

    let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
    guard let fh = FileHandle(forReadingAtPath: url.path) else { return (.message(tr("Não consegui ler este arquivo.")), false) }
    let head = fh.readData(ofLength: 4096)
    if head.contains(0) {
        try? fh.close()
        return (.ql(url), false)
    }
    let maxRead = 2_000_000
    fh.seek(toFileOffset: 0)
    let data = fh.readData(ofLength: maxRead)
    try? fh.close()
    guard let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) else { return (.ql(url), false) }
    let cut = size > maxRead
    let note = cut ? tr("Arquivo grande: mostrando os primeiros 2 MB.") : nil

    func source(_ t: String, _ e: String) -> Preview {
        let big = t.count > 400_000
        let html = big ? wrapPage("<div class=\"code\"><pre class=\"x\" style=\"padding:16px;white-space:pre\">\(esc(t))</pre></div>" + (note.map { "<div class=\"note\">\(esc($0))</div>" } ?? "")) : codeView(t, ext: e, note: note)
        if let f = writeTempHTML(html) { return .web(file: f, readAccess: root, js: false) }
        return .message(tr("Não consegui montar a prévia."))
    }

    switch ext {
    case "md", "markdown", "mdx":
        if showSource { return (source(text, "md"), true) }
        if let f = writeTempHTML(markdownPage(text, base: base)) { return (.web(file: f, readAccess: root, js: false), true) }
    case "html", "htm", "xhtml":
        if showSource { return (source(text, "html"), true) }
        return (.web(file: url, readAccess: base, js: runScripts), true)
    case "csv", "tsv":
        if showSource { return (source(text, "csv"), true) }
        if let f = writeTempHTML(csvPage(text)) { return (.web(file: f, readAccess: root, js: false), true) }
    case "json", "jsonc", "geojson":
        if !showSource, let d = text.data(using: .utf8), let obj = try? JSONSerialization.jsonObject(with: d),
           let pretty = try? JSONSerialization.data(withJSONObject: obj, options: [.prettyPrinted, .withoutEscapingSlashes]),
           let s = String(data: pretty, encoding: .utf8) {
            return (source(s, "json"), true)
        }
        return (source(text, "json"), true)
    default:
        _ = name
        return (source(text, ext), false)
    }
    return (source(text, ext), false)
}
