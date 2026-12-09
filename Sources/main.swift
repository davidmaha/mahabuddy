import SwiftUI
import AppKit
import Combine
import Carbon.HIToolbox
import WebKit
import UserNotifications
import ApplicationServices

/// Notificação do macOS; só quando o cartão não está à vista (ou force).
func notifyUser(_ title: String, _ body: String, force: Bool) {
    guard let d = NSApp.delegate as? AppDelegate, d.model.notify else { return }
    if !force && d.panel.isVisible && d.model.expanded && d.panel.isKeyWindow { return }
    let c = UNMutableNotificationContent()
    c.title = title; c.body = body; c.sound = .default
    UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: UUID().uuidString, content: c, trigger: nil))
}

func blog(_ m: String) {
    let f = NSHomeDirectory() + "/.claude/buddy/buddy.log"
    let line = "\(Date()) \(m)\n"
    if let h = FileHandle(forWritingAtPath: f) { h.seekToEndOfFile(); h.write(line.data(using: .utf8)!); try? h.close() }
    else { try? line.write(toFile: f, atomically: true, encoding: .utf8) }
}

// MARK: - Tipos

struct Chat: Identifiable, Codable, Equatable {
    var id: String            // cliSessionId ("" = chat novo, ainda sem sessão)
    var title: String
    var cwd: String
    var model: String
    var lastFocused: Double   // ms
    var cost: Double?
}

struct LiveSession: Identifiable, Equatable {
    var id: String
    var mood: String
    var text: String
    var ts: Double
    var cwd: String
    var title: String
}

// MARK: markdown

enum MDBlock: Identifiable {
    case code(String, String), heading(Int, String), item(String, String, Int), quote(String), para(String), table([[String]]), rule
    var id: String { UUID().uuidString }
}

func parseMarkdown(_ src: String) -> [MDBlock] {
    var out: [MDBlock] = []
    let lines = src.components(separatedBy: "\n")
    var i = 0
    var para: [String] = []
    func flush() { if !para.isEmpty { out.append(.para(para.joined(separator: "\n"))); para = [] } }
    while i < lines.count {
        let l = lines[i]
        let t = l.trimmingCharacters(in: .whitespaces)
        if t.hasPrefix("```") {
            flush()
            let lang = String(t.dropFirst(3)).trimmingCharacters(in: .whitespaces)
            var body: [String] = []
            i += 1
            while i < lines.count, !lines[i].trimmingCharacters(in: .whitespaces).hasPrefix("```") { body.append(lines[i]); i += 1 }
            out.append(.code(lang, body.joined(separator: "\n")))
        } else if t.isEmpty { flush()
        } else if t.hasPrefix("#") , let r = t.firstIndex(where: { $0 != "#" }), t[r] == " ", t.distance(from: t.startIndex, to: r) <= 6 {
            flush(); out.append(.heading(t.distance(from: t.startIndex, to: r), String(t[t.index(after: r)...])))
        } else if t == "---" || t == "***" { flush(); out.append(.rule)
        } else if t.hasPrefix(">") { flush(); out.append(.quote(String(t.dropFirst()).trimmingCharacters(in: .whitespaces)))
        } else if t.hasPrefix("|") {
            flush()
            var rows: [[String]] = []
            while i < lines.count, lines[i].trimmingCharacters(in: .whitespaces).hasPrefix("|") {
                let cells = lines[i].trimmingCharacters(in: .whitespaces).split(separator: "|", omittingEmptySubsequences: false).dropFirst().dropLast()
                    .map { $0.trimmingCharacters(in: .whitespaces) }
                if !cells.allSatisfy({ $0.allSatisfy { "-: ".contains($0) } && !$0.isEmpty }) { rows.append(cells) }
                i += 1
            }
            i -= 1
            out.append(.table(rows))
        } else if let m = t.range(of: #"^([-*+]|\d+[.)])\s+"#, options: .regularExpression) {
            flush()
            let marker = String(t[m]).trimmingCharacters(in: .whitespaces)
            let indent = (l.prefix { $0 == " " }.count) / 2
            out.append(.item(["-", "*", "+"].contains(marker) ? "•" : marker, String(t[m.upperBound...]), indent))
        } else { para.append(l) }
        i += 1
    }
    flush()
    return out
}

func inlineText(_ s: String, size: CGFloat = 12, bold: Bool = false) -> Text {
    var a = (try? AttributedString(markdown: s, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(s)
    var codeRanges: [Range<AttributedString.Index>] = []
    for r in a.runs { if r.inlinePresentationIntent?.contains(.code) == true { codeRanges.append(r.range) } }
    for r in codeRanges {
        a[r].font = .system(size: size - 1, design: .monospaced)
        a[r].foregroundColor = T.codeText
        a[r].backgroundColor = T.code
    }
    return Text(a).font(.system(size: size, weight: bold ? .semibold : .regular))
}

struct CodeBlock: View {
    let lang: String
    let code: String
    @State private var copied = false
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(lang.isEmpty ? tr("código") : lang).font(.system(size: 10, weight: .medium)).foregroundStyle(.secondary)
                Spacer()
                Button(copied ? tr("Copiado") : tr("Copiar")) {
                    NSPasteboard.general.clearContents(); NSPasteboard.general.setString(code, forType: .string)
                    copied = true; DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { copied = false }
                }.buttonStyle(.plain).font(.system(size: 10)).foregroundStyle(.secondary)
            }.padding(.horizontal, 8).padding(.vertical, 4).background(T.surface)
            ScrollView(.horizontal, showsIndicators: false) {
                Text(code).font(.system(size: 11, design: .monospaced)).textSelection(.enabled)
                    .padding(8).fixedSize(horizontal: true, vertical: false)
            }
        }
        .background(T.code, in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(T.line))
    }
}

struct MarkdownView: View {
    let text: String
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(parseMarkdown(text)) { b in
                switch b {
                case .code(let lang, let c): CodeBlock(lang: lang, code: c)
                case .heading(let n, let t): inlineText(t, size: n <= 1 ? 15 : (n == 2 ? 14 : 13), bold: true).padding(.top, 2)
                case .item(let mk, let t, let ind):
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(mk).font(.system(size: 12)).foregroundStyle(.secondary)
                        inlineText(t)
                    }.padding(.leading, CGFloat(ind) * 14 + 4)
                case .quote(let t):
                    HStack(spacing: 6) {
                        Rectangle().fill(Color.accentColor.opacity(0.6)).frame(width: 2)
                        inlineText(t).foregroundStyle(.secondary)
                    }
                case .para(let t): inlineText(t)
                case .rule: Divider()
                case .table(let rows):
                    ScrollView(.horizontal, showsIndicators: false) {
                        Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 4) {
                            ForEach(Array(rows.enumerated()), id: \.offset) { ri, r in
                                GridRow { ForEach(Array(r.enumerated()), id: \.offset) { _, c in inlineText(c, size: 11, bold: ri == 0) } }
                            }
                        }.padding(6)
                    }
                    .background(T.code, in: RoundedRectangle(cornerRadius: 6))
                }
            }
        }
        .textSelection(.enabled)
    }
}

struct Msg: Identifiable, Equatable {
    let id = UUID()
    let role: String          // "user" | "assistant"
    var text: String
}

struct PermRequest: Identifiable, Equatable {
    let id: String
    let tool: String
    let summary: String
    let cwd: String
    let ts: Double
    var sid: String = ""
}

func jsonObject(_ s: String) -> [String: Any]? {
    guard let d = s.data(using: .utf8) else { return nil }
    return (try? JSONSerialization.jsonObject(with: d)) as? [String: Any]
}

func shorten(_ s: String, _ n: Int) -> String {
    let t = s.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    return t.count <= n ? t : String(t.prefix(n - 1)) + "…"
}

// MARK: - Modelo

final class Model: ObservableObject {
    // estado do robô (hooks)
    @Published var mood = "idle"
    @Published var text = ""
    @Published var detail = ""
    @Published var ts: Double = 0
    @Published var now: Double = Date().timeIntervalSince1970
    // interface
    @Published var expanded = false
    @Published var tab = "chats"
    lazy var files = Explorer()
    @Published var menubar = UserDefaults.standard.string(forKey: "mode") == "menubar"
    @Published var busy = false
    @Published var input = ""
    @Published var chats: [Chat] = []
    @Published var live: [LiveSession] = []
    @Published var attachments: [String] = []
    @Published var activity = ""
    @Published var lang = Lang.current
    @Published var appearance = UserDefaults.standard.string(forKey: "appearance") ?? "system"

    func applyAppearance() {
        NSApp.appearance = appearance == "light" ? NSAppearance(named: .aqua) : (appearance == "dark" ? NSAppearance(named: .darkAqua) : nil)
    }
    func setAppearance(_ a: String) {
        appearance = a
        UserDefaults.standard.set(a, forKey: "appearance")
        applyAppearance()
    }
    func setLang(_ l: String) {
        Lang.current = l; lang = l
        UserDefaults.standard.set(l, forKey: "lang")
        try? l.write(toFile: home + "/.claude/buddy/lang", atomically: true, encoding: .utf8)
        (NSApp.delegate as? AppDelegate)?.buildMainMenu()
    }
    @Published var ctxTokens = 0
    @Published var ctxModel = ""
    var titles: [String: String] = [:]
    @Published var current: Chat?
    @Published var messages: [Msg] = []
    @Published var modelChoice: String = UserDefaults.standard.string(forKey: "modelChoice") ?? ""
    @Published var usage5: Double?
    @Published var usage7: Double?
    @Published var reset5: String = ""
    @Published var reset7: String = ""
    var reset5At: Double = 0
    var reset7At: Double = 0
    @Published var usageAt: Double = 0
    @Published var pending: [PermRequest] = []
    @Published var usageLoading = false
    @Published var chatFind = 0
    @Published var quickText = ""
    @Published var quickContext = ""
    @Published var sections: [String] = UserDefaults.standard.stringArray(forKey: "chatSections") ?? ["Fixados"]
    @Published var chatSection: [String: String] = (UserDefaults.standard.dictionary(forKey: "chatSectionMap") as? [String: String]) ?? [:]
    @Published var collapsed: Set<String> = Set(UserDefaults.standard.stringArray(forKey: "collapsedSections") ?? [])
    @Published var archived: Set<String> = Set(UserDefaults.standard.stringArray(forKey: "archivedChats") ?? [])
    @Published var showArchived = false
    @Published var names: [String: String] = (UserDefaults.standard.dictionary(forKey: "chatNames") as? [String: String]) ?? [:]
    @Published var notify: Bool = UserDefaults.standard.object(forKey: "notify") as? Bool ?? true
    var allChats: [Chat] = []
    var proc: Process?
    var stopped = false
    var lastMoods: [String: String] = [:]
    @Published var quickShow = 0
    @Published var dictating = false
    @Published var autoApprove: String = (try? String(contentsOfFile: NSHomeDirectory() + "/.claude/buddy/autoapprove", encoding: .utf8))?.trimmingCharacters(in: .whitespacesAndNewlines).nonEmpty ?? "auto"
    func setAutoApprove(_ v: String) {
        autoApprove = v
        try? v.write(toFile: NSHomeDirectory() + "/.claude/buddy/autoapprove", atomically: true, encoding: .utf8)
    }
    @Published var pendingQuickNote = false
    @Published var showCare = false { didSet { if showCare { showMusic = false } } }
    @Published var showMusic = false { didSet { if showMusic { showCare = false } } }
    @Published var pets: [Pet] = Pet.loadAll()
    @Published var petScale: Double = (UserDefaults.standard.object(forKey: "petScale") as? Double) ?? 1.0
    @Published var showMini: Bool = (UserDefaults.standard.object(forKey: "showMini") as? Bool) ?? true
    var petIDsBefore: Set<String>?
    var petsStamp: Date = .distantPast
    /// "wait" = Claude needs this chat's owner (approval/attention), "work" = running, nil = idle.
    func chatState(_ c: Chat) -> String? {
        if !c.id.isEmpty {
            if pending.contains(where: { $0.sid == c.id }) { return "wait" }
            if let l = live.first(where: { $0.id == c.id }) { return l.mood == "attention" ? "wait" : (l.mood == "working" ? "work" : nil) }
        }
        return nil
    }
    func setScale(_ v: Double) { petScale = min(max(v, 0.6), 1.6); UserDefaults.standard.set(petScale, forKey: "petScale") }
    func setShowMini(_ v: Bool) { showMini = v; UserDefaults.standard.set(v, forKey: "showMini") }
    /// Re-reads the pet folders; selects a freshly created pet when one was requested.
    func reloadPets() {
        pets = Pet.loadAll()
        blog("pets: \(pets.count) (atlas \(pets.filter { $0.isAtlas }.count))")
        if let before = petIDsBefore, let new = pets.first(where: { !before.contains($0.id) }) { petIDsBefore = nil; setPet(new.id) }
        if petID != "none", !pets.contains(where: { $0.id == petID }) { setPet("robot") }
    }
    func checkPets() {
        let t = (try? FileManager.default.attributesOfItem(atPath: Pet.userDir.path)[.modificationDate] as? Date) ?? .distantPast
        if t != petsStamp { petsStamp = t; reloadPets() }
    }
    @Published var petID: String = UserDefaults.standard.string(forKey: "pet") ?? "robot"
    @Published var petHues: [String: Double] = (UserDefaults.standard.dictionary(forKey: "petHues") as? [String: Double]) ?? [:]
    @Published var petAcc: [String: [String]] = (UserDefaults.standard.dictionary(forKey: "petAcc") as? [String: [String]]) ?? [:]
    var pet: Pet? {
        if petID == "none" { return nil }
        var p = (pets.first { $0.id == petID } ?? .robot).tinted(petHues[petID] ?? 0)
        p.accessories = petAcc[petID] ?? []
        return p
    }
    func setHue(_ d: Double) {
        guard Tama.shared.buyColor(d) else { return }
        petHues[petID] = d; UserDefaults.standard.set(petHues, forKey: "petHues")
    }
    func toggleAcc(_ a: String) {
        guard Tama.shared.canUseAcc(a) else { Tama.shared.reply = trf("Libera no nível %d.", Tama.accLevels[a] ?? 1); return }
        var l = petAcc[petID] ?? []
        if let i = l.firstIndex(of: a) { l.remove(at: i) } else { l.append(a) }
        petAcc[petID] = l; UserDefaults.standard.set(petAcc, forKey: "petAcc")
    }
    func setPet(_ id: String) {
        guard Tama.shared.canUsePet(id) else { Tama.shared.reply = trf("Libera no nível %d.", Tama.shared.petUnlockLevel(id)); return }
        petID = id; UserDefaults.standard.set(id, forKey: "pet")
    }
    @Published var dictError = ""
    let dictation = Dictation()
    @Published var externalWorking = false
    var liveMTime: Date?
    @Published var autoCollapse: Bool = UserDefaults.standard.object(forKey: "autoCollapse") as? Bool ?? true
    @Published var effortChoice: String = UserDefaults.standard.string(forKey: "effortChoice") ?? ""

    let home = NSHomeDirectory()
    var statePath: String { home + "/.claude/buddy/state.json" }
    var statusPath: String { home + "/.claude/buddy/status.json" }
    var lastMTime: Date?
    var lastStatusMTime: Date?
    var timer: Timer?
    var tickCount = 0

    func start() {
        migratePins()
        timer = Timer.scheduledTimer(withTimeInterval: 0.4, repeats: true) { [weak self] _ in self?.poll() }
        refreshChats()
        refreshUsage()
    }

