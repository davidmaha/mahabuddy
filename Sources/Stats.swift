import Foundation
import SwiftUI

/// Token / time counters aggregated from Claude Code transcripts (~/.claude/projects/**/*.jsonl).
/// Incremental: each file is read once from the last offset; results live in ~/.claude/buddy/stats.json.
struct Bucket: Codable {
    var inp = 0, out = 0, cr = 0, cw = 0, msgs = 0
    var secs = 0.0
    var total: Int { inp + out + cr + cw }
    mutating func add(_ o: Bucket, _ sign: Int = 1) {
        inp += sign * o.inp; out += sign * o.out; cr += sign * o.cr; cw += sign * o.cw
        msgs += sign * o.msgs; secs += Double(sign) * o.secs
    }
}
struct SessAgg: Codable { var b = Bucket(); var first = 0.0; var last = 0.0 }
struct FileSt: Codable {
    var offset = 0
    var lastTs = 0.0
    var lastId = ""
    var lastU = Bucket()
    var lastDay = ""
    var lastSess = ""
}
struct ArtifactRec: Codable {
    var url = "", path = "", sid = ""
    var versions = 0
    var last = 0.0
    var title: String { ((path as NSString).lastPathComponent as NSString).deletingPathExtension }
}
struct StatsData: Codable {
    var v: Int? = nil
    var artifacts: [String: ArtifactRec]? = nil
    var days: [String: Bucket] = [:]
    var sess: [String: SessAgg] = [:]
    var files: [String: FileSt] = [:]
}

final class StatsStore: ObservableObject {
    static let shared = StatsStore()
    @Published var data = StatsData()
    @Published var scanning = false
    private let url = URL(fileURLWithPath: NSHomeDirectory() + "/.claude/buddy/stats.json")
    private let queue = DispatchQueue(label: "mahabuddy.stats", qos: .utility)
    private var busy = false

    init() {
        if let d = try? Data(contentsOf: url), var s = try? JSONDecoder().decode(StatsData.self, from: d) {
            if (s.v ?? 1) < 2 { s = StatsData(); s.v = 2 }   // older file without artifacts: rescan from scratch
            data = s
        } else { data.v = 2 }
    }

    static func dayKey(_ d: Date) -> String {
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"; f.locale = Locale(identifier: "en_US_POSIX"); return f.string(from: d)
    }

    /// Sum of the last `days` days (nil = everything).
    func total(days: Int?) -> Bucket {
        var b = Bucket()
        let cal = Calendar.current
        let keys: Set<String>? = days.map { n in Set((0..<n).compactMap { cal.date(byAdding: .day, value: -$0, to: Date()) }.map(Self.dayKey)) }
        for (k, v) in data.days where keys == nil || keys!.contains(k) { b.add(v) }
        return b
    }

    func series(days: Int) -> [(Date, Bucket)] {
        let cal = Calendar.current
        return (0..<days).reversed().compactMap { n in
            guard let d = cal.date(byAdding: .day, value: -n, to: Date()) else { return nil }
            return (cal.startOfDay(for: d), data.days[Self.dayKey(d)] ?? Bucket())
        }
    }

    func scan() {
        guard !busy else { return }
        busy = true
        DispatchQueue.main.async { self.scanning = true }
        queue.async {
            var d = self.data
            self.run(&d)
            if let enc = try? JSONEncoder().encode(d) { try? enc.write(to: self.url, options: .atomic) }
            DispatchQueue.main.async { self.data = d; self.scanning = false; self.busy = false }
        }
    }

    // MARK: scanning (background)