    /// Lê as cotas (5h / semana) pelo evento rate_limit_event do próprio CLI, com uma chamada mínima ao Haiku.
    func refreshUsage() {
        guard !usageLoading, let bin = claudePath() else { return }
        usageLoading = true
        DispatchQueue.global(qos: .utility).async {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: bin)
            p.arguments = ["-p", "ok", "--model", "haiku", "--output-format", "stream-json", "--verbose", "--no-session-persistence"]
            p.currentDirectoryURL = URL(fileURLWithPath: "/tmp")
            var env = ProcessInfo.processInfo.environment
            env["BUDDY_SILENT"] = "1"
            p.environment = env
            let out = Pipe(); p.standardOutput = out; p.standardError = Pipe()
            var u5: Double?, u7: Double?, t5 = 0.0, t7 = 0.0
            if (try? p.run()) != nil {
                let d = out.fileHandleForReading.readDataToEndOfFile()
                p.waitUntilExit()
                for l in String(decoding: d, as: UTF8.self).split(separator: "\n") where l.contains("rate_limit_event") {
                    guard let o = jsonObject(String(l)), let info = o["rate_limit_info"] as? [String: Any],
                          let w = info["unifiedWindows"] as? [String: Any] else { continue }
                    if let f = w["five_hour"] as? [String: Any] { u5 = (f["utilization"] as? Double).map { $0 * 100 }; t5 = (f["resetsAt"] as? Double) ?? 0 }
                    if let f = w["seven_day"] as? [String: Any] { u7 = (f["utilization"] as? Double).map { $0 * 100 }; t7 = (f["resetsAt"] as? Double) ?? 0 }
                }
            }
            DispatchQueue.main.async {
                self.usageLoading = false
                if u5 != nil || u7 != nil {
                    self.setUsage(u5, u7, t5, t7)
                }
            }
        }
    }

    /// Guarda as cotas com o horário de reset; o texto "2h" é recalculado a cada tick.
    func setUsage(_ u5: Double?, _ u7: Double?, _ t5: Double, _ t7: Double) {
        usage5 = u5; usage7 = u7
        reset5At = t5 > 1e12 ? t5 / 1000 : t5
        reset7At = t7 > 1e12 ? t7 / 1000 : t7
        usageAt = Date().timeIntervalSince1970
        refreshResetLabels()
        Progress.shared.checkLimits(u5, reset5At, u7, reset7At)
    }

    func resetLabel(_ at: Double) -> String {
        let l = at - Date().timeIntervalSince1970
        if at <= 0 || l <= 0 { return "" }
        return l > 86400 ? "\(Int(l / 86400))d" : (l > 3600 ? "\(Int(l / 3600))h" : "\(max(Int(l / 60), 1))min")
    }

    func refreshResetLabels() {
        let a = resetLabel(reset5At), b = resetLabel(reset7At)
        if a != reset5 { reset5 = a }
        if b != reset7 { reset7 = b }
    }

    /// Janela de cota que já passou do horário de reset: o valor guardado é do ciclo anterior.
    func usageExpired(_ at: Double) -> Bool { at > 0 && at < Date().timeIntervalSince1970 }

    /// Acompanha o chat aberto quando quem trabalha nele é outro app (ex.: janela do Claude): recarrega ao mudar o transcript.
    func pollTranscriptLive() {
        guard expanded, tab == "chats", let c = current, !c.id.isEmpty, !busy, let path = transcriptPath(c),
              let m = (try? FileManager.default.attributesOfItem(atPath: path))?[.modificationDate] as? Date else {
            if externalWorking { externalWorking = false }
            return
        }
        let working = Date().timeIntervalSince(m) < 6
        if working != externalWorking { externalWorking = working }
        if m == liveMTime { return }
        liveMTime = m
        loadMessages(c) { [weak self] list in
            guard let self, self.current?.id == c.id, !self.busy else { return }
            if list.map({ $0.role + "\u{1}" + $0.text }) != self.messages.map({ $0.role + "\u{1}" + $0.text }) { self.messages = list }
        }
    }

    func pollSessions() {
        let dir = home + "/.claude/buddy/sessions"
        let fm = FileManager.default
        var out: [LiveSession] = []
        for f in (try? fm.contentsOfDirectory(atPath: dir)) ?? [] where f.hasSuffix(".json") {
            guard let d = fm.contents(atPath: dir + "/" + f),
                  let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else { continue }
            let sid = String(f.dropLast(5))
            let mood = o["mood"] as? String ?? "idle"
            let ts = o["ts"] as? Double ?? 0
            let age = now - ts
            if ts == 0 || age > 3 * 3600 { try? fm.removeItem(atPath: dir + "/" + f); continue }
            switch mood {
            case "working": if age > 600 { continue }
            case "attention": if age > 900 { continue }
            case "done", "error": if age > 15 { continue }
            default: continue
            }
            let cwd = o["cwd"] as? String ?? ""
            let title = titles[sid] ?? (cwd.isEmpty ? "Chat" : (cwd as NSString).lastPathComponent)
            out.append(LiveSession(id: sid, mood: mood, text: o["text"] as? String ?? "", ts: ts, cwd: cwd, title: title))
        }
        for l in out {
            let prev = lastMoods[l.id]
            if prev != l.mood && prev != nil {
                if l.mood == "done" && prev == "working" { notifyUser(tr("Pronto"), l.title, force: false) }
                if l.mood == "attention" { notifyUser(tr("Precisa de você"), l.title, force: false) }
            }
            lastMoods[l.id] = l.mood
        }
        out.sort { $0.ts > $1.ts }
        out = Array(out.prefix(3))
        if out != live { live = out }
    }

    func pollRequests() {
        let dir = home + "/.claude/buddy/requests"
        let fm = FileManager.default
        var found: [PermRequest] = []
        for f in (try? fm.contentsOfDirectory(atPath: dir)) ?? [] where f.hasSuffix(".json") {
            guard let d = fm.contents(atPath: dir + "/" + f),
                  let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any],
                  let id = o["id"] as? String else { continue }
            let ts = o["ts"] as? Double ?? 0
            if Date().timeIntervalSince1970 - ts > 130 { try? fm.removeItem(atPath: dir + "/" + f); continue }
            if fm.fileExists(atPath: "\(dir)/\(id).decision") { continue }
            found.append(PermRequest(id: id, tool: o["tool"] as? String ?? "", summary: o["summary"] as? String ?? "",
                                     cwd: o["cwd"] as? String ?? "", ts: ts, sid: o["session_id"] as? String ?? ""))
        }
        found.sort { $0.ts < $1.ts }
        if found.map(\.id) != pending.map(\.id) {
            if let f = found.first(where: { f in !pending.contains { $0.id == f.id } }) {
                NSSound(named: "Glass")?.play()
                notifyUser(tr("Precisa de você"), f.tool + (f.summary.isEmpty ? "" : " · " + shorten(f.summary, 80)), force: false)
            }
            pending = found
        }
    }

    /// Só grava "allow" quando o usuário clica em Aprovar.
    func decide(_ r: PermRequest, allow: Bool) {
        let dir = home + "/.claude/buddy/requests"
        let tmp = "\(dir)/\(r.id).tmp"
        try? (allow ? "allow" : "deny").write(toFile: tmp, atomically: false, encoding: .utf8)
        try? FileManager.default.moveItem(atPath: tmp, toPath: "\(dir)/\(r.id).decision")
        pending.removeAll { $0.id == r.id }
        if pending.isEmpty { DispatchQueue.main.async { (NSApp.delegate as? AppDelegate)?.restoreFocus() } }
        blog("decisão \(allow ? "allow" : "deny"): \(r.tool)")
    }

    func poll() {
        now = Date().timeIntervalSince1970
        FileManager.default.createFile(atPath: home + "/.claude/buddy/alive", contents: Data())
        pollRequests()
        pollSessions()
        Tama.shared.tick(working: effectiveMood == "working")
        Music.shared.tick(working: effectiveMood == "working" && Focus.shared.phase == nil)
        Focus.shared.tick()
        Reminders.shared.tick()
        ClipStore.shared.tick()
        Progress.shared.tick()
        let cmdPath = home + "/.claude/buddy/cmd"
        if let c = try? String(contentsOfFile: cmdPath, encoding: .utf8) {
            try? FileManager.default.removeItem(atPath: cmdPath)
            if c.contains("files") { openExplorer() }
        }
        tickCount += 1
        if tickCount % 5 == 0 { refreshResetLabels() }
        if tickCount % 4 == 0 { checkPets() }
        if tickCount % 150 == 1 { StatsStore.shared.scan() }
        if tickCount % 3 == 0 { pollTranscriptLive() }
        if expanded && tickCount % 25 == 0 {
            // reset passou ou dado velho (>2 min): lê de novo
            if usageExpired(reset5At) && usageAt < reset5At + 1 || usageExpired(reset7At) && usageAt < reset7At + 1 || now - usageAt > 120 { refreshUsage() }
        }
        if expanded && current == nil && tickCount % 12 == 0 { refreshChats() }
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: statePath),
              let m = attrs[.modificationDate] as? Date, m != lastMTime else { return }
        lastMTime = m
        guard !busy, let data = FileManager.default.contents(atPath: statePath),
              let o = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return }
        mood = o["mood"] as? String ?? "idle"
        text = o["text"] as? String ?? ""
        detail = o["detail"] as? String ?? ""
        ts = o["ts"] as? Double ?? 0
    }

    var effectiveMood: String {
        if !pending.isEmpty { return "attention" }
        if busy { return "working" }
        if Focus.shared.phase == "focus" { return "working" }
        if live.contains(where: { $0.mood == "attention" }) { return "attention" }
        if live.contains(where: { $0.mood == "working" }) { return "working" }
        if let d = live.first(where: { $0.mood == "done" || $0.mood == "error" }) { return d.mood }
        if mood == "working" && now - ts > 600 { return "idle" }
        return mood
    }

    var showBubble: Bool {
        if !pending.isEmpty || !live.isEmpty { return true }
        switch effectiveMood {
        case "working", "attention": return !text.isEmpty || busy
        case "done", "error": return now - ts < 15
        default: return false
        }
    }

    // MARK: uso (statusline)

    func pollStatus() {
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: statusPath),
              let m = attrs[.modificationDate] as? Date, m != lastStatusMTime,
              let data = FileManager.default.contents(atPath: statusPath),
              let o = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return }
        lastStatusMTime = m
        guard let rl = o["rate_limits"] as? [String: Any] else { return }
        func read(_ k: String) -> (Double?, String) {
            guard let f = rl[k] as? [String: Any] else { return (nil, "") }
            let pct = (f["used_percentage"] as? Double) ?? (f["used_percentage"] as? Int).map(Double.init)
            var reset = ""
            if let r = f["resets_at"] as? Double {
                let secs = r > 1e12 ? r / 1000 : r
                let left = secs - Date().timeIntervalSince1970
                if left > 0 { reset = left > 86400 ? "\(Int(left / 86400))d" : (left > 3600 ? "\(Int(left / 3600))h" : "\(Int(left / 60))min") }
            }
            return (pct, reset)
        }
        (usage5, reset5) = read("five_hour")
        (usage7, reset7) = read("seven_day")
        reset5At = 0; reset7At = 0
    }

    // MARK: chats

    func refreshChats() {
        DispatchQueue.global(qos: .utility).async {
            var out: [Chat] = []
            let base = self.home + "/Library/Application Support/Claude/claude-code-sessions"
            let fm = FileManager.default
            for a in (try? fm.contentsOfDirectory(atPath: base)) ?? [] {
                for b in (try? fm.contentsOfDirectory(atPath: "\(base)/\(a)")) ?? [] {
                    let dir = "\(base)/\(a)/\(b)"
                    for f in (try? fm.contentsOfDirectory(atPath: dir)) ?? [] where f.hasPrefix("local_") && f.hasSuffix(".json") {
                        guard let d = fm.contents(atPath: "\(dir)/\(f)"),
                              let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any],
                              (o["isArchived"] as? Bool) != true,
                              let cli = o["cliSessionId"] as? String, !cli.isEmpty else { continue }
                        let focus = (o["lastFocusedAt"] as? Double) ?? (o["lastActivityAt"] as? Double) ?? 0
                        out.append(Chat(id: cli, title: o["title"] as? String ?? tr("Sem título"),
                                        cwd: o["cwd"] as? String ?? self.home, model: o["model"] as? String ?? "",
                                        lastFocused: focus, cost: nil))
                    }
                }
            }
            out += self.buddyChats()
            let known = Set(out.map(\.id))
            let fromTranscripts = self.transcriptChats(skip: known)
            for c in out + fromTranscripts { self.titles[c.id] = c.title }
            // se um chat da lista tem transcript mais novo que o último foco, usa o mais novo
            out += fromTranscripts
            var seen = Set<String>()
            var all = out.sorted { $0.lastFocused > $1.lastFocused }.filter { seen.insert($0.id).inserted }
            all = Array(all.prefix(40))
            for i in all.indices.prefix(12) { all[i].cost = self.loadCost(all[i]) }
            DispatchQueue.main.async { self.allChats = all; self.applyChatFilter() }
        }
    }

    /// Lista exibida: fixados primeiro, depois os mais recentes; arquivados só na seção própria.
    func applyChatFilter() {
        let base = allChats.map { c -> Chat in var c = c; if let n = names[c.id] { c.title = n; titles[c.id] = n }; return c }
        let visible = base.filter { showArchived ? archived.contains($0.id) : !archived.contains($0.id) }
        if showArchived { chats = Array(visible.prefix(40)); return }
        // chats em seções aparecem todos; o "Geral" mostra só os mais recentes
        let sectioned = visible.filter { !sectionOf($0).isEmpty }
        let general = visible.filter { sectionOf($0).isEmpty }.prefix(8)
        chats = sectioned + general
    }

    /// "" = Geral
    func sectionOf(_ c: Chat) -> String {
        if let s = chatSection[c.id], sections.contains(s) { return s }
        return ""
    }
    func saveSections() {
        let d = UserDefaults.standard
        d.set(sections, forKey: "chatSections"); d.set(chatSection, forKey: "chatSectionMap"); d.set(Array(collapsed), forKey: "collapsedSections")
        applyChatFilter()
    }
    func move(_ c: Chat, to section: String) {
        if section.isEmpty { chatSection.removeValue(forKey: c.id) } else { chatSection[c.id] = section }
        saveSections()
    }
    func addSection(_ name: String, moving c: Chat? = nil) {
        let n = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !n.isEmpty, n != "Geral" else { return }
        if !sections.contains(n) { sections.append(n) }
        if let c { chatSection[c.id] = n }
        saveSections()
    }
    func renameSection(_ old: String, to new: String) {
        let n = new.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !n.isEmpty, n != old, !sections.contains(n), n != "Geral", let i = sections.firstIndex(of: old) else { return }
        sections[i] = n
        for (k, v) in chatSection where v == old { chatSection[k] = n }
        if collapsed.remove(old) != nil { collapsed.insert(n) }
        saveSections()
    }
    func deleteSection(_ name: String) {
        sections.removeAll { $0 == name }
        chatSection = chatSection.filter { $0.value != name }
        collapsed.remove(name)
        saveSections()
    }
    func toggleCollapse(_ name: String) {
        if collapsed.contains(name) { collapsed.remove(name) } else { collapsed.insert(name) }
        saveSections()
    }
    /// Migra os antigos "fixados" para a seção Fixados.
    func migratePins() {
        let d = UserDefaults.standard
        guard let old = d.stringArray(forKey: "pinnedChats"), !old.isEmpty else { return }
        if !sections.contains("Fixados") { sections.insert("Fixados", at: 0) }
        for id in old where chatSection[id] == nil { chatSection[id] = "Fixados" }
        d.removeObject(forKey: "pinnedChats")
        saveSections()
    }
    /// Renomeia só dentro do MahaBuddy (não mexe nos arquivos do app do Claude). Vazio = volta ao título original.
    func rename(_ c: Chat, to name: String) {
        let n = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if n.isEmpty { names.removeValue(forKey: c.id) } else { names[c.id] = n }
        UserDefaults.standard.set(names, forKey: "chatNames")
        if current?.id == c.id, !n.isEmpty { current?.title = n }
        applyChatFilter()
    }
    var archivedCount: Int { allChats.filter { archived.contains($0.id) }.count }
    func toggleArchive(_ c: Chat) {
        if archived.contains(c.id) { archived.remove(c.id) } else { archived.insert(c.id) }
        UserDefaults.standard.set(Array(archived), forKey: "archivedChats"); applyChatFilter()
    }

    /// Sessões que só existem como transcript (ex.: abertas no VSCode e trazidas via /remote-control).
    func transcriptChats(skip: Set<String>) -> [Chat] {
        let fm = FileManager.default
        let root = home + "/.claude/projects"
        let cutoff = Date().addingTimeInterval(-14 * 86400)
        var found: [(String, String, Date)] = []
        for p in (try? fm.contentsOfDirectory(atPath: root)) ?? [] {
            if p.contains("private-tmp") || p.contains("-tmp-") || p.hasSuffix("-tmp") { continue }
            for f in (try? fm.contentsOfDirectory(atPath: "\(root)/\(p)")) ?? [] where f.hasSuffix(".jsonl") {
                let id = String(f.dropLast(6))
                if skip.contains(id) { continue }
                let path = "\(root)/\(p)/\(f)"
                guard let m = (try? fm.attributesOfItem(atPath: path))?[.modificationDate] as? Date, m > cutoff else { continue }
                found.append((id, path, m))
            }
        }
        found.sort { $0.2 > $1.2 }
        var out: [Chat] = []
        for (id, path, m) in found.prefix(8) {
            var custom = "", agent = "", ai = "", cwd = "", model = ""
            for l in readTail(path, bytes: 3_000_000).reversed() {
                if custom.isEmpty, l.contains("\"custom-title\""), let o = jsonObject(l) { custom = o["customTitle"] as? String ?? "" }
                if agent.isEmpty, l.contains("\"agent-name\""), let o = jsonObject(l) { agent = o["agentName"] as? String ?? "" }
                if ai.isEmpty, l.contains("\"ai-title\""), let o = jsonObject(l) { ai = o["aiTitle"] as? String ?? "" }
                if cwd.isEmpty, l.contains("\"cwd\""), let o = jsonObject(l) { cwd = o["cwd"] as? String ?? "" }
                if model.isEmpty, l.contains("\"model\""), let o = jsonObject(l), let mm = (o["message"] as? [String: Any])?["model"] as? String { model = mm }
                if !custom.isEmpty && !cwd.isEmpty { break }
            }
            let title = [custom, agent, ai].first { !$0.isEmpty } ?? ""
            if title.isEmpty { continue }   // sem título = sessão vazia/sistema
            out.append(Chat(id: id, title: title, cwd: cwd.isEmpty ? home : cwd, model: model,
                            lastFocused: m.timeIntervalSince1970 * 1000, cost: nil))
        }
        return out
    }

    func buddyChats() -> [Chat] {
        guard let d = UserDefaults.standard.data(forKey: "buddyChats"),
              let c = try? JSONDecoder().decode([Chat].self, from: d) else { return [] }
        return c
    }

    func saveBuddyChat(_ c: Chat) {
        var list = buddyChats().filter { $0.id != c.id }
        list.append(c)
        if let d = try? JSONEncoder().encode(Array(list.suffix(20))) { UserDefaults.standard.set(d, forKey: "buddyChats") }
    }

    func transcriptPath(_ c: Chat) -> String? {
        let fm = FileManager.default
        let root = home + "/.claude/projects"
        for p in (try? fm.contentsOfDirectory(atPath: root)) ?? [] {
            let f = "\(root)/\(p)/\(c.id).jsonl"
            if fm.fileExists(atPath: f) { return f }
        }
        return nil
    }

    func readTail(_ path: String, bytes: Int) -> [String] {
        guard let fh = FileHandle(forReadingAtPath: path) else { return [] }
        defer { try? fh.close() }
        let size = (try? fh.seekToEnd()) ?? 0
        let start = size > UInt64(bytes) ? size - UInt64(bytes) : 0
        try? fh.seek(toOffset: start)
        let data = (try? fh.readToEnd()) ?? Data()
        var lines = String(decoding: data, as: UTF8.self).split(separator: "\n", omittingEmptySubsequences: true).map(String.init)
        if start > 0, !lines.isEmpty { lines.removeFirst() }
        return lines
    }

    func loadCost(_ c: Chat) -> Double? {
        guard let p = transcriptPath(c) else { return nil }
        for l in readTail(p, bytes: 6_000_000).reversed() where l.contains("\"type\":\"cost-state\"") {
            if let o = jsonObject(l), let v = o["totalCostUSD"] as? Double { return v }
        }
        return nil
    }

    func loadMessages(_ c: Chat, completion: @escaping ([Msg]) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            var out: [Msg] = []
            if let p = self.transcriptPath(c) {
                for l in self.readTail(p, bytes: 6_000_000) {
                    guard l.contains("\"type\":\"user\"") || l.contains("\"type\":\"assistant\""),
                          let o = jsonObject(l), let t = o["type"] as? String, t == "user" || t == "assistant",
                          (o["isSidechain"] as? Bool) != true, (o["isMeta"] as? Bool) != true,
                          let msg = o["message"] as? [String: Any] else { continue }
                    if t == "assistant", let blocks = msg["content"] as? [[String: Any]] {
                        for b in blocks {
                            switch b["type"] as? String {
                            case "text":
                                let tx = (b["text"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                                if tx.isEmpty { continue }
                                if let last = out.last, last.role == "assistant" { out[out.count - 1].text += "\n\n" + tx }
                                else { out.append(Msg(role: "assistant", text: tx)) }
                            case "tool_use":
                                out.append(Msg(role: "tool", text: activityText(b["name"] as? String ?? "", b["input"] as? [String: Any] ?? [:])))
                            case "thinking":
                                let th = (b["thinking"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                                if !th.isEmpty { out.append(Msg(role: "thinking", text: th)) }
                            default: break
                            }
                        }
                        continue
                    }
                    var text = ""
                    if let s = msg["content"] as? String { text = s }
                    else if let arr = msg["content"] as? [[String: Any]] {
                        text = arr.compactMap { ($0["type"] as? String) == "text" ? $0["text"] as? String : nil }.joined(separator: "\n")
                    }
                    text = text.trimmingCharacters(in: .whitespacesAndNewlines)
                    if text.isEmpty { continue }
                    if t == "user", ["<system-reminder>", "<command-", "<local-command", "<task-notification", "[Request interrupted", "Caveat:"].contains(where: { text.hasPrefix($0) }) { continue }
                    if let last = out.last, last.role == t, t == "assistant" { out[out.count - 1].text += "\n\n" + text }
                    else { out.append(Msg(role: t, text: text)) }
                }
            }
            let tail = Array(out.suffix(60))
            DispatchQueue.main.async { completion(tail) }
        }
    }

    func open(_ c: Chat) {
        current = c
        messages = []
        attachments = []
        liveMTime = nil; externalWorking = false
        loadContext(c)
        loadMessages(c) { [weak self] m in if self?.current?.id == c.id { self?.messages = m } }
        // marca como aberto agora
        var updated = c; updated.lastFocused = Date().timeIntervalSince1970 * 1000
        if buddyChats().contains(where: { $0.id == c.id }) { saveBuddyChat(updated) }
    }

    func toggleDictation() {
        if dictating { dictation.stop(); dictating = false; return }
        dictError = ""
        let base = quickText.trimmingCharacters(in: .whitespaces)
        dictating = true
        dictation.start(localeID: lang == "en" ? "en-US" : "pt-BR",
                        onText: { [weak self] t in self?.quickText = base.isEmpty ? t : base + " " + t },
                        onEnd: { [weak self] err in
                            self?.dictating = false
                            if let err { self?.dictError = err; blog("dictation: \(err)") }
                        })
    }

    func newChat() {
        current = Chat(id: "", title: "Novo chat", cwd: workspaceDir, model: "", lastFocused: 0, cost: nil)
        messages = []
        expanded = true
    }

    func back() { current = nil; messages = []; refreshChats() }

    // MARK: envio

    func claudePath() -> String? {
        let fm = FileManager.default
        for p in ["\(home)/.local/bin/claude", "/opt/homebrew/bin/claude", "/usr/local/bin/claude"] where fm.isExecutableFile(atPath: p) { return p }
        let base = "\(home)/Library/Application Support/Claude/claude-code"
        var found: [String] = []
        for v in (try? fm.contentsOfDirectory(atPath: base)) ?? [] {
            for h in (try? fm.contentsOfDirectory(atPath: "\(base)/\(v)")) ?? [] {
                let p = "\(base)/\(v)/\(h)/claude.app/Contents/MacOS/claude"
                if fm.isExecutableFile(atPath: p) { found.append(p) }
            }
        }
        return found.sorted { $0.compare($1, options: .numeric) == .orderedAscending }.last
    }

    func loadContext(_ c: Chat) {
        DispatchQueue.global(qos: .utility).async {
            var tokens = 0, model = ""
            if let p = self.transcriptPath(c) {
                for l in self.readTail(p, bytes: 3_000_000).reversed() where l.contains("\"usage\"") && l.contains("\"assistant\"") {
                    guard let o = jsonObject(l), (o["isSidechain"] as? Bool) != true,
                          let msg = o["message"] as? [String: Any], let u = msg["usage"] as? [String: Any] else { continue }
                    func n(_ k: String) -> Int { (u[k] as? Int) ?? 0 }
                    tokens = n("input_tokens") + n("cache_read_input_tokens") + n("cache_creation_input_tokens")
                    model = msg["model"] as? String ?? ""
                    if tokens > 0 { break }
                }
            }
            DispatchQueue.main.async { if self.current?.id == c.id { self.ctxTokens = tokens; self.ctxModel = model } }
        }
    }

    var ctxLimit: Int { ctxTokens > 200_000 || ctxModel.contains("1m") || modelChoice.contains("1m") ? 1_000_000 : 200_000 }

    private func names(in sub: String) -> [String] {
        let fm = FileManager.default
        var out = Set<String>()
        var dirs = [home + "/.claude/" + sub]
        if let c = current { dirs.append(c.cwd + "/.claude/" + sub) }
        for d in dirs {
            for f in (try? fm.contentsOfDirectory(atPath: d)) ?? [] where !f.hasPrefix(".") && f != "synced" {
                out.insert(f.hasSuffix(".md") ? String(f.dropLast(3)) : f)
            }
        }
        return out.sorted()
    }
    func skillNames() -> [String] { names(in: "skills") }
    func commandNames() -> [String] { names(in: "commands") }

    /// Cola do clipboard: arquivos copiados no Finder viram anexos; imagem (print, cópia) é salva em PNG e anexada.
    /// Devolve true se tratou o conteúdo (então o texto não é colado).
    func pasteAttachmentIfAny() -> Bool {
        let pb = NSPasteboard.general
        if let urls = pb.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL], !urls.isEmpty {
            for u in urls where !attachments.contains(u.path) { attachments.append(u.path) }
            return true
        }
        guard pb.string(forType: .string) == nil,
              let img = NSImage(pasteboard: pb), let tiff = img.tiffRepresentation,
              let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) else { return false }
        let dir = home + "/.claude/buddy/pasted"
        let fm = FileManager.default
        try? fm.createDirectory(atPath: dir, withIntermediateDirectories: true)
        for f in (try? fm.contentsOfDirectory(atPath: dir)) ?? [] {      // limpa colagens com mais de 7 dias
            let p = dir + "/" + f
            if let d = (try? fm.attributesOfItem(atPath: p))?[.modificationDate] as? Date, Date().timeIntervalSince(d) > 7 * 86400 { try? fm.removeItem(atPath: p) }
        }
        let f = DateFormatter(); f.dateFormat = "yyyyMMdd-HHmmss"
        let path = "\(dir)/image-\(f.string(from: Date())).png"
        guard (try? png.write(to: URL(fileURLWithPath: path))) != nil else { return false }
        attachments.append(path)
        return true
    }

    func addAttachments(folder: Bool) {
        let p = NSOpenPanel()
        p.canChooseFiles = !folder
        p.canChooseDirectories = folder
        p.allowsMultipleSelection = true
        p.prompt = folder ? tr("Adicionar pasta") : tr("Adicionar")
        if let c = current, FileManager.default.fileExists(atPath: c.cwd) { p.directoryURL = URL(fileURLWithPath: c.cwd) }
        if p.runModal() == .OK { for u in p.urls where !attachments.contains(u.path) { attachments.append(u.path) } }
    }

    func stop() { guard busy else { return }; stopped = true; proc?.terminate() }

    func compact() { guard !busy, current?.id.isEmpty == false else { return }; input = "/compact"; send() }

    func send() {
        let msg = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !msg.isEmpty, !busy, let cur = current else { return }
        let files = attachments
        attachments = []
        let prompt = files.isEmpty ? msg : msg + "\n\nArquivos anexados (leia-os):\n" + files.map { "- " + $0 }.joined(separator: "\n")
        guard let bin = claudePath() else { messages.append(Msg(role: "assistant", text: tr("Não achei o binário do Claude."))); return }
        input = ""; busy = true
        messages.append(Msg(role: "user", text: msg))
        text = tr("Enviando…")
        let dir = FileManager.default.fileExists(atPath: cur.cwd) ? cur.cwd : workspaceDir
        let choice = modelChoice
        let effort = effortChoice
        activity = tr("Pensando…")
        DispatchQueue.global().async {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: bin)
            var args = ["-p", prompt, "--output-format", "stream-json", "--verbose"]
            for f in files { var d: ObjCBool = false; if FileManager.default.fileExists(atPath: f, isDirectory: &d), d.boolValue { args += ["--add-dir", f] } }
            if !cur.id.isEmpty { args += ["--resume", cur.id] }
            if !choice.isEmpty { args += ["--model", choice] }
            if !effort.isEmpty { args += ["--effort", effort] }
            p.arguments = args
            DispatchQueue.main.async { self.proc = p }
            p.currentDirectoryURL = URL(fileURLWithPath: dir)
            var env = ProcessInfo.processInfo.environment
            env["PATH"] = "\(self.home)/.local/bin:/opt/homebrew/bin:/usr/local/bin:" + (env["PATH"] ?? "/usr/bin:/bin")
            p.environment = env
            let out = Pipe(), err = Pipe()
            p.standardOutput = out; p.standardError = err
            var errBuf = Data()
            err.fileHandleForReading.readabilityHandler = { h in errBuf.append(h.availableData) }
            var sid = cur.id, cost: Double?, ok = true, gotText = false, finalText = ""
            var buffer = Data()

            func handle(_ line: String) {
                guard let o = jsonObject(line), let type = o["type"] as? String else { return }
                switch type {
                case "system":
                    if let s = o["session_id"] as? String { sid = s }
                case "assistant":
                    guard (o["parent_tool_use_id"] is NSNull) || o["parent_tool_use_id"] == nil,
                          let msg = o["message"] as? [String: Any], let blocks = msg["content"] as? [[String: Any]] else { return }
                    for b in blocks {
                        switch b["type"] as? String {
                        case "text":
                            let t = (b["text"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                            if t.isEmpty { continue }
                            gotText = true
                            DispatchQueue.main.async {
                                if let last = self.messages.last, last.role == "assistant" { self.messages[self.messages.count - 1].text += "\n\n" + t }
                                else { self.messages.append(Msg(role: "assistant", text: t)) }
                                self.activity = tr("Pensando…")
                            }
                        case "tool_use":
                            let name = b["name"] as? String ?? ""
                            let inp = b["input"] as? [String: Any] ?? [:]
                            let txt = activityText(name, inp)
                            DispatchQueue.main.async {
                                self.activity = txt
                                self.messages.append(Msg(role: "tool", text: txt))
                            }
                        case "thinking":
                            let th = (b["thinking"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                            DispatchQueue.main.async {
                                self.activity = tr("Pensando…")
                                if !th.isEmpty { self.messages.append(Msg(role: "thinking", text: th)) }
                            }
                        default: break
                        }
                    }
                case "rate_limit_event":
                    if let info = o["rate_limit_info"] as? [String: Any], let w = info["unifiedWindows"] as? [String: Any] {
                        func win(_ k: String) -> (Double?, Double) {
                            guard let f = w[k] as? [String: Any] else { return (nil, 0) }
                            return ((f["utilization"] as? Double).map { $0 * 100 }, (f["resetsAt"] as? Double) ?? 0)
                        }
                        let a = win("five_hour"), b = win("seven_day")
                        if a.0 != nil || b.0 != nil { DispatchQueue.main.async { self.setUsage(a.0 ?? self.usage5, b.0 ?? self.usage7, a.0 != nil ? a.1 : self.reset5At, b.0 != nil ? b.1 : self.reset7At) } }
                    }
                case "result":
                    finalText = (o["result"] as? String) ?? ""
                    sid = (o["session_id"] as? String) ?? sid
                    cost = o["total_cost_usd"] as? Double
                    ok = (o["is_error"] as? Bool) != true
                default: break
                }
            }

            do {
                try p.run()
                let fh = out.fileHandleForReading
                while true {
                    let d = fh.availableData
                    if d.isEmpty { break }
                    buffer.append(d)
                    while let nl = buffer.firstIndex(of: 10) {
                        let line = String(decoding: buffer[buffer.startIndex..<nl], as: UTF8.self)
                        buffer.removeSubrange(buffer.startIndex...nl)
                        handle(line)
                    }
                }
                if !buffer.isEmpty { handle(String(decoding: buffer, as: UTF8.self)) }
                p.waitUntilExit()
                err.fileHandleForReading.readabilityHandler = nil
                if !gotText && finalText.isEmpty { finalText = String(data: errBuf, encoding: .utf8) ?? tr("Sem resposta.") ; ok = p.terminationStatus == 0 }
            } catch { finalText = "\(tr("Falhou:")) \(error.localizedDescription)"; ok = false }
            var reply = finalText.trimmingCharacters(in: .whitespacesAndNewlines)
            if msg == "/compact" && ok && !gotText && (reply.isEmpty || reply == tr("Sem resposta.")) { reply = tr("Conversa compactada.") }
            DispatchQueue.main.async {
                self.busy = false
                self.activity = ""
                self.proc = nil
                let wasStopped = self.stopped; self.stopped = false
                if wasStopped { ok = true; reply = gotText ? "" : tr("Interrompido.") ; if !gotText { gotText = false } }
                if (!gotText || wasStopped) && !reply.isEmpty { self.messages.append(Msg(role: "assistant", text: reply)) }
                if cur.id.isEmpty, !sid.isEmpty {
                    let c = Chat(id: sid, title: shorten(msg, 40), cwd: dir, model: choice,
                                 lastFocused: Date().timeIntervalSince1970 * 1000, cost: cost)
                    self.saveBuddyChat(c); self.current = c
                } else if var c = self.current { if let cost { c.cost = cost }; self.current = c }
                self.mood = ok ? "done" : "error"
                self.text = ok ? tr("Pronto!") : tr("Erro")
                self.detail = reply
                self.ts = Date().timeIntervalSince1970
                self.lastMTime = nil
                if let c = self.current, !c.id.isEmpty { self.loadContext(c) }
                if !wasStopped { notifyUser(ok ? tr("Pronto") : tr("Erro"), shorten(self.current?.title ?? msg, 60), force: false) }
            }
        }
    }

    func setModel(_ m: String) {
        modelChoice = m
        UserDefaults.standard.set(m, forKey: "modelChoice")
    }

    func setEffort(_ e: String) {
        effortChoice = e
        UserDefaults.standard.set(e, forKey: "effortChoice")
    }

    var effortLabel: String {
        switch effortChoice { case "low": return tr("Baixo"); case "medium": return tr("Médio"); case "high": return tr("Alto"); case "xhigh": return tr("Extra alto"); case "max": return tr("Máximo"); default: return tr("Esforço") }
    }

    var modelLabel: String {
        switch modelChoice { case "opus": return "Opus"; case "sonnet": return "Sonnet"; case "haiku": return "Haiku"; default: return tr("Padrão") }
    }

    func openExplorer() {
        tab = "files"
        expanded = true
        (NSApp.delegate as? AppDelegate)?.ensureVisible()
    }

    /// Traz o app do Claude para a frente (abre se estiver fechado, mostra se estiver oculto).
    func openClaude() {
        if let app = NSRunningApplication.runningApplications(withBundleIdentifier: "com.anthropic.claudefordesktop").first {
            app.unhide()
            app.activate(options: [.activateAllWindows])
        }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/open")
        p.arguments = ["-a", "Claude"]
        try? p.run()
    }
}

// MARK: - Sprite (pixel art própria)

let robotGrid: [String] = [
    ".......LL.......",
    ".......oo.......",
    "..oooooooooooo..",
    ".ohhhhhhhhhhhho.",
    ".ohssssssssssho.",
    ".ohssssssssssho.",
    ".ohssssssssssho.",
    ".ohssssssssssho.",
    ".ohhhhhhhhhhhho.",
    "..oooooooooooo..",
    "....obbbbbbo....",
    "...obbbbbbbbo...",
    "...obbbbbbbbo...",
    "...oo.oooo.oo...",
]

func buddyEyePixels(mood: String, phase: Int) -> [(Int, Int)] {
    switch mood {
    case "working":
        let x = phase % 2 == 0 ? 0 : 1
        return [(4 + x, 5), (4 + x, 6), (10 + x, 5), (10 + x, 6)]
    case "done": return [(4, 6), (5, 5), (6, 6), (9, 6), (10, 5), (11, 6)]
    case "error": return [(4, 5), (6, 5), (5, 6), (4, 7), (6, 7), (9, 5), (11, 5), (10, 6), (9, 7), (11, 7)]
    case "attention": return [(4, 5), (4, 6), (5, 5), (5, 6), (10, 5), (10, 6), (11, 5), (11, 6)]
    default: return [(5, 5), (5, 6), (10, 5), (10, 6)]
    }
}

func activityText(_ name: String, _ inp: [String: Any]) -> String {
    let verbs = ["Bash": "Rodando", "Read": "Lendo", "Edit": "Editando", "Write": "Escrevendo", "Grep": "Buscando", "Glob": "Procurando",
                 "Agent": "Subagente", "Task": "Subagente", "WebSearch": "Pesquisando", "WebFetch": "Lendo a web"]
    var arg = (inp["command"] ?? inp["file_path"] ?? inp["pattern"] ?? inp["url"] ?? inp["description"] ?? inp["query"] ?? "") as? String ?? ""
    if name != "Bash", arg.contains("/") { arg = arg.split(separator: "/").suffix(2).joined(separator: "/") }
    arg = arg.split(whereSeparator: { $0.isNewline || $0 == " " }).joined(separator: " ")
    if arg.count > 50 { arg = String(arg.prefix(49)) + "…" }
    return (tr(verbs[name] ?? name) + " " + arg).trimmingCharacters(in: .whitespaces)
}

/// Existing files (md/html/pdf/images/csv/json...) mentioned by absolute or ~ path in a message.
func mentionedFiles(_ text: String) -> [String] {
    guard text.contains("/") else { return [] }
    let exts = "md|markdown|html|htm|pdf|png|jpg|jpeg|gif|svg|csv|json|txt"
    guard let rx = try? NSRegularExpression(pattern: "(?:~|/)[A-Za-z0-9_./@+\\-]+\\.(?:" + exts + ")\\b") else { return [] }
    var seen = Set<String>(), out: [String] = []
    for m in rx.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
        guard let r = Range(m.range, in: text) else { continue }
        let p = (String(text[r]) as NSString).expandingTildeInPath
        if seen.insert(p).inserted, FileManager.default.fileExists(atPath: p) { out.append(p) }
        if out.count >= 4 { break }
    }
    return out
}

func prettyModel(_ id: String) -> String {
    let l = id.lowercased()
    let fam = l.contains("opus") ? "Opus" : (l.contains("sonnet") ? "Sonnet" : (l.contains("haiku") ? "Haiku" : (l.contains("fable") ? "Fable" : id)))
    let ver = l.components(separatedBy: CharacterSet.decimalDigits.inverted).filter { !$0.isEmpty && $0.count <= 2 }.prefix(2).joined(separator: ".")
    return ver.isEmpty ? fam : fam + " " + ver
}

func moodColor(_ mood: String) -> Color {
    switch mood {
    case "working": return Color(red: 0.35, green: 0.85, blue: 0.95)
    case "done": return Color(red: 0.35, green: 0.85, blue: 0.45)
    case "attention": return Color(red: 1.0, green: 0.8, blue: 0.2)
    case "error": return Color(red: 1.0, green: 0.35, blue: 0.35)
    default: return Color(white: 0.6)
    }
}

/// Draws a pet frame at time `t` (static callers pass t = 0).
struct SpriteCanvas: View {
    let mood: String
    let pet: Pet
    let px: CGFloat
    var t: Double = 0
    var sleeping = false
    var blush = false
    var body: some View {
        let phase = Int(t * 2)
        let padX = pet.hasAccessories ? Pet.padX : 0, padY = pet.hasAccessories ? Pet.padY : 0
        Canvas { c, _ in
            let accent = moodColor(mood)
            func cell(_ x: Int, _ y: Int, _ col: Color) {
                c.fill(Path(CGRect(x: CGFloat(x + padX) * px, y: CGFloat(y + padY) * px, width: px, height: px)), with: .color(col))
            }
            for (y, row) in pet.grid.enumerated() {
                for (x, ch) in row.enumerated() {
                    var col: Color?
                    if ch == "L" { col = (mood == "idle" || Int(t * 3) % 2 == 0) ? accent : accent.opacity(0.35) }
                    else { col = pet.color(ch) }
                    if let col { cell(x, y, col) }
                }
            }
            for (x, y, col) in pet.accessoryPixels() { cell(x, y, col) }
            for (x, y) in (sleeping ? pet.closedEyes() : pet.eyePixels(mood: mood, phase: phase)) { cell(x, y, accent) }
            if blush {
                var byX: [Int: Int] = [:]
                for (x, y) in pet.eyePixels(mood: "idle", phase: 0) { byX[x] = max(byX[x] ?? 0, y) }
                for (x, y) in byX where y + 1 < pet.rows { cell(x, y + 1, Color(red: 1, green: 0.45, blue: 0.6).opacity(0.85)) }
            }
        }
        .frame(width: CGFloat(pet.cols + padX * 2) * px, height: CGFloat(pet.rows + padY) * px)
    }
}

/// One frame of a Codex-format atlas pet.
struct AtlasFrameView: View {
    let pet: Pet
    let row: Int
    let frame: Int
    var scale: Double = 1
    var body: some View {
        let w = CGFloat(Pet.cellW) * 0.5 * CGFloat(scale), h = CGFloat(Pet.cellH) * 0.5 * CGFloat(scale)
        Group {
            if let cg = pet.atlasFrame(row: row, frame: frame) {
                Image(decorative: cg, scale: 1).resizable().interpolation(.medium).hueRotation(.degrees(pet.hue))
            } else { Color.clear }
        }.frame(width: w, height: h)
    }
}

/// A still picture of the pet (share card, galleries).
struct PetStill: View {
    let pet: Pet
    var px: CGFloat = 7
    var body: some View {
        if pet.isAtlas { AtlasFrameView(pet: pet, row: 0, frame: 0, scale: Double(px) / 3.5) }
        else { SpriteCanvas(mood: "idle", pet: pet, px: px) }
    }
}

struct Sprite: View {
    let mood: String
    let pet: Pet
    var scale: Double = 1
    var sleeping = false
    var action: String? = nil
    var actionAt: Date = .distantPast
    var badge: String? = nil
    var listening = false

    var size: CGSize {
        if pet.isAtlas { return CGSize(width: CGFloat(Pet.cellW) * 0.5 * CGFloat(scale), height: CGFloat(Pet.cellH) * 0.5 * CGFloat(scale)) }
        let px = pet.px * CGFloat(scale)
        let padX = pet.hasAccessories ? Pet.padX : 0, padY = pet.hasAccessories ? Pet.padY : 0
        return CGSize(width: CGFloat(pet.cols + padX * 2) * px, height: CGFloat(pet.rows + padY) * px)
    }

    func rise(_ t: Double, _ i: Int, _ n: Int, speed: Double = 0.6) -> Double { (t * speed + Double(i) / Double(n)).truncatingRemainder(dividingBy: 1) }

    var body: some View {
        let px = pet.px * CGFloat(scale)
        let sz = size
        TimelineView(.animation(minimumInterval: 0.08)) { ctx in
            let t = ctx.date.timeIntervalSinceReferenceDate
            let el = t - actionAt.timeIntervalSinceReferenceDate
            let act: String? = (action != nil && el >= 0 && el < (action == "feed" ? 3.4 : 2.4)) ? action : nil
            let happy = act != nil
            var bob = sleeping ? CGFloat(sin(t * 1.2)) * 1.5 : ((mood == "working" || mood == "attention") ? CGFloat(sin(t * 6)) * 2 : CGFloat(sin(t * 2)))
            let beat: CGFloat = (listening && !sleeping) ? CGFloat(abs(sin(t * 4.2))) * -2.5 : 0
            let chew: CGFloat = (act == "feed" && el > 1.4) ? CGFloat(abs(sin(el * 12))) * -3 : 0
            let sway: CGFloat = act == "pet" ? CGFloat(sin(el * 7)) * 2 : 0
            let _ = (bob += chew + beat)
            Group {
                if pet.isAtlas {
                    let clip = Pet.atlasClip(mood: mood, sleeping: sleeping, action: act)
                    AtlasFrameView(pet: pet, row: clip.0, frame: Int(t * clip.2) % clip.1, scale: scale)
                } else {
                    SpriteCanvas(mood: happy ? "done" : mood, pet: pet, px: px, t: t, sleeping: sleeping && !happy, blush: act == "pet")
                }
            }
            .opacity(sleeping && !happy ? 0.85 : 1)
            .offset(x: sway, y: bob)
            .overlay(alignment: .topLeading) {
                ZStack(alignment: .topLeading) {
                    if sleeping && !happy {
                        ForEach(0..<3, id: \.self) { i in
                            let p = rise(t, i, 3, speed: 0.35)
                            Text(i == 1 ? "Z" : "z").font(.system(size: 9 + CGFloat(p) * 8, weight: .bold, design: .rounded))
                                .foregroundStyle(.secondary).opacity(1 - p)
                                .offset(x: sz.width * 0.72 + CGFloat(p) * 12, y: -CGFloat(p) * sz.height * 0.55)
                        }
                    }
                    if listening && !sleeping && !happy {
                        ForEach(0..<3, id: \.self) { i in
                            let p = rise(t, i, 3, speed: 0.5)
                            Text(i % 2 == 0 ? "♪" : "♫").font(.system(size: 11 + CGFloat(i) * 2, weight: .bold)).foregroundStyle(T.accent).opacity(1 - p)
                                .offset(x: -6 - CGFloat(i) * 4 + CGFloat(sin(p * 6)) * 4, y: sz.height * 0.3 - CGFloat(p) * sz.height * 0.6)
                        }
                    }
                    if act == "pet" {
                        ForEach(0..<4, id: \.self) { i in
                            let p = rise(t, i, 4, speed: 0.8)
                            Text("❤️").font(.system(size: 11 + CGFloat(i % 2) * 4)).opacity(1 - p)
                                .offset(x: sz.width * (0.15 + 0.2 * CGFloat(i)), y: -CGFloat(p) * sz.height * 0.5 + 4)
                        }
                    }
                    if act == "feed" {
                        let p = min(el / 1.4, 1)
                        if p < 1 {
                            Text("🍙").font(.system(size: 20 - CGFloat(p) * 8))
                                .offset(x: sz.width * (1.15 - 0.7 * CGFloat(p)), y: sz.height * (-0.3 + 0.9 * CGFloat(p)))
                        } else {
                            Text("✨").font(.system(size: 10)).opacity(abs(sin(el * 6)))
                                .offset(x: sz.width * 0.75, y: sz.height * 0.45)
                        }
                    }
                    if !happy, !sleeping || true, let b = badge {
                        Text(b).font(.system(size: 14)).offset(x: sz.width - 8, y: -4)
                    }
                }.frame(width: sz.width, height: sz.height, alignment: .topLeading).allowsHitTesting(false)
            }
        }
        .frame(width: sz.width + 24, height: sz.height + 18)
    }
}

// MARK: - Interface

func relative(_ ms: Double) -> String {
    let f = RelativeDateTimeFormatter()
    f.locale = Locale(identifier: Lang.current == "pt" ? "pt_BR" : "en_US")
    f.unitsStyle = .short
    return f.localizedString(for: Date(timeIntervalSince1970: ms / 1000), relativeTo: Date())
}

func money(_ v: Double?) -> String { v.map { String(format: "$%.2f", $0) } ?? "—" }

struct BuddyView: View {
    @ObservedObject var m: Model
    @ObservedObject var tama = Tama.shared
    @ObservedObject var music = Music.shared
    @FocusState var focused: Bool
    @FocusState var searchFocus: Bool
    @State var atBottom = true
    @State var showCtx = false
    @State var addingSection = false
    @State var newSectionName = ""
    @State var newSectionFor: Chat?
    @State var renamingSection = false
    @State var renameSectionOld = ""
    @State var renameSectionText = ""
    @State var renameID: String?
    @State var renameText = ""
    @FocusState var renameFocus: Bool
    @State var dropTargeted = false
    @State var searchOpen = false
    @State var query = ""
    @State var matchPos = 0

    var matches: [UUID] {
        let q = query.trimmingCharacters(in: .whitespaces)
        if q.isEmpty { return [] }
        return m.messages.filter { $0.role != "tool" && $0.text.range(of: q, options: [.caseInsensitive, .diacriticInsensitive]) != nil }.map { $0.id }
    }

    var title: String {
        switch m.effectiveMood {
        case "working": return tr("Trabalhando")
        case "done": return "Pronto"
        case "attention": return tr("Precisa de você")
        case "error": return "Erro"
        default: return tr("Descansando")
        }
    }

    func permView(_ r: PermRequest, compact: Bool) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "hand.raised.fill").foregroundStyle(moodColor("attention"))
                Text("Pedido de permissão").font(.system(size: 12, weight: .semibold))
                Spacer()
                if m.pending.count > 1 { Text("+\(m.pending.count - 1)").font(.system(size: 11)).foregroundStyle(.secondary) }
            }
            if let t = m.chats.first(where: { !r.sid.isEmpty && $0.id == r.sid })?.title ?? m.live.first(where: { !r.sid.isEmpty && $0.id == r.sid })?.title {
                Text(shorten(t, 60)).font(.system(size: 13, weight: .semibold)).lineLimit(1)
            }
            Text("\(r.tool)" + (r.cwd.isEmpty ? "" : " · " + (r.cwd as NSString).lastPathComponent))
                .font(.system(size: 11, weight: .medium)).foregroundStyle(.secondary)
            ScrollView {
                Text(r.summary).font(.system(size: 11, design: .monospaced))
                    .frame(maxWidth: .infinity, alignment: .leading).textSelection(.enabled)
            }
            .frame(maxHeight: compact ? 90 : 110)
            .padding(8).background(T.code, in: RoundedRectangle(cornerRadius: 8))
            HStack {
                Spacer()
                Button("Negar") { m.decide(r, allow: false) }.buttonStyle(.bordered)
                Button("Aprovar") { m.decide(r, allow: true) }.buttonStyle(.borderedProminent)
            }
        }
        .padding(12)
        .background(T.bg, in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(moodColor("attention").opacity(0.7)))
        .frame(width: compact ? 360 : nil)
    }

    var bubble: some View {
        Group {
            if let r = m.pending.first { permView(r, compact: true) }
            else if !m.live.isEmpty { liveBubbles }
            else { plainBubble }
        }
    }

    var liveBubbles: some View {
        VStack(alignment: .trailing, spacing: 6) {
            ForEach(m.live) { s in
                HStack(spacing: 8) {
                    Circle().fill(moodColor(s.mood)).frame(width: 8, height: 8)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(s.title).font(.system(size: 10, weight: .semibold)).foregroundStyle(.secondary).lineLimit(1)
                        Text(s.text.isEmpty ? "—" : s.text).font(.system(size: 12, weight: .medium)).lineLimit(1)
                    }
                }
                .frame(maxWidth: 270, alignment: .leading)
                .padding(.horizontal, 12).padding(.vertical, 7)
                .background(T.bg, in: RoundedRectangle(cornerRadius: 14))
                .overlay(RoundedRectangle(cornerRadius: 14).stroke(T.line))
                .onTapGesture { m.expanded = true }
            }
        }
    }

    var plainBubble: some View {
        HStack(spacing: 8) {
            Circle().fill(moodColor(m.effectiveMood)).frame(width: 8, height: 8)
            Text(m.text.isEmpty ? title : m.text).font(.system(size: 12, weight: .medium)).lineLimit(2)
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
        .background(T.bg, in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(T.line))
        .onTapGesture { m.expanded = true }
    }

    var chatTitle: some View {
        HStack(spacing: 8) {
            Button { m.back() } label: { Image(systemName: "chevron.left") }.buttonStyle(.plain).help("Voltar à lista")
            Text(m.current?.title ?? "")
                .font(.system(size: 13, weight: .semibold)).lineLimit(1)
                .contextMenu { if let c = m.current, !c.id.isEmpty { Button(tr("Renomear…")) { m.back(); renameText = c.title; renameID = c.id } } }
            Spacer()
            if let c = m.current, c.cost != nil {
                Text(money(c.cost)).font(.system(size: 11)).foregroundStyle(.secondary).help("Custo desta conversa")
            }
            Button { toggleSearch() } label: { Image(systemName: "magnifyingglass") }
                .buttonStyle(.plain).help(tr("Buscar no chat  (⌘F)"))
        }
    }

    func toggleSearch() {
        searchOpen.toggle()
        if searchOpen { searchFocus = true } else { query = ""; matchPos = 0; focused = true }
    }

    func gotoMatch(_ step: Int, _ proxy: ScrollViewProxy) {
        let ids = matches
        guard !ids.isEmpty else { return }
        matchPos = ((matchPos + step) % ids.count + ids.count) % ids.count
        withAnimation { proxy.scrollTo(ids[matchPos], anchor: .center) }
    }

    func searchBar(_ proxy: ScrollViewProxy) -> some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary).font(.system(size: 11))
            TextField(tr("Buscar no chat…"), text: $query).textFieldStyle(.plain).focused($searchFocus)
                .onSubmit { gotoMatch(1, proxy) }
                .onChange(of: query) { matchPos = 0; if let f = matches.first { proxy.scrollTo(f, anchor: .center) } }
            if !query.isEmpty {
                Text(matches.isEmpty ? tr("Nada") : "\(min(matchPos, matches.count - 1) + 1)/\(matches.count)")
                    .font(.system(size: 10)).foregroundStyle(.secondary)
            }
            Button { gotoMatch(-1, proxy) } label: { Image(systemName: "chevron.up") }.buttonStyle(.plain).disabled(matches.isEmpty)
            Button { gotoMatch(1, proxy) } label: { Image(systemName: "chevron.down") }.buttonStyle(.plain).disabled(matches.isEmpty)
            Button { toggleSearch() } label: { Image(systemName: "xmark.circle.fill") }.buttonStyle(.plain).foregroundStyle(.secondary)
        }
        .font(.system(size: 12))
        .padding(.horizontal, 8).padding(.vertical, 5)
        .background(T.surface, in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(T.line))
    }

    func renameRow(_ c: Chat) -> some View {
        HStack(spacing: 6) {
            Image(systemName: "pencil").foregroundStyle(T.accent)
            TextField(c.title, text: $renameText).textFieldStyle(.plain).font(.system(size: 13, weight: .medium))
                .focused($renameFocus)
                .onSubmit { m.rename(c, to: renameText); renameID = nil }
                .onExitCommand { renameID = nil }
            Button { m.rename(c, to: renameText); renameID = nil } label: { Image(systemName: "checkmark.circle.fill") }.buttonStyle(.plain).foregroundStyle(T.accent)
        }
        .padding(10).background(T.surface, in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(T.accent))
        .onAppear { renameFocus = true }
    }

    func chatRow(_ c: Chat) -> some View {
        Group {
            if renameID == c.id { renameRow(c) } else {
                Button { m.open(c) } label: {
                    let st = m.chatState(c)
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 6) {
                            if let st { Circle().fill(st == "wait" ? Color(red: 1, green: 0.8, blue: 0.2) : moodColor("working")).frame(width: 8, height: 8) }
                            Text(c.title).font(.system(size: 13, weight: .medium)).lineLimit(1)
                            if st == "wait" {
                                Spacer()
                                Text(tr("Aguardando você")).font(.system(size: 10, weight: .semibold)).foregroundStyle(.black)
                                    .padding(.horizontal, 7).padding(.vertical, 2).background(Color(red: 1, green: 0.8, blue: 0.2), in: Capsule())
                            } else if st == "work" {
                                Spacer(); Text(tr("Trabalhando…")).font(.system(size: 10)).foregroundStyle(moodColor("working"))
                            }
                        }
                        HStack(spacing: 6) {
                            Text(relative(c.lastFocused))
                            Text("·")
                            Text((c.cwd as NSString).lastPathComponent).lineLimit(1)
                            Spacer()
                            Text(money(c.cost))
                        }
                        .font(.system(size: 11)).foregroundStyle(.secondary)
                    }
                    .padding(10).frame(maxWidth: .infinity, alignment: .leading)
                    .background(T.surface, in: RoundedRectangle(cornerRadius: 10))
                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(st == "wait" ? Color(red: 1, green: 0.8, blue: 0.2) : (st == "work" ? moodColor("working").opacity(0.5) : .clear), lineWidth: st == "wait" ? 2 : 1))
                }
                .buttonStyle(.plain)
                .contextMenu {
                    Menu(tr("Mover para")) {
                        ForEach(m.sections, id: \.self) { sct in Button(sct) { m.move(c, to: sct) } }
                        Button(tr("Geral")) { m.move(c, to: "") }
                        Divider()
                        Button(tr("Nova seção…")) { newSectionFor = c; newSectionName = ""; addingSection = true }
                    }
                    Button(tr("Renomear…")) { renameText = c.title; renameID = c.id }
                    Button(m.archived.contains(c.id) ? tr("Mostrar") : tr("Ocultar")) { m.toggleArchive(c) }
                }
            }
        }
    }

    func sectionHeader(_ name: String, count: Int) -> some View {
        let isGeneral = name.isEmpty
        let key = isGeneral ? "Geral" : name
        return HStack(spacing: 5) {
            Image(systemName: m.collapsed.contains(key) ? "chevron.right" : "chevron.down").font(.system(size: 9, weight: .semibold)).frame(width: 10)
            if name == "Fixados" { Image(systemName: "pin.fill").font(.system(size: 10)) }
            Text(isGeneral ? tr("Geral") : (name == "Fixados" ? tr(name) : name)).font(.system(size: 11, weight: .semibold))
            Text("\(count)").font(.system(size: 10)).foregroundStyle(.tertiary)
            Spacer()
        }
        .foregroundStyle(.secondary).padding(.horizontal, 4).padding(.top, 4)
        .contentShape(Rectangle())
        .onTapGesture { m.toggleCollapse(key) }
        .contextMenu {
            if !isGeneral {
                Button(tr("Renomear seção…")) { renameSectionOld = name; renameSectionText = name; renamingSection = true }
                Button(tr("Excluir seção"), role: .destructive) { m.deleteSection(name) }
            }
        }
    }

    var list: some View {
        VStack(spacing: 8) {
            if m.chats.isEmpty { Text("Nenhum chat encontrado.").font(.system(size: 12)).foregroundStyle(.secondary) }
            if m.showArchived {
                ForEach(m.chats) { chatRow($0) }
            } else {
                ForEach(m.sections + [""], id: \.self) { sct in
                    let items = m.chats.filter { m.sectionOf($0) == sct }
                    if !items.isEmpty || (!sct.isEmpty) {
                        sectionHeader(sct, count: items.count)
                        if !m.collapsed.contains(sct.isEmpty ? "Geral" : sct) {
                            ForEach(items) { chatRow($0) }
                        }
                    }
                }
            }
            HStack {
                if !m.showArchived {
                    Button { newSectionFor = nil; newSectionName = ""; addingSection = true } label: {
                        Label(tr("Nova seção"), systemImage: "plus").font(.system(size: 11)).foregroundStyle(.secondary)
                    }.buttonStyle(.plain)
                }
                Spacer()
                if m.archivedCount > 0 || m.showArchived {
                    Button { m.showArchived.toggle(); m.applyChatFilter() } label: {
                        Text(m.showArchived ? tr("← Voltar aos chats") : trf("Ocultos (%lld)", m.archivedCount))
                            .font(.system(size: 11)).foregroundStyle(.secondary)
                    }.buttonStyle(.plain)
                }
            }.padding(.top, 4)
            Spacer(minLength: 0)
        }
        .alert(tr("Nova seção"), isPresented: $addingSection) {
            TextField(tr("Nome"), text: $newSectionName)
            Button(tr("Criar")) { m.addSection(newSectionName, moving: newSectionFor) }
            Button(tr("Cancelar"), role: .cancel) {}
        }
        .alert(tr("Renomear seção…"), isPresented: $renamingSection) {
            TextField(tr("Nome"), text: $renameSectionText)
            Button(tr("Salvar")) { m.renameSection(renameSectionOld, to: renameSectionText) }
            Button(tr("Cancelar"), role: .cancel) {}
        }
    }

    var chat: some View {
        VStack(spacing: 8) {
            ScrollViewReader { proxy in
                if searchOpen { searchBar(proxy) }
                ScrollView {
                    LazyVStack(spacing: 8) {
                        if m.messages.isEmpty && !m.busy {
                            Text(m.current?.id.isEmpty == true ? tr("Escreva para começar.") : tr("Carregando…"))
                                .font(.system(size: 12)).foregroundStyle(.secondary)
                        }
                        ForEach(m.messages) { msg in
                            if msg.role == "tool" {
                                HStack(spacing: 6) {
                                    Image(systemName: "wrench.and.screwdriver").font(.system(size: 9))
                                    Text(msg.text).font(.system(size: 11, design: .monospaced)).lineLimit(2)
                                    Spacer(minLength: 0)
                                }
                                .foregroundStyle(.secondary).padding(.horizontal, 6).id(msg.id)
                            } else if msg.role == "thinking" {
                                HStack(alignment: .top, spacing: 6) {
                                    Image(systemName: "brain").font(.system(size: 10))
                                    Text(msg.text).font(.system(size: 11).italic()).lineLimit(6)
                                    Spacer(minLength: 0)
                                }
                                .foregroundStyle(.tertiary).padding(.horizontal, 6).id(msg.id)
                            } else {
                            VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                if msg.role == "user" { Spacer(minLength: 40) }
                                MarkdownView(text: msg.text)
                                    .padding(8)
                                    .background(msg.role == "user" ? Color.accentColor.opacity(0.25) : T.surface, in: RoundedRectangle(cornerRadius: 10))
                                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(
                                        matches.contains(msg.id) ? (matches.indices.contains(matchPos) && matches[matchPos] == msg.id ? Color.accentColor : Color.accentColor.opacity(0.35)) : .clear,
                                        lineWidth: matches.indices.contains(matchPos) && matches[matchPos] == msg.id ? 2 : 1))
                                if msg.role != "user" { Spacer(minLength: 40) }
                            }
                            if msg.role == "assistant" {
                                let files = mentionedFiles(msg.text)
                                if !files.isEmpty {
                                    HStack(spacing: 6) {
                                        ForEach(files, id: \.self) { f in
                                            Button { m.files.showFile(f); m.tab = "files"; m.expanded = true } label: {
                                                Label((f as NSString).lastPathComponent, systemImage: ["html", "htm"].contains((f as NSString).pathExtension.lowercased()) ? "safari" : "doc.richtext")
                                                    .font(.system(size: 11)).lineLimit(1)
                                                    .padding(.horizontal, 8).padding(.vertical, 3)
                                                    .background(T.surface, in: Capsule()).overlay(Capsule().stroke(T.line))
                                            }.buttonStyle(.plain).help(tr("Ver no Explorer") + ": " + f)
                                        }
                                        Spacer(minLength: 0)
                                    }.padding(.leading, 4)
                                }
                            }
                            }.id(msg.id)
                            }
                        }
                        if m.busy || m.externalWorking {
                            HStack(spacing: 6) {
                                ProgressView().controlSize(.small)
                                Text(m.busy ? m.activity : tr("Claude está trabalhando…")).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
                            }.frame(maxWidth: .infinity, alignment: .leading).id("busy")
                        }
                        Color.clear.frame(height: 1).id("end")
                            .onAppear { atBottom = true }
                            .onDisappear { atBottom = false }
                    }
                }
                .overlay(alignment: .bottomTrailing) {
                    if !atBottom {
                        Button { withAnimation { proxy.scrollTo("end", anchor: .bottom) } } label: {
                            Image(systemName: "arrow.down").font(.system(size: 12, weight: .semibold))
                                .frame(width: 28, height: 28)
                                .background(T.surface, in: Circle())
                                .overlay(Circle().stroke(T.line))
                                .shadow(color: .black.opacity(0.25), radius: 3, y: 1)
                        }
                        .buttonStyle(.plain).padding(8).help(tr("Ir para o fim"))
                        .transition(.opacity)
                    }
                }
                .onChange(of: m.chatFind) { if m.current != nil { toggleSearch() } }
                .onChange(of: m.messages) { if (atBottom || m.busy || m.externalWorking), let l = m.messages.last { proxy.scrollTo(l.id, anchor: .bottom) } }
                .onChange(of: m.activity) { if m.busy { proxy.scrollTo("busy", anchor: .bottom) } }
            }
            composer
            .onAppear { focused = true }
        }
        .onDrop(of: [.fileURL], isTargeted: $dropTargeted) { providers in
            for p in providers {
                p.loadItem(forTypeIdentifier: "public.file-url", options: nil) { item, _ in
                    var url: URL?
                    if let d = item as? Data { url = URL(dataRepresentation: d, relativeTo: nil) }
                    else if let u = item as? URL { url = u }
                    if let u = url { DispatchQueue.main.async { if !m.attachments.contains(u.path) { m.attachments.append(u.path) } } }
                }
            }
            return true
        }
        .overlay {
            if dropTargeted {
                RoundedRectangle(cornerRadius: 12).stroke(T.accent, style: StrokeStyle(lineWidth: 2, dash: [6]))
                    .background(T.accent.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
                    .overlay(Text(tr("Solte para anexar")).font(.system(size: 13, weight: .medium)).foregroundStyle(T.accent))
                    .allowsHitTesting(false)
            }
        }
    }

    var composer: some View {
        VStack(alignment: .leading, spacing: 6) {
            if !m.attachments.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(m.attachments, id: \.self) { p in
                            HStack(spacing: 4) {
                                Image(systemName: "paperclip").font(.system(size: 9))
                                Text((p as NSString).lastPathComponent).font(.system(size: 10)).lineLimit(1)
                                Button { m.attachments.removeAll { $0 == p } } label: { Image(systemName: "xmark") }.buttonStyle(.plain).font(.system(size: 8))
                            }
                            .padding(.horizontal, 7).padding(.vertical, 3)
                            .background(T.line, in: Capsule())
                        }
                    }
                }
            }
            TextField("Mensagem…", text: $m.input, axis: .vertical)
                .lineLimit(1...5).textFieldStyle(.plain)
                .focused($focused)
                .onSubmit { m.send() }
                .disabled(m.busy)
                .padding(.horizontal, 4)
            HStack(spacing: 8) {
                Menu {
                    Button("Adicionar arquivos ou fotos…") { m.addAttachments(folder: false) }
                    Button("Adicionar pasta…") { m.addAttachments(folder: true) }
                    Menu("Comandos") {
                        let names = m.commandNames()
                        if names.isEmpty { Text("Nenhum encontrado") }
                        ForEach(names, id: \.self) { n in Button("/" + n) { m.input = "/" + n + " " + m.input; focused = true } }
                    }
                    Menu("Skills") {
                        let names = m.skillNames()
                        if names.isEmpty { Text("Nenhum encontrado") }
                        ForEach(names, id: \.self) { n in Button("/" + n) { m.input = "/" + n + " " + m.input; focused = true } }
                    }
                } label: { Image(systemName: "plus").font(.system(size: 13, weight: .medium)).frame(width: 22, height: 22) }
                    .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                Menu {
                    Button("Padrão") { m.setModel("") }
                    Button("Opus") { m.setModel("opus") }
                    Button("Sonnet") { m.setModel("sonnet") }
                    Button("Haiku") { m.setModel("haiku") }
                } label: { Text(m.modelChoice.isEmpty && !m.ctxModel.isEmpty ? prettyModel(m.ctxModel) : m.modelLabel).font(.system(size: 11)) }
                    .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                Menu {
                    ForEach(["low", "medium", "high", "xhigh", "max"], id: \.self) { e in Button(e.capitalized) { m.setEffort(e) } }
                } label: { Text(m.effortLabel).font(.system(size: 11)).foregroundStyle(.secondary) }
                    .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                Spacer()
                if m.ctxTokens > 0 {
                    let frac = min(Double(m.ctxTokens) / Double(m.ctxLimit), 1)
                    Button { showCtx.toggle() } label: {
                        HStack(spacing: 4) {
                            ZStack {
                                Circle().stroke(T.line, lineWidth: 2.5)
                                Circle().trim(from: 0, to: frac).stroke(frac > 0.85 ? Color.red : (frac > 0.6 ? Color.orange : Color.blue), style: StrokeStyle(lineWidth: 2.5, lineCap: .round)).rotationEffect(.degrees(-90))
                            }.frame(width: 16, height: 16)
                            Text("\(Int(frac * 100))%").font(.system(size: 10)).foregroundStyle(.secondary)
                        }.contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help(trf("Contexto: %lldk de %lldk tokens (%lld%%)", m.ctxTokens / 1000, m.ctxLimit / 1000, Int(frac * 100)))
                    .popover(isPresented: $showCtx, arrowEdge: .top) {
                        VStack(alignment: .leading, spacing: 8) {
                            Text(tr("Janela de contexto")).font(.system(size: 12, weight: .semibold))
                            Text(trf("%lldk de %lldk tokens (%lld%%)", m.ctxTokens / 1000, m.ctxLimit / 1000, Int(frac * 100)))
                                .font(.system(size: 11)).foregroundStyle(.secondary)
                            Button(tr("Compactar conversa  (/compact)")) { showCtx = false; m.compact() }
                                .buttonStyle(.borderedProminent)
                                .disabled(m.busy || m.current?.id.isEmpty != false)
                        }.padding(12)
                    }
                }
                if m.busy {
                    Button { m.stop() } label: { Image(systemName: "stop.circle.fill").font(.system(size: 22)) }
                        .buttonStyle(.plain).help(tr("Interromper"))
                } else {
                    Button { m.send() } label: { Image(systemName: "arrow.up.circle.fill").font(.system(size: 22)) }
                        .buttonStyle(.plain)
                        .disabled(m.input.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
        .padding(10)
        .background(T.surface, in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(T.line))
    }


    func bar(_ label: String, _ v: Double?, _ reset: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(label); Spacer()
                Text(v.map { "\(Int($0))%" + (reset.isEmpty ? "" : " · \(reset)") } ?? "—")
            }.font(.system(size: 10)).foregroundStyle(.secondary)
            ProgressView(value: min(max((v ?? 0) / 100, 0), 1)).tint(.blue)
        }
    }

    var footer: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Limites do plano").font(.system(size: 10, weight: .semibold)).foregroundStyle(.secondary)
                Spacer()
                if m.usageAt > 0 { Text(tr("atualizado") + " " + relative(m.usageAt * 1000)).font(.system(size: 10)).foregroundStyle(.tertiary) }
                Button { m.usageAt = 0; m.refreshUsage() } label: {
                    Image(systemName: "arrow.clockwise").font(.system(size: 10))
                }.buttonStyle(.plain).disabled(m.usageLoading).help("Atualizar limites")
            }
            if m.usage5 != nil || m.usage7 != nil {
                HStack(spacing: 14) {
                    bar(tr("5 horas"), m.usageExpired(m.reset5At) ? 0 : m.usage5, m.reset5)
                    bar(tr("Semanal"), m.usageExpired(m.reset7At) ? 0 : m.usage7, m.reset7)
                }
            } else {
                Text(m.usageLoading ? tr("Lendo limites…") : tr("Limites indisponíveis. Toque em atualizar."))
                    .font(.system(size: 10)).foregroundStyle(.tertiary)
            }
        }
    }

    var settingsMenu: some View {
        Menu {
            Section(tr("Aparência")) {
                Picker("", selection: Binding(get: { m.appearance }, set: { m.setAppearance($0) })) {
                    Text("Sistema").tag("system")
                    Text("Claro").tag("light")
                    Text("Escuro").tag("dark")
                }.pickerStyle(.inline).labelsHidden()
            }
            Toggle(tr("Recolher ao clicar fora"), isOn: Binding(get: { m.autoCollapse }, set: { m.autoCollapse = $0; UserDefaults.standard.set($0, forKey: "autoCollapse") }))
            Section(tr("Modo")) {
                Picker("", selection: Binding(get: { m.menubar ? "bar" : "float" }, set: { (NSApp.delegate as? AppDelegate)?.setMenubarMode($0 == "bar") })) {
                    Text(tr("Robô flutuante")).tag("float")
                    Text(tr("Só na barra de menus")).tag("bar")
                }.pickerStyle(.inline).labelsHidden()
            }
            Section(tr("Aprovações")) {
                Picker("", selection: Binding(get: { m.autoApprove }, set: { m.setAutoApprove($0) })) {
                    Text(tr("Sempre perguntar")).tag("off")
                    Text(tr("Automático quando o Claude está no modo Auto")).tag("auto")
                    Text(tr("Aprovar sozinho em qualquer modo")).tag("all")
                }.pickerStyle(.inline).labelsHidden()
            }
            Toggle(tr("Notificações"), isOn: Binding(get: { m.notify }, set: { m.notify = $0; UserDefaults.standard.set($0, forKey: "notify") }))
            Button(tr("Mini & Pets…")) { (NSApp.delegate as? AppDelegate)?.showPets() }
            Button(tr("Tokens & uso…")) { (NSApp.delegate as? AppDelegate)?.showStats() }
            Button("Artifacts…") { (NSApp.delegate as? AppDelegate)?.showArtifacts() }
            Button(tr("Testar notificação")) { notifyUser("MahaBuddy", tr("Se você vê o ícone do robô aqui, está tudo certo."), force: true) }
            Button(tr("Atalhos…")) { (NSApp.delegate as? AppDelegate)?.showShortcuts() }
            Button(tr("Restaurar tamanho")) { (NSApp.delegate as? AppDelegate)?.resetSize() }
            Section(tr("Idioma")) {
                Picker("", selection: Binding(get: { m.lang }, set: { m.setLang($0) })) {
                    Text(verbatim: "Português").tag("pt")
                    Text(verbatim: "English").tag("en")
                }.pickerStyle(.inline).labelsHidden()
            }
        } label: { Image(systemName: "gearshape") }
            .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().help(tr("Aparência e idioma"))
    }

    var card: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Circle().fill(moodColor(m.effectiveMood)).frame(width: 9, height: 9)
                Picker("", selection: $m.tab) {
                    Text("Chats").tag("chats")
                    Text("Arquivos").tag("files")
                    Text("Pets").tag("pets")
                    Text("Música").tag("music")
                    Text(tr("Notas")).tag("notes")
                    Text("Dev").tag("dev")
                }.pickerStyle(.segmented).labelsHidden().frame(width: 400)
                Spacer(minLength: 4)
                Button { m.newChat() } label: { Image(systemName: "square.and.pencil") }.buttonStyle(.plain).help("Novo chat")
                Button { m.openClaude() } label: { Image(systemName: "arrow.up.forward.app") }.buttonStyle(.plain).help(tr("Abrir o app do Claude"))
                settingsMenu
                Button { if m.menubar { (NSApp.delegate as? AppDelegate)?.toggle() } else { m.expanded = false } } label: { Image(systemName: m.menubar ? "xmark" : "chevron.down") }.buttonStyle(.plain).help(m.menubar ? tr("Fechar") : tr("Recolher"))
            }
            if let r = m.pending.first { permView(r, compact: false) }
            if m.tab == "files" {
                FilesTab(m: m.files)
            } else if m.tab == "pets" {
                PetsView(m: m)
            } else if m.tab == "notes" {
                NotesTab(m: m)
            } else if m.tab == "dev" {
                DevTab(m: m)
            } else if m.tab == "music" {
                ScrollView { MusicPanel(m: m).padding(.vertical, 4).padding(.trailing, 6) }
            } else {
                if m.current != nil { chatTitle; Divider(); chat } else { ScrollView { list.padding(.bottom, 4) }.frame(maxHeight: .infinity) }
                Divider()
                footer
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(T.bg, in: RoundedRectangle(cornerRadius: 18))
        .overlay(RoundedRectangle(cornerRadius: 18).stroke(T.line))
        .overlay(alignment: m.menubar ? .bottomLeading : .topLeading) {
            ResizeGrip(bottom: m.menubar).frame(width: 22, height: 22)
        }
    }

    var body: some View {
        Group {
            if m.menubar {
                card.padding(10).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
            } else {
                floating
            }
        }
        .tint(T.accent)
        .environment(\.locale, Locale(identifier: m.lang))
        .id(m.lang)
    }

    var floating: some View {
        VStack(alignment: .trailing, spacing: 8) {
            Spacer(minLength: 0)
            if m.expanded { card } else if m.showCare { CareCard(m: m) } else if m.showMusic { MusicCard(m: m) } else if m.showBubble { bubble }
            if let pet = m.pet {
            Sprite(mood: m.effectiveMood, pet: pet, scale: m.petScale, sleeping: tama.sleeping && m.effectiveMood == "idle", action: tama.action, actionAt: tama.actionAt, badge: tama.badge, listening: music.playing)
                .onTapGesture { m.expanded.toggle(); if m.expanded { m.refreshChats() } }
                .contextMenu {
                    Button("Novo chat") { m.newChat() }
                    Button(tr("Ocultar") + "  " + HotKeys.shared.label(1)) { (NSApp.delegate as? AppDelegate)?.toggle() }
                    Button(tr("Cuidar do pet")) { m.showCare.toggle() }
                    Button(tr("Mini & Pets…")) { (NSApp.delegate as? AppDelegate)?.showPets() }
                    Button(tr("Tokens & uso…")) { (NSApp.delegate as? AppDelegate)?.showStats() }
                    Button("Artifacts…") { (NSApp.delegate as? AppDelegate)?.showArtifacts() }
                    Button(tr("Abrir o Explorer") + "  " + HotKeys.shared.label(2)) { m.openExplorer() }
                    Button("Abrir o Claude") { m.openClaude() }
                    Button("Sair do Buddy") { NSApp.terminate(nil) }
                }
            }
            if m.showMini || m.pet == nil { MiniBar(m: m) }
        }
        .padding(10)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
    }
}

// MARK: - Janela flutuante

struct MiniBar: View {
    @ObservedObject var m: Model
    private func item(_ icon: String, _ help: String, tint: Color? = nil, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 13, weight: .medium))
                .foregroundStyle(tint ?? .primary).frame(width: 34, height: 26).contentShape(Rectangle())
        }.buttonStyle(.plain).help(help)
    }
    var body: some View {
        HStack(spacing: 0) {
            item("square.and.pencil", tr("Perguntar rápido") + "  " + HotKeys.shared.label(3)) { (NSApp.delegate as? AppDelegate)?.toggleQuick() }
            Divider().frame(height: 14)
            item(m.dictating ? "waveform.circle.fill" : "waveform", m.dictating ? tr("Parar ditado") : tr("Ditar por voz"), tint: m.dictating ? .red : nil) {
                (NSApp.delegate as? AppDelegate)?.dictateFromMini()
            }
            Divider().frame(height: 14)
            item("music.note", tr("Música & foco"), tint: m.showMusic || Music.shared.playing ? T.accent : nil) { m.showMusic.toggle() }
            Divider().frame(height: 14)
            item(m.showCare ? "heart.fill" : "heart", tr("Cuidar do pet"), tint: m.showCare ? Color(red: 1, green: 0.45, blue: 0.6) : nil) { m.showCare.toggle() }
            Divider().frame(height: 14)
            item(m.expanded ? "chevron.down" : "chevron.up", m.expanded ? tr("Recolher") : tr("Expandir")) {
                m.expanded.toggle(); if m.expanded { m.refreshChats() }
            }
        }
        .padding(.horizontal, 4)
        .background(T.surface, in: Capsule())
        .overlay(Capsule().stroke(T.line))
    }
}