    private func run(_ d: inout StatsData) {
        let root = URL(fileURLWithPath: NSHomeDirectory() + "/.claude/projects")
        guard let en = FileManager.default.enumerator(at: root, includingPropertiesForKeys: [.fileSizeKey], options: [.skipsHiddenFiles]) else { return }
        let iso = ISO8601DateFormatter(); iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let tsKey = Data("\"timestamp\":\"".utf8)
        let aKey = Data("\"type\":\"assistant\"".utf8), uKey = Data("\"type\":\"user\"".utf8)
        let dayF = DateFormatter(); dayF.dateFormat = "yyyy-MM-dd"; dayF.locale = Locale(identifier: "en_US_POSIX")

        for case let f as URL in en where f.pathExtension == "jsonl" {
            let path = f.path
            let size = (try? f.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            var st = d.files[path] ?? FileSt()
            if size < st.offset { st = FileSt() }
            if size == st.offset { d.files[path] = st; continue }
            guard let h = try? FileHandle(forReadingFrom: f) else { continue }
            defer { try? h.close() }
            try? h.seek(toOffset: UInt64(st.offset))
            var carry = Data()
            let fileSess = f.deletingPathExtension().lastPathComponent

            let artKey = Data("claude.ai/artifact/".utf8)
            let artRx = try? NSRegularExpression(pattern: "Published (.+?) at https://claude\\.ai/artifact/([A-Za-z0-9_-]+) \\(Version (\\d+)")
            func handle(_ line: Data) {
                let isA = line.range(of: aKey) != nil, isU = !isA && line.range(of: uKey) != nil
                guard isA || isU, let r = line.range(of: tsKey), line.count >= r.upperBound + 24,
                      let tsStr = String(data: line[r.upperBound..<(r.upperBound + 24)], encoding: .utf8), let ts = iso.date(from: tsStr)?.timeIntervalSince1970 else { return }
                let day = dayF.string(from: Date(timeIntervalSince1970: ts))
                if st.lastTs > 0, ts > st.lastTs, ts - st.lastTs <= 120 {
                    d.days[day, default: Bucket()].secs += ts - st.lastTs
                    d.sess[st.lastSess.isEmpty ? fileSess : st.lastSess, default: SessAgg()].b.secs += ts - st.lastTs
                }
                if ts > st.lastTs { st.lastTs = ts }
                if isU, line.range(of: artKey) != nil, let rx = artRx, let str = String(data: line, encoding: .utf8) {
                    let ns = str as NSString
                    for m in rx.matches(in: str, range: NSRange(location: 0, length: ns.length)) where m.numberOfRanges == 4 {
                        let id = ns.substring(with: m.range(at: 2))
                        var rec = d.artifacts?[id] ?? ArtifactRec()
                        rec.url = "https://claude.ai/artifact/" + id
                        rec.path = ns.substring(with: m.range(at: 1))
                        rec.versions = max(rec.versions, Int(ns.substring(with: m.range(at: 3))) ?? 1)
                        if ts >= rec.last { rec.last = ts; rec.sid = fileSess }
                        if d.artifacts == nil { d.artifacts = [:] }
                        d.artifacts?[id] = rec
                    }
                }
                guard isA, let o = try? JSONSerialization.jsonObject(with: line) as? [String: Any], (o["type"] as? String) == "assistant",
                      let msg = o["message"] as? [String: Any], let u = msg["usage"] as? [String: Any], (msg["model"] as? String) != "<synthetic>" else { return }
                func n(_ k: String) -> Int { (u[k] as? Int) ?? 0 }
                var nb = Bucket(); nb.inp = n("input_tokens"); nb.out = n("output_tokens"); nb.cr = n("cache_read_input_tokens"); nb.cw = n("cache_creation_input_tokens"); nb.msgs = 1
                let sid = (o["sessionId"] as? String) ?? fileSess
                let id = (msg["id"] as? String) ?? ""
                // streamed messages repeat the same id: replace the previous contribution
                if !id.isEmpty, id == st.lastId {
                    d.days[st.lastDay, default: Bucket()].add(st.lastU, -1)
                    d.sess[st.lastSess, default: SessAgg()].b.add(st.lastU, -1)
                }
                d.days[day, default: Bucket()].add(nb)
                var sa = d.sess[sid] ?? SessAgg()
                sa.b.add(nb)
                if sa.first == 0 || ts < sa.first { sa.first = ts }
                if ts > sa.last { sa.last = ts }
                d.sess[sid] = sa
                st.lastId = id; st.lastU = nb; st.lastDay = day; st.lastSess = sid
            }

            var pos = st.offset
            while true {
                guard let chunk = try? h.read(upToCount: 4 << 20), !chunk.isEmpty else { break }
                carry.append(chunk)
                guard let last = carry.lastIndex(of: 10) else { continue }
                let complete = carry[carry.startIndex...last]
                for line in complete.split(separator: 10, omittingEmptySubsequences: true) { handle(Data(line)) }
                pos += complete.count
                carry = Data(carry[(last + 1)...])
            }
            st.offset = pos
            d.files[path] = st
        }
    }
}

func compact(_ n: Int) -> String {
    let v = Double(n)
    if n >= 1_000_000_000 { return String(format: "%.1fB", v / 1e9) }
    if n >= 1_000_000 { return String(format: "%.1fM", v / 1e6) }
    if n >= 10_000 { return String(format: "%.0fk", v / 1e3) }
    if n >= 1_000 { return String(format: "%.1fk", v / 1e3) }
    return "\(n)"
}
func hoursText(_ secs: Double) -> String {
    let m = Int(secs / 60)
    return m >= 60 ? "\(m / 60)h \(m % 60)min" : "\(m)min"
}

extension StatsStore {
    func petName(_ id: String) -> String {
        let names = ["robot": "Maha", "slime": "Slime", "mochi": "Mochi", "ghosty": "Ghosty", "cacto": "Cacto", "pixel-bot": "Bolt"]
        return names[id] ?? id
    }
}