final class FloatingPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

func statusImage(_ mood: String, _ pet: Pet = .robot) -> NSImage {
    if pet.isAtlas, let cg = pet.atlasFrame(row: 0, frame: 0) {
        let img = NSImage(cgImage: cg, size: NSSize(width: 16, height: 17))
        img.isTemplate = false
        return img
    }
    let rows = pet.iconRows
    let px: CGFloat = max(0.8, min(1.5, 15 / CGFloat(rows), 26 / CGFloat(max(pet.cols, 1))))
    let img = NSImage(size: NSSize(width: ceil(CGFloat(pet.cols) * px), height: ceil(CGFloat(rows) * px)), flipped: true) { _ in
        let accent: NSColor
        switch mood {
        case "working": accent = NSColor(red: 0.35, green: 0.85, blue: 0.95, alpha: 1)
        case "done": accent = NSColor(red: 0.35, green: 0.85, blue: 0.45, alpha: 1)
        case "attention": accent = NSColor(red: 1.0, green: 0.8, blue: 0.2, alpha: 1)
        case "error": accent = NSColor(red: 1.0, green: 0.35, blue: 0.35, alpha: 1)
        default: accent = NSColor(white: 0.7, alpha: 1)
        }
        for (y, row) in pet.grid.prefix(rows).enumerated() {
            for (x, ch) in row.enumerated() {
                let c: NSColor? = ch == "L" ? accent : pet.nsColor(ch)
                if let c { c.setFill(); NSRect(x: CGFloat(x) * px, y: CGFloat(y) * px, width: px + 0.2, height: px + 0.2).fill() }
            }
        }
        accent.setFill()
        for (x, y) in pet.eyePixels(mood: mood, phase: 0) where y < rows { NSRect(x: CGFloat(x) * px, y: CGFloat(y) * px, width: px + 0.2, height: px + 0.2).fill() }
        return true
    }
    img.isTemplate = false
    return img
}

final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate, UNUserNotificationCenterDelegate {
    let model = Model()
    var panel: FloatingPanel!
    var statusItem: NSStatusItem!
    var bag = Set<AnyCancellable>()
    var hotKeyRefs: [UInt32: EventHotKeyRef] = [:]
    var shortcutsWindow: NSWindow?
    var statsWindow: NSWindow?
    var lastOtherApp: NSRunningApplication?
    var artifactsWindow: NSWindow?
    var quick: FloatingPanel?
    var lastIconMood = ""
    var hiddenAt = Date.distantPast
    var small: NSSize {
        var h: CGFloat = 292 + CGFloat(model.petScale - 1) * 100
        if !(model.showMini || model.pet == nil) { h -= 36 }
        if model.showCare { h += 225 }
        if model.showMusic { h += 300 }
        return NSSize(width: 320, height: h)
    }
    let permSize = NSSize(width: 400, height: 330)
    let minSize = NSSize(width: 560, height: 420)
    // mesmo tamanho para Chats e Arquivos; o usuário ajusta arrastando o canto
    var big: NSSize { savedSize("sizeFloat", NSSize(width: 760, height: 800)) }
    var barSize: NSSize { savedSize("sizeBar", NSSize(width: 760, height: 640)) }
    func savedSize(_ key: String, _ def: NSSize) -> NSSize {
        let d = UserDefaults.standard
        var w = d.object(forKey: key + "W") as? CGFloat ?? def.width
        var h = d.object(forKey: key + "H") as? CGFloat ?? def.height
        let v = visible
        w = min(max(w, minSize.width), v.width - 20); h = min(max(h, minSize.height), v.height)
        return NSSize(width: w, height: h)
    }
    func curSize() -> NSSize { model.expanded ? big : (model.pending.isEmpty ? small : permSize) }

    func resetSize() {
        let d = UserDefaults.standard
        for k in ["sizeFloatW", "sizeFloatH", "sizeBarW", "sizeBarH"] { d.removeObject(forKey: k) }
        if model.menubar { placeUnderIcon() } else { place(curSize()) }
    }

    /// Chamado pelo canto de arrastar: mantém o canto de ancoragem fixo.
    func resizeDrag(bottom: Bool) {
        let loc = NSEvent.mouseLocation, f = panel.frame, v = visible
        let w = min(max(f.maxX - loc.x, minSize.width), v.width - 20)
        var r: NSRect
        if bottom {   // barra de menus: topo fixo, cresce para baixo
            let h = min(max(f.maxY - loc.y, minSize.height), f.maxY - v.minY)
            r = NSRect(x: f.maxX - w, y: f.maxY - h, width: w, height: h)
        } else {      // flutuante: base fixa, cresce para cima
            let h = min(max(loc.y - f.minY, minSize.height), v.maxY - f.minY)
            r = NSRect(x: f.maxX - w, y: f.minY, width: w, height: h)
        }
        panel.setFrame(r, display: true, animate: false)
    }
    func resizeEnd() {
        let d = UserDefaults.standard, f = panel.frame
        let k = model.menubar ? "sizeBar" : "sizeFloat"
        d.set(f.width, forKey: k + "W"); d.set(f.height, forKey: k + "H")
    }
    var anchor = NSPoint.zero   // canto inferior direito (modo flutuante)

    var visible: NSRect { (panel.screen ?? NSScreen.main)?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900) }

    func place(_ size: NSSize) {
        let v = visible
        var ax = min(max(anchor.x, v.minX + size.width), v.maxX)
        var ay = min(max(anchor.y, v.minY), v.maxY - size.height)
        if ax.isNaN { ax = v.maxX - 20 }; if ay.isNaN { ay = v.minY + 20 }
        panel.setFrame(NSRect(x: ax - size.width, y: ay, width: size.width, height: size.height), display: true, animate: false)
    }

    func placeUnderIcon() {
        let barSize = self.barSize
        guard let b = statusItem.button, let w = b.window,
              w.occlusionState.contains(.visible), statusItem.isVisible,
              NSScreen.screens.contains(where: { $0.frame.contains(NSPoint(x: w.frame.midX, y: w.frame.midY)) }) else {
            // ícone escondido (barra lotada / atrás do notch): abre no canto superior direito
            let v = (NSScreen.main ?? NSScreen.screens[0]).visibleFrame
            panel.setFrame(NSRect(x: v.maxX - barSize.width - 8, y: v.maxY - barSize.height - 4, width: barSize.width, height: barSize.height), display: true, animate: false)
            return
        }
        let r = w.frame
        let v = (w.screen ?? NSScreen.main)?.visibleFrame ?? r
        let x = min(max(r.maxX - barSize.width, v.minX + 4), v.maxX - barSize.width - 4)
        panel.setFrame(NSRect(x: x, y: r.minY - barSize.height - 2, width: barSize.width, height: barSize.height), display: true, animate: false)
    }

    // MARK: mostrar / ocultar

    func toggle() {
        if panel.isVisible {
            hide()
        } else if Date().timeIntervalSince(hiddenAt) > 0.25 {
            show()
        }
    }

    func show() {
        if model.menubar {
            placeUnderIcon()
            model.expanded = true
            model.refreshChats()
            panel.orderFrontRegardless()
            panel.makeKey()
        } else {
            place(curSize())
            panel.orderFrontRegardless()
        }
    }

    func hide() {
        hiddenAt = Date()
        panel.orderOut(nil)
    }

    func setMenubarMode(_ on: Bool) {
        model.menubar = on
        UserDefaults.standard.set(on ? "menubar" : "floating", forKey: "mode")
        panel.orderOut(nil)
        if on { model.expanded = true; show() } else { model.expanded = false; show() }
    }

    @objc func modeFloating() { setMenubarMode(false) }
    @objc func modeMenubar() { setMenubarMode(true) }
    @objc func menuToggle() { toggle() }
    @objc func menuNewChat() { model.newChat(); if !panel.isVisible { show() } }
    @objc func menuOpenClaude() { model.openClaude() }
    @objc func menuOpenExplorer() { model.openExplorer() }
    @objc func menuShortcuts() { showShortcuts() }
    @objc func menuPets() { showPets() }
    @objc func menuStats() { showStats() }
    @objc func menuArtifacts() { showArtifacts() }
    @objc func menuQuit() { NSApp.terminate(nil) }

    func buildMenu() -> NSMenu {
        let m = NSMenu()
        func item(_ t: String, _ a: Selector, on: Bool = false, key: String = "") -> NSMenuItem {
            let i = NSMenuItem(title: t, action: a, keyEquivalent: key); i.target = self; i.state = on ? .on : .off; return i
        }
        m.addItem(item((panel.isVisible ? tr("Ocultar") : tr("Mostrar")) + "  (" + HotKeys.shared.label(1) + ")", #selector(menuToggle)))
        m.addItem(item(tr("Novo chat"), #selector(menuNewChat)))
        m.addItem(.separator())
        m.addItem(item(tr("Robô flutuante"), #selector(modeFloating), on: !model.menubar))
        m.addItem(item(tr("Só na barra de menus"), #selector(modeMenubar), on: model.menubar))
        m.addItem(.separator())
        m.addItem(item(tr("Abrir o Explorer") + "  (" + HotKeys.shared.label(2) + ")", #selector(menuOpenExplorer)))
        m.addItem(item(tr("Mini & Pets…"), #selector(menuPets)))
        m.addItem(item(tr("Tokens & uso…"), #selector(menuStats)))
        m.addItem(item("Artifacts…", #selector(menuArtifacts)))
        m.addItem(item(tr("Atalhos…"), #selector(menuShortcuts)))
        m.addItem(item(tr("Abrir o Claude"), #selector(menuOpenClaude)))
        m.addItem(item(tr("Sair do Buddy"), #selector(menuQuit)))
        return m
    }

    @objc func statusClicked(_ sender: NSStatusBarButton) {
        if NSApp.currentEvent?.type == .rightMouseUp {
            statusItem.menu = buildMenu()
            sender.performClick(nil)
            statusItem.menu = nil
        } else {
            toggle()
        }
    }

    // MARK: ciclo de vida

    func applicationDidFinishLaunching(_ n: Notification) {
        NSApp.setActivationPolicy(.accessory)
        model.applyAppearance()
        try? Lang.current.write(toFile: NSHomeDirectory() + "/.claude/buddy/lang", atomically: true, encoding: .utf8)
        let d = UserDefaults.standard
        let v = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        anchor = NSPoint(x: d.object(forKey: "anchorX2") as? CGFloat ?? v.maxX - 20,
                         y: d.object(forKey: "anchorY2") as? CGFloat ?? v.minY + 20)
        panel = FloatingPanel(contentRect: NSRect(origin: .zero, size: small),
                              styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isFloatingPanel = true
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = false
        panel.isMovableByWindowBackground = true
        panel.hidesOnDeactivate = false
        panel.delegate = self
        let host = NSHostingView(rootView: BuddyView(m: model))
        host.sizingOptions = []
        panel.contentView = host

        // ícone na barra de menus (sempre presente: avisa mesmo com o robô oculto)
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.button?.image = statusImage("idle")
        statusItem.button?.target = self
        statusItem.button?.action = #selector(statusClicked(_:))
        statusItem.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])

        if model.menubar { model.expanded = false } else { place(small); panel.orderFrontRegardless() }
        model.start()

        Publishers.Merge3(model.$petID.map { _ in () }, model.$petHues.map { _ in () }, model.$petAcc.map { _ in () }).dropFirst(3).receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.lastIconMood = "" }.store(in: &bag)
        Publishers.Merge4(model.$petScale.map { _ in () }, model.$showMini.map { _ in () }, model.$showCare.map { _ in () }, model.$showMusic.map { _ in () }).dropFirst(4).receive(on: DispatchQueue.main)
            .sink { [weak self] _ in guard let self, !self.model.menubar, self.panel.isVisible, !self.model.expanded else { return }; self.place(self.curSize()) }.store(in: &bag)
        model.$expanded.removeDuplicates().receive(on: DispatchQueue.main).sink { [weak self] exp in
            guard let self, !self.model.menubar, self.panel.isVisible else { return }
            self.place(exp ? self.big : self.small)
            if exp { self.panel.makeKey() }
        }.store(in: &bag)

        model.$pending.receive(on: DispatchQueue.main).sink { [weak self] p in
            guard let self else { return }
            if !p.isEmpty && !self.panel.isVisible { self.show() }
            else if !self.model.menubar && self.panel.isVisible { self.place(self.curSize()) }
        }.store(in: &bag)

        model.$now.receive(on: DispatchQueue.main).sink { [weak self] _ in
            guard let self else { return }
            let mood = self.model.effectiveMood
            if mood != self.lastIconMood { self.lastIconMood = mood; self.statusItem.button?.image = statusImage(mood, self.model.pet ?? .robot) }
        }.store(in: &bag)

        model.$tab.removeDuplicates().receive(on: DispatchQueue.main).sink { [weak self] _ in
            guard let self, self.panel.isVisible else { return }
            if self.model.menubar { self.placeUnderIcon() } else { self.place(self.curSize()) }
        }.store(in: &bag)

        NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            DispatchQueue.main.async {
                guard let self, self.model.autoCollapse, !self.model.menubar, self.model.expanded, self.panel.isVisible else { return }
                if !self.panel.frame.contains(NSEvent.mouseLocation) { self.model.expanded = false }
            }
        }

        let nc = UNUserNotificationCenter.current()
        nc.delegate = self
        nc.requestAuthorization(options: [.alert, .sound]) { _, _ in }
        NSApp.servicesProvider = self
        NSUpdateDynamicServices()

        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
            guard let self else { return }
            let w = self.statusItem.button?.window
            blog("statusItem visible=\(self.statusItem.isVisible) frame=\(String(describing: w?.frame)) occ=\(String(describing: w?.occlusionState.contains(.visible))) img=\(self.statusItem.button?.image != nil)")
        }
        // modo barra de menus sem ícone visível (barra lotada / escondido): volta ao robô flutuante
        if model.menubar {
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) { [weak self] in
                guard let self, self.model.menubar else { return }
                var ok = false
                if let w = self.statusItem.button?.window {
                    ok = w.occlusionState.contains(.visible) && NSScreen.screens.contains(where: { $0.frame.contains(NSPoint(x: w.frame.midX, y: w.frame.midY)) })
                }
                if !ok { blog("ícone da barra invisível: voltando ao modo flutuante"); self.setMenubarMode(false) }
            }
        }

        explorerCompact = true
        buildMainMenu()
        registerHotKey()
        lastOtherApp = NSWorkspace.shared.frontmostApplication.flatMap { $0.bundleIdentifier == Bundle.main.bundleIdentifier ? nil : $0 }
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] n in
            if let a = n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication, a.bundleIdentifier != Bundle.main.bundleIdentifier { self?.lastOtherApp = a }
        }
    }

    func registerHotKey() {
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let s1 = InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
            var hk = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil, MemoryLayout<EventHotKeyID>.size, nil, &hk)
            let which = hk.id
            DispatchQueue.main.async {
                let d = NSApp.delegate as? AppDelegate
                if which == 2 { d?.toggleFiles() } else if which == 3 { d?.toggleQuick() } else if which == 4 { d?.askAboutSelection() } else if which == 5 { d?.quickNote() } else if which == 6 { Shot.capture() } else { d?.toggle() }
            }
            return noErr
        }, 1, &spec, nil, nil)
        blog("install=\(s1)")
        _ = reregisterHotKeys()
    }

    /// (Re)registers every shortcut from the store. Returns false if any failed.
    @discardableResult func reregisterHotKeys() -> Bool {
        for (_, r) in hotKeyRefs { UnregisterEventHotKey(r) }
        hotKeyRefs = [:]
        var ok = true
        for a in HotKeys.actions {
            guard let sp = HotKeys.shared.specs[a.id] else { continue }
            var ref: EventHotKeyRef?
            let st = RegisterEventHotKey(sp.code, sp.mods, EventHotKeyID(signature: OSType(0x42554459), id: a.id), GetApplicationEventTarget(), 0, &ref)
            if st == noErr, let ref { hotKeyRefs[a.id] = ref } else { ok = false; blog("hotkey \(a.id) falhou: \(st)") }
        }
        return ok
    }

    /// After Approve/Deny: give the keyboard and pointer focus back to the app the user was working in.
    func restoreFocus() {
        NSCursor.arrow.set()
        panel.invalidateCursorRects(for: panel.contentView ?? NSView())
        if panel.isKeyWindow { panel.resignKey() }
        if let app = lastOtherApp, !app.isTerminated { app.activate() }
    }

    func showArtifacts() {
        if let w = artifactsWindow { w.makeKeyAndOrderFront(nil); NSApp.activate(ignoringOtherApps: true); StatsStore.shared.scan(); return }
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 700, height: 560), styleMask: styleWindowMask(), backing: .buffered, defer: false)
        w.title = "Artifacts"; w.isReleasedWhenClosed = false; w.minSize = NSSize(width: 520, height: 400)
        w.contentView = NSHostingView(rootView: ArtifactsView(m: model))
        w.center(); w.makeKeyAndOrderFront(nil); NSApp.activate(ignoringOtherApps: true)
        artifactsWindow = w
        StatsStore.shared.scan()
    }

    func showStats() {
        if let w = statsWindow { w.makeKeyAndOrderFront(nil); NSApp.activate(ignoringOtherApps: true); StatsStore.shared.scan(); return }
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 760, height: 720), styleMask: styleWindowMask(), backing: .buffered, defer: false)
        w.title = tr("Tokens & uso"); w.isReleasedWhenClosed = false; w.minSize = NSSize(width: 560, height: 520)
        w.contentView = NSHostingView(rootView: StatsView(m: model))
        w.center(); w.makeKeyAndOrderFront(nil); NSApp.activate(ignoringOtherApps: true)
        statsWindow = w
        StatsStore.shared.scan()
    }
    func styleWindowMask() -> NSWindow.StyleMask { [.titled, .closable, .resizable] }

    func quickNote() {
        model.tab = "notes"; model.expanded = true
        model.pendingQuickNote = true
        ensureVisible()
    }

    func showPets() {
        model.tab = "pets"; model.expanded = true
        model.reloadPets()
        ensureVisible()
    }

    /// "Criar pet": installs the create-pet skill if missing and opens a chat with the prompt.
    func createPet() {
        let dir = NSHomeDirectory() + "/.claude/skills/create-pet"
        if !FileManager.default.fileExists(atPath: dir + "/SKILL.md"), let src = Bundle.main.resourceURL?.appendingPathComponent("skills/create-pet/SKILL.md") {
            try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
            try? FileManager.default.copyItem(at: src, to: URL(fileURLWithPath: dir + "/SKILL.md"))
        }
        model.reloadPets()
        model.petIDsBefore = Set(model.pets.map { $0.id })
        model.tab = "chats"
        model.newChat()
        model.input = "Pets\n" + (Lang.current == "pt" ? "Use sua skill create-pet para criar e selecionar um pet baseado no que você sabe sobre mim" : "Use your create-pet skill to create and select a pet based on what you know about me")
        model.send()
        ensureVisible()
    }

    func showShortcuts() {
        if let w = shortcutsWindow { w.makeKeyAndOrderFront(nil); NSApp.activate(ignoringOtherApps: true); return }
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 420, height: 260), styleMask: [.titled, .closable], backing: .buffered, defer: false)
        w.title = tr("Atalhos"); w.isReleasedWhenClosed = false; w.level = .floating
        w.contentView = NSHostingView(rootView: ShortcutsView())
        w.center(); w.makeKeyAndOrderFront(nil); NSApp.activate(ignoringOtherApps: true)
        shortcutsWindow = w
    }

    /// "Perguntar ao Claude sobre isto" no Explorer: chat novo já com os arquivos anexados.
    func askAboutFiles(_ paths: [String]) {
        model.tab = "chats"
        model.newChat()
        model.attachments = paths
        model.input = ""
        ensureVisible()
    }

    // MARK: notificações

    func userNotificationCenter(_ c: UNUserNotificationCenter, willPresent n: UNNotification) async -> UNNotificationPresentationOptions { [.banner, .sound] }
    func userNotificationCenter(_ c: UNUserNotificationCenter, didReceive r: UNNotificationResponse) async {
        await MainActor.run { model.expanded = true; ensureVisible() }
    }

    // MARK: texto selecionado (Serviços e ⌃⌥A)

    /// Serviço do macOS: "Perguntar ao Claude (MahaBuddy)" no menu Serviços de qualquer app.
    @objc func askClaude(_ pboard: NSPasteboard, userData: String, error: AutoreleasingUnsafeMutablePointer<NSString>) {
        let t = pboard.string(forType: .string) ?? ""
        DispatchQueue.main.async { self.toggleQuick(context: t) }
    }

    /// Copia a seleção do app da frente (simula ⌘C) e restaura a área de transferência.
    func askAboutSelection() {
        let opts = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        guard AXIsProcessTrustedWithOptions(opts) else { return }
        let pb = NSPasteboard.general
        let saved: [[(NSPasteboard.PasteboardType, Data)]] = (pb.pasteboardItems ?? []).map { it in it.types.compactMap { t in it.data(forType: t).map { (t, $0) } } }
        let count = pb.changeCount
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
            let src = CGEventSource(stateID: .combinedSessionState)
            for down in [true, false] {
                let e = CGEvent(keyboardEventSource: src, virtualKey: CGKeyCode(kVK_ANSI_C), keyDown: down)
                e?.flags = .maskCommand
                e?.post(tap: .cghidEventTap)
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                let text = pb.changeCount != count ? (pb.string(forType: .string) ?? "") : ""
                if pb.changeCount != count && !saved.isEmpty {
                    pb.clearContents()
                    for group in saved { let it = NSPasteboardItem(); for (t, d) in group { it.setData(d, forType: t) }; pb.writeObjects([it]) }
                }
                self.toggleQuick(context: text)
            }
        }
    }

    // MARK: Perguntar rápido (⌃⌥Espaço)

    func toggleQuick(context: String? = nil) {
        if context == nil, let q = quick, q.isVisible { model.dictation.stop(); model.dictating = false; q.orderOut(nil); return }
        let q = quick ?? {
            let w = FloatingPanel(contentRect: NSRect(x: 0, y: 0, width: 640, height: 64),
                                  styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            w.isFloatingPanel = true; w.level = .floating
            w.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
            w.backgroundColor = .clear; w.isOpaque = false; w.hasShadow = true
            w.hidesOnDeactivate = false
            w.delegate = self
            let host = NSHostingView(rootView: QuickAskView(m: model, close: { [weak self] in self?.model.dictation.stop(); self?.model.dictating = false; self?.quick?.orderOut(nil) }))
            host.sizingOptions = []
            w.contentView = host
            quick = w
            return w
        }()
        model.quickText = ""; model.quickShow += 1
        model.quickContext = (context ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let h: CGFloat = model.quickContext.isEmpty ? 64 : 120
        let v = (NSScreen.main ?? NSScreen.screens[0]).visibleFrame
        q.setFrame(NSRect(x: v.midX - 320, y: v.maxY - v.height * 0.33 - h / 2, width: 640, height: h), display: true)
        q.orderFrontRegardless()
        q.makeKey()
    }

    func dictateFromMini() {
        if !(quick?.isVisible ?? false) { toggleQuick() }
        model.toggleDictation()
    }

    func submitQuick(_ text: String) {
        if model.dictating { model.dictation.stop(); model.dictating = false }
        var t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let ctx = model.quickContext
        guard !t.isEmpty || !ctx.isEmpty, !model.busy else { return }
        if !ctx.isEmpty { t = (t.isEmpty ? tr("Explique e resuma o texto abaixo.") : t) + "\n\n" + tr("Texto selecionado:") + "\n```\n" + ctx + "\n```" }
        quick?.orderOut(nil)
        model.tab = "chats"
        model.newChat()
        model.input = t
        model.send()
        ensureVisible()
    }

    // MARK: Explorer dentro do robô

    func ensureVisible() {
        if !panel.isVisible { show() }
        else if model.menubar { placeUnderIcon() }
        else { place(curSize()) }
        panel.makeKey()
    }

    func toggleFiles() {
        if panel.isVisible && model.expanded && model.tab == "files" {
            if model.menubar { hide() } else { model.expanded = false }
        } else {
            model.openExplorer()
        }
    }

    // MARK: atalhos (⌘C, ⌘V, ⌘Z…) — agem nos arquivos quando a árvore está em foco

    var filesActive: Bool { panel.isVisible && model.expanded && model.tab == "files" }
    var textFocus: Bool {
        guard let r = panel.firstResponder else { return false }
        return r is NSText || r is WKWebView
    }
    func std(_ s: Selector) { NSApp.sendAction(s, to: nil, from: nil) }

    @objc func aCopy() { if filesActive && !textFocus { model.files.copy() } else { std(#selector(NSText.copy(_:))) } }
    @objc func aCut() { if filesActive && !textFocus { model.files.copy(cut: true) } else { std(#selector(NSText.cut(_:))) } }
    @objc func aPaste() {
        if filesActive && !textFocus { model.files.paste() }
        else if model.tab == "chats", model.current != nil, model.pasteAttachmentIfAny() { return }
        else { std(#selector(NSText.paste(_:))) }
    }
    @objc func aSelectAll() { if filesActive && !textFocus { model.files.selectAllRows() } else { std(#selector(NSText.selectAll(_:))) } }
    @objc func aUndo() { if filesActive && !textFocus { model.files.undo() } else { std(Selector(("undo:"))) } }
    @objc func aDuplicate() { if filesActive && !textFocus { model.files.duplicate() } }
    @objc func aTrash() { if filesActive && !textFocus { model.files.trash() } }
    @objc func aNewFile() { if filesActive { model.files.newItem(folder: false) } }
    @objc func aNewFolder() { if filesActive { model.files.newItem(folder: true) } }
    @objc func aFind() {
        if filesActive { model.files.focusSearch += 1 }
        else if panel.isVisible && model.expanded && model.tab == "chats" && model.current != nil { model.chatFind += 1 }
    }
    @objc func aReload() { if filesActive { model.files.reload() } }

    func buildMainMenu() {
        let main = NSMenu()
        func submenu(_ title: String) -> NSMenu {
            let item = NSMenuItem(); main.addItem(item)
            let menu = NSMenu(title: title); item.submenu = menu
            return menu
        }
        func add(_ menu: NSMenu, _ title: String, _ sel: Selector, _ key: String, _ mods: NSEvent.ModifierFlags = [.command]) {
            let i = NSMenuItem(title: title, action: sel, keyEquivalent: key)
            i.keyEquivalentModifierMask = mods
            i.target = self
            menu.addItem(i)
        }
        _ = submenu("Buddy")
        let file = submenu(tr("Arquivo"))
        add(file, tr("Novo arquivo"), #selector(aNewFile), "n")
        add(file, tr("Nova pasta"), #selector(aNewFolder), "n", [.command, .shift])
        let edit = submenu(tr("Editar"))
        add(edit, tr("Desfazer"), #selector(aUndo), "z")
        add(edit, tr("Recortar"), #selector(aCut), "x")
        add(edit, tr("Copiar"), #selector(aCopy), "c")
        add(edit, tr("Colar"), #selector(aPaste), "v")
        add(edit, tr("Duplicar"), #selector(aDuplicate), "d")
        add(edit, tr("Selecionar tudo"), #selector(aSelectAll), "a")
        add(edit, tr("Mover para a Lixeira"), #selector(aTrash), String(UnicodeScalar(NSBackspaceCharacter)!))
        add(edit, tr("Buscar"), #selector(aFind), "f")
        add(edit, tr("Atualizar"), #selector(aReload), "r")
        NSApp.mainMenu = main
    }

    func windowDidMove(_ notification: Notification) {
        guard !model.menubar, NSEvent.pressedMouseButtons & 1 == 1 else { return }
        anchor = NSPoint(x: panel.frame.maxX, y: panel.frame.minY)
        UserDefaults.standard.set(anchor.x, forKey: "anchorX2")
        UserDefaults.standard.set(anchor.y, forKey: "anchorY2")
    }

    func windowDidResignKey(_ notification: Notification) {
        if let q = quick, (notification.object as? NSWindow) === q { q.orderOut(nil); return }
        if model.menubar && panel.isVisible { hide() }   // clicar fora fecha, como um popover
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.run()

extension Explorer {
    func selectAllRows() { selection = Set((filter.isEmpty ? rows : results).map { $0.id }) }
}


// MARK: - Canto de redimensionar

final class GripNSView: NSView {
    var bottom = false
    override var mouseDownCanMoveWindow: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    /// Cursor diagonal padrão do macOS (setas nas pontas); seletor privado, com reserva.
    func resizeCursor() -> NSCursor {
        let name = bottom ? "_windowResizeNorthEastSouthWestCursor" : "_windowResizeNorthWestSouthEastCursor"
        let sel = NSSelectorFromString(name)
        if NSCursor.responds(to: sel), let c = NSCursor.perform(sel)?.takeUnretainedValue() as? NSCursor { return c }
        return .resizeLeftRight
    }
    override func resetCursorRects() { addCursorRect(bounds, cursor: resizeCursor()) }
    override func mouseDragged(with event: NSEvent) { (NSApp.delegate as? AppDelegate)?.resizeDrag(bottom: bottom) }
    override func mouseUp(with event: NSEvent) { (NSApp.delegate as? AppDelegate)?.resizeEnd() }
    override func draw(_ r: NSRect) {
        NSColor.secondaryLabelColor.withAlphaComponent(0.55).setStroke()
        let p = NSBezierPath(); p.lineWidth = 1.2
        for i in 0..<3 {
            let o = CGFloat(5 + i * 4)
            if bottom { p.move(to: NSPoint(x: 4, y: o)); p.line(to: NSPoint(x: o, y: 4)) }
            else { p.move(to: NSPoint(x: 4, y: bounds.height - o)); p.line(to: NSPoint(x: o, y: bounds.height - 4)) }
        }
        p.stroke()
    }
}

struct ResizeGrip: NSViewRepresentable {
    let bottom: Bool
    func makeNSView(context: Context) -> GripNSView { let v = GripNSView(); v.bottom = bottom; return v }
    func updateNSView(_ v: GripNSView, context: Context) { v.bottom = bottom; v.needsDisplay = true; v.window?.invalidateCursorRects(for: v) }
}


// MARK: - Perguntar rápido

struct QuickAskView: View {
    @ObservedObject var m: Model
    let close: () -> Void
    @FocusState private var focused: Bool
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if !m.quickContext.isEmpty {
                Text("“" + shorten(m.quickContext.replacingOccurrences(of: "\n", with: " "), 220) + "”")
                    .font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(2)
                    .padding(6).frame(maxWidth: .infinity, alignment: .leading)
                    .background(T.surface, in: RoundedRectangle(cornerRadius: 6))
            }
            HStack(spacing: 10) {
                Image(systemName: "sparkle").font(.system(size: 18)).foregroundStyle(T.accent)
                TextField(m.busy ? tr("Aguarde a resposta atual…") : tr("Pergunte ao Claude…"), text: $m.quickText)
                    .textFieldStyle(.plain).font(.system(size: 20))
                    .focused($focused)
                    .disabled(m.busy)
                    .onSubmit { (NSApp.delegate as? AppDelegate)?.submitQuick(m.quickText) }
                    .onExitCommand { close() }
                Button { m.toggleDictation() } label: {
                    Image(systemName: m.dictating ? "waveform.circle.fill" : "mic")
                        .font(.system(size: 16)).foregroundStyle(m.dictating ? Color.red : Color.secondary)
                }.buttonStyle(.plain).help(m.dictating ? tr("Parar ditado") : tr("Ditar por voz"))
                Text("↩").font(.system(size: 12)).foregroundStyle(.tertiary)
            }
            if !m.dictError.isEmpty {
                Text(m.dictError).font(.system(size: 11)).foregroundStyle(.red)
            }
        }
        .padding(.horizontal, 18)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(T.bg, in: RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(T.line))
        .tint(T.accent)
        .onAppear { focused = true }
        .onChange(of: m.quickShow) { DispatchQueue.main.async { focused = true } }
    }
}

extension String { var nonEmpty: String? { isEmpty ? nil : self } }
