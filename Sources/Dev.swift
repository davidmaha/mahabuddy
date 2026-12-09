import Foundation
import SwiftUI
import AppKit

// MARK: - Shell helper

@discardableResult
func runCmd(_ exe: String, _ args: [String], cwd: String? = nil) -> (code: Int32, out: String) {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: exe); p.arguments = args
    if let cwd { p.currentDirectoryURL = URL(fileURLWithPath: cwd) }
    let o = Pipe(); p.standardOutput = o; p.standardError = o
    do { try p.run() } catch { return (-1, "") }
    let d = o.fileHandleForReading.readDataToEndOfFile()
    p.waitUntilExit()
    return (p.terminationStatus, String(decoding: d, as: UTF8.self))
}

// MARK: - Git (read-only plus an explicit local commit; never pushes)

final class GitStore: ObservableObject {
    static let shared = GitStore()
    @Published var repo: String = UserDefaults.standard.string(forKey: "gitRepo") ?? ""
    @Published var branch = ""
    @Published var files: [(flag: String, path: String)] = []
    @Published var log: [String] = []
    @Published var diff = ""
    @Published var diffFile = ""
    @Published var note = ""
    @Published var busy = false

    func setRepo(_ p: String) { repo = p; UserDefaults.standard.set(p, forKey: "gitRepo"); diff = ""; diffFile = ""; refresh() }

    func isRepo(_ p: String) -> Bool { FileManager.default.fileExists(atPath: p + "/.git") }

    func refresh() {
        guard !repo.isEmpty, isRepo(repo) else { note = repo.isEmpty ? "" : tr("Esta pasta não é um repositório git."); branch = ""; files = []; log = []; return }
        note = ""; busy = true
        let r = repo
        DispatchQueue.global(qos: .userInitiated).async {
            let st = runCmd("/usr/bin/git", ["status", "--porcelain=v1", "-b"], cwd: r).out.split(separator: "\n").map(String.init)
            let br = st.first.map { String($0.dropFirst(3)) } ?? ""
            let fs = st.dropFirst().map { (flag: String($0.prefix(2)).trimmingCharacters(in: .whitespaces), path: String($0.dropFirst(3))) }
            let lg = runCmd("/usr/bin/git", ["log", "--oneline", "-6"], cwd: r).out.split(separator: "\n").map(String.init)
            DispatchQueue.main.async { self.branch = br; self.files = Array(fs); self.log = lg; self.busy = false }
        }
    }

    func showDiff(_ path: String) {
        let r = repo
        diffFile = path
        DispatchQueue.global(qos: .userInitiated).async {
            var o = runCmd("/usr/bin/git", ["diff", "HEAD", "--", path], cwd: r).out
            if o.isEmpty { o = (try? String(contentsOfFile: r + "/" + path, encoding: .utf8)).map { "(novo)\n" + $0 } ?? "" }
            let cut = o.split(separator: "\n", omittingEmptySubsequences: false).prefix(220).joined(separator: "\n")
            DispatchQueue.main.async { self.diff = cut }
        }
    }

    func commitAll(_ msg: String) {
        let r = repo
        busy = true
        DispatchQueue.global(qos: .userInitiated).async {
            runCmd("/usr/bin/git", ["add", "-A"], cwd: r)
            let c = runCmd("/usr/bin/git", ["commit", "-m", msg], cwd: r)
            DispatchQueue.main.async {
                self.note = c.code == 0 ? tr("Commit feito (nada foi enviado).") : String(c.out.suffix(200))
                self.refresh()
            }
        }
    }

    func summaryForClaude() -> String {
        let r = runCmd("/usr/bin/git", ["diff", "HEAD", "--stat"], cwd: repo).out
        return tr("Escreva uma mensagem de commit curta (estilo feat/fix) para estas mudanças em") + " \(repo):\n\n" + r
    }
}

struct GitView: View {
    @ObservedObject var m: Model
    @ObservedObject var g = GitStore.shared
    @State private var msg = ""
    @State private var confirm = false

    var repos: [String] {
        var seen = Set<String>(); var out: [String] = []
        for c in m.chats.map(\.cwd) + [workspaceDir] where !c.isEmpty && !seen.contains(c) && g.isRepo(c) { seen.insert(c); out.append(c) }
        if !g.repo.isEmpty && !seen.contains(g.repo) { out.append(g.repo) }
        return out
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Menu {
                    ForEach(repos, id: \.self) { r in Button((r as NSString).lastPathComponent + "  —  " + (r as NSString).abbreviatingWithTildeInPath) { g.setRepo(r) } }
                    Divider()
                    Button(tr("Escolher pasta…")) {
                        let p = NSOpenPanel(); p.canChooseDirectories = true; p.canChooseFiles = false
                        if p.runModal() == .OK, let u = p.url { g.setRepo(u.path) }
                    }
                } label: { Label(g.repo.isEmpty ? tr("Escolher repositório") : (g.repo as NSString).lastPathComponent, systemImage: "folder") }
                    .menuStyle(.borderlessButton).fixedSize()
                Spacer()
                if !g.branch.isEmpty { Label(g.branch, systemImage: "arrow.triangle.branch").font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1) }
                Button { g.refresh() } label: { Image(systemName: "arrow.clockwise") }.buttonStyle(.plain)
            }
            if g.files.isEmpty && !g.repo.isEmpty && g.note.isEmpty { Text(tr("Árvore limpa.")).font(.system(size: 12)).foregroundStyle(.secondary) }
            ScrollView {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(g.files, id: \.path) { f in
                        HStack(spacing: 6) {
                            Text(f.flag).font(.system(size: 10, weight: .bold, design: .monospaced)).foregroundStyle(f.flag.contains("D") ? .red : (f.flag.contains("?") || f.flag.contains("A") ? .green : .orange)).frame(width: 22)
                            Text(f.path).font(.system(size: 11, design: .monospaced)).lineLimit(1).truncationMode(.middle)
                            Spacer()
                        }
                        .padding(.vertical, 2).contentShape(Rectangle()).onTapGesture { g.showDiff(f.path) }
                        .background(g.diffFile == f.path ? T.accent.opacity(0.15) : .clear)
                    }
                    if !g.diff.isEmpty {
                        Text(g.diff).font(.system(size: 10, design: .monospaced)).textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading).padding(8).background(T.code, in: RoundedRectangle(cornerRadius: 6)).padding(.top, 6)
                    }
                    if !g.log.isEmpty && g.diff.isEmpty {
                        Text(tr("Últimos commits")).font(.system(size: 11, weight: .semibold)).padding(.top, 8)
                        ForEach(g.log, id: \.self) { Text($0).font(.system(size: 10, design: .monospaced)).foregroundStyle(.secondary).lineLimit(1) }
                    }
                }
            }
            if !g.files.isEmpty {
                HStack {
                    TextField(tr("Mensagem do commit"), text: $msg).textFieldStyle(.roundedBorder)
                    Button(tr("Commitar tudo")) { confirm = true }.controlSize(.small).disabled(msg.trimmingCharacters(in: .whitespaces).isEmpty)
                        .confirmationDialog(trf("Commitar %d arquivo(s) em %@? Nada será enviado (sem push).", g.files.count, g.branch), isPresented: $confirm) {
                            Button(tr("Commitar"), role: .destructive) { g.commitAll(msg); msg = "" }
                        }
                }
                Button(tr("Pedir uma mensagem de commit ao Claude")) { (NSApp.delegate as? AppDelegate)?.submitQuick(g.summaryForClaude()) }.buttonStyle(.link).font(.system(size: 11))
            }
            if !g.note.isEmpty { Text(g.note).font(.system(size: 11)).foregroundStyle(.orange) }
        }
        .onAppear { if g.repo.isEmpty, let f = repos.first { g.setRepo(f) } else { g.refresh() } }
    }
}

// MARK: - Local servers (listening TCP ports of the current user)

struct PortItem: Identifiable { var id: String { "\(pid):\(port)" }; let pid: Int32; let port: Int; let cmd: String; let cwd: String }

final class PortsStore: ObservableObject {
    static let shared = PortsStore()
    @Published var items: [PortItem] = []
    @Published var loading = false

    func refresh() {
        loading = true
        DispatchQueue.global(qos: .userInitiated).async {
            let out = runCmd("/usr/sbin/lsof", ["-nP", "-iTCP", "-sTCP:LISTEN", "-u", NSUserName(), "-Fpcn"]).out
            var pid: Int32 = 0, cmd = ""; var found: [(Int32, String, Int)] = []
            for l in out.split(separator: "\n") {
                guard let k = l.first else { continue }
                let v = String(l.dropFirst())
                if k == "p" { pid = Int32(v) ?? 0 } else if k == "c" { cmd = v }
                else if k == "n", let c = v.lastIndex(of: ":"), let port = Int(v[v.index(after: c)...]) { found.append((pid, cmd, port)) }
            }
            let pids = Set(found.map { $0.0 }).map(String.init).joined(separator: ",")
            var cwds: [Int32: String] = [:]
            if !pids.isEmpty {
                var cur: Int32 = 0
                for l in runCmd("/usr/sbin/lsof", ["-a", "-d", "cwd", "-p", pids, "-Fpn"]).out.split(separator: "\n") {
                    if l.hasPrefix("p") { cur = Int32(l.dropFirst()) ?? 0 } else if l.hasPrefix("n") { cwds[cur] = String(l.dropFirst()) }
                }
            }
            var seen = Set<String>()
            let items = found.compactMap { f -> PortItem? in
                let i = PortItem(pid: f.0, port: f.2, cmd: f.1, cwd: cwds[f.0] ?? "")
                return seen.insert(i.id).inserted ? i : nil
            }.sorted { $0.port < $1.port }
            DispatchQueue.main.async { self.items = items; self.loading = false }
        }
    }
    func stop(_ i: PortItem) { kill(i.pid, SIGTERM); DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { self.refresh() } }
}

struct PortsView: View {
    @ObservedObject var p = PortsStore.shared
    @State private var target: PortItem?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(tr("Servidores locais")).font(.system(size: 14, weight: .semibold))
                Spacer()
                Button { p.refresh() } label: { Image(systemName: "arrow.clockwise") }.buttonStyle(.plain)
            }
            if p.items.isEmpty { Text(p.loading ? tr("Procurando…") : tr("Nada escutando em portas locais.")).font(.system(size: 12)).foregroundStyle(.secondary) }
            ScrollView {
                VStack(spacing: 6) {
                    ForEach(p.items) { i in
                        HStack(spacing: 8) {
                            VStack(alignment: .leading, spacing: 1) {
                                Text(":\(i.port)  \(i.cmd)").font(.system(size: 12, weight: .semibold, design: .monospaced))
                                if !i.cwd.isEmpty { Text((i.cwd as NSString).abbreviatingWithTildeInPath).font(.system(size: 10)).foregroundStyle(.secondary).lineLimit(1).truncationMode(.head) }
                            }
                            Spacer()
                            Button(tr("Abrir")) { NSWorkspace.shared.open(URL(string: "http://localhost:\(i.port)")!) }.controlSize(.small)
                            Button(tr("Parar")) { target = i }.controlSize(.small)
                        }
                        .padding(8).background(T.surface.opacity(0.6), in: RoundedRectangle(cornerRadius: 8))
                    }
                }
            }
        }
        .onAppear { p.refresh() }
        .confirmationDialog(target.map { trf("Parar %@ (porta %d)?", $0.cmd, $0.port) } ?? "", isPresented: Binding(get: { target != nil }, set: { if !$0 { target = nil } })) {
            Button(tr("Parar"), role: .destructive) { if let t = target { p.stop(t) }; target = nil }
        }
    }
}

// MARK: - Screenshot to Claude

enum Shot {
    static func capture() {
        let dir = NSHomeDirectory() + "/.claude/buddy/shots"
        try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        for f in (try? FileManager.default.contentsOfDirectory(atPath: dir)) ?? [] {      // keep a week
            let p = dir + "/" + f
            if let d = (try? FileManager.default.attributesOfItem(atPath: p)[.modificationDate]) as? Date, Date().timeIntervalSince(d) > 7 * 86400 { try? FileManager.default.removeItem(atPath: p) }
        }
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd_HH-mm-ss"
        let path = dir + "/shot-" + f.string(from: Date()) + ".png"
        DispatchQueue.global(qos: .userInitiated).async {
            runCmd("/usr/sbin/screencapture", ["-i", "-x", path])       // interactive region; Esc cancels
            guard FileManager.default.fileExists(atPath: path) else { return }
            DispatchQueue.main.async {
                guard let d = NSApp.delegate as? AppDelegate else { return }
                d.toggleQuick()
                d.model.quickText = tr("Analise esta captura de tela:") + " " + path + " — "
            }
        }
    }
}

// MARK: - Reminders and timers

struct Reminder: Codable, Identifiable, Equatable { var id = UUID().uuidString; var title: String; var fire: Double }

final class Reminders: ObservableObject {
    static let shared = Reminders()
    @Published var items: [Reminder] = []
    init() {
        if let d = UserDefaults.standard.data(forKey: "reminders"), let l = try? JSONDecoder().decode([Reminder].self, from: d) { items = l }
    }
    private func save() { if let d = try? JSONEncoder().encode(items) { UserDefaults.standard.set(d, forKey: "reminders") } }
    func add(_ title: String, minutes: Double) {
        items.append(Reminder(title: title.isEmpty ? tr("Lembrete") : title, fire: Date().timeIntervalSince1970 + minutes * 60))
        items.sort { $0.fire < $1.fire }; save()
    }
    func remove(_ r: Reminder) { items.removeAll { $0.id == r.id }; save() }
    func tick() {
        let now = Date().timeIntervalSince1970
        let due = items.filter { $0.fire <= now }
        guard !due.isEmpty else { return }
        items.removeAll { $0.fire <= now }; save()
        for r in due { NSSound(named: "Glass")?.play(); notifyUser(tr("Lembrete"), r.title, force: true); Tama.shared.say(r.title) }
    }
}

struct TimeView: View {
    @ObservedObject var rem = Reminders.shared
    @ObservedObject var focus = Focus.shared
    @State private var title = ""
    @State private var minutes = 10

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(tr("Lembretes e timers")).font(.system(size: 14, weight: .semibold))
            HStack(spacing: 6) {
                ForEach([5, 10, 15, 30, 60], id: \.self) { n in
                    Button("\(n)'") { minutes = n }.controlSize(.small).tint(minutes == n ? T.accent : nil).buttonStyle(.bordered)
                }
                Stepper("", value: $minutes, in: 1...600).labelsHidden()
                Text("\(minutes) min").font(.system(size: 11)).foregroundStyle(.secondary)
            }
            HStack {
                TextField(tr("Me lembre de…"), text: $title).textFieldStyle(.roundedBorder).onSubmit { add() }
                Button(tr("Criar")) { add() }.buttonStyle(.borderedProminent).controlSize(.small)
            }
            TimelineView(.periodic(from: .now, by: 1)) { _ in
                VStack(spacing: 6) {
                    if let ph = focus.phase {
                        row(ph == "focus" ? tr("Foco") : tr("Pausa"), focus.remaining)
                    }
                    ForEach(rem.items) { r in
                        HStack {
                            row(r.title, max(0, Int(r.fire - Date().timeIntervalSince1970)))
                            Button { rem.remove(r) } label: { Image(systemName: "xmark").font(.system(size: 9)) }.buttonStyle(.plain).foregroundStyle(.tertiary)
                        }
                    }
                }
            }
            if rem.items.isEmpty && focus.phase == nil { Text(tr("Nenhum timer ativo. O foco (Pomodoro) fica na aba Música.")).font(.system(size: 11)).foregroundStyle(.secondary) }
            Spacer(minLength: 0)
        }
    }
    func add() { rem.add(title, minutes: Double(minutes)); title = "" }
    func row(_ t: String, _ secs: Int) -> some View {
        HStack {
            Image(systemName: "timer").foregroundStyle(T.accent)
            Text(t).font(.system(size: 12)).lineLimit(1)
            Spacer()
            Text(secs >= 3600 ? String(format: "%d:%02d:%02d", secs / 3600, secs % 3600 / 60, secs % 60) : String(format: "%02d:%02d", secs / 60, secs % 60)).font(.system(size: 13, weight: .semibold, design: .rounded)).monospacedDigit()
        }
        .padding(8).background(T.surface.opacity(0.6), in: RoundedRectangle(cornerRadius: 8))
    }
}

// MARK: - Achievements, streak, daily summary and limit alerts

struct Achievement: Identifiable { let id: String; let title: String; let desc: String; let test: (DayStats) -> Bool }

struct DayStats {
    var streak = 0, level = 1, focusDone = 0, lifetimeOut = 0, artifacts = 0, daysUsed = 0
}

final class Progress: ObservableObject {
    static let shared = Progress()
    static let all: [Achievement] = [
        Achievement(id: "first", title: "Primeiro dia", desc: "Use o Claude com o MahaBuddy", test: { $0.daysUsed >= 1 }),
        Achievement(id: "s3", title: "Constância", desc: "3 dias seguidos", test: { $0.streak >= 3 }),
        Achievement(id: "s7", title: "Semana cheia", desc: "7 dias seguidos", test: { $0.streak >= 7 }),
        Achievement(id: "s30", title: "Hábito", desc: "30 dias seguidos", test: { $0.streak >= 30 }),
        Achievement(id: "t1", title: "1M de tokens", desc: "1 milhão de tokens de saída", test: { $0.lifetimeOut >= 1_000_000 }),
        Achievement(id: "t10", title: "10M de tokens", desc: "10 milhões de tokens de saída", test: { $0.lifetimeOut >= 10_000_000 }),
        Achievement(id: "f1", title: "Primeiro foco", desc: "Conclua 1 foco", test: { $0.focusDone >= 1 }),
        Achievement(id: "f10", title: "Foco de aço", desc: "Conclua 10 focos", test: { $0.focusDone >= 10 }),
        Achievement(id: "l5", title: "Nível 5", desc: "Leve o pet ao nível 5", test: { $0.level >= 5 }),
        Achievement(id: "l10", title: "Nível 10", desc: "Leve o pet ao nível 10", test: { $0.level >= 10 }),
        Achievement(id: "a5", title: "Criador", desc: "5 artifacts publicados", test: { $0.artifacts >= 5 }),
    ]
    @Published var earned: Set<String> = Set(UserDefaults.standard.stringArray(forKey: "achEarned") ?? [])
    @Published var streak = 0
    @Published var today = Bucket()
    @Published var sessionsToday = 0
    @Published var alertsOn: Bool = UserDefaults.standard.object(forKey: "limitAlerts") as? Bool ?? true
    @Published var summaryOn: Bool = UserDefaults.standard.object(forKey: "dailySummary") as? Bool ?? true
    @Published var summaryHour: Int = UserDefaults.standard.object(forKey: "summaryHour") as? Int ?? 18

    func setAlerts(_ v: Bool) { alertsOn = v; UserDefaults.standard.set(v, forKey: "limitAlerts") }
    func setSummary(_ v: Bool) { summaryOn = v; UserDefaults.standard.set(v, forKey: "dailySummary") }
    func setHour(_ h: Int) { summaryHour = h; UserDefaults.standard.set(h, forKey: "summaryHour") }

    func refresh() {
        let s = StatsStore.shared
        let cal = Calendar.current
        today = s.data.days[StatsStore.dayKey(Date())] ?? Bucket()
        var n = 0
        var d = cal.startOfDay(for: Date())
        if (s.data.days[StatsStore.dayKey(d)]?.msgs ?? 0) == 0 { d = cal.date(byAdding: .day, value: -1, to: d)! }   // today may still be empty
        while (s.data.days[StatsStore.dayKey(d)]?.msgs ?? 0) > 0 { n += 1; d = cal.date(byAdding: .day, value: -1, to: d)! }
        streak = n
        let start = cal.startOfDay(for: Date()).timeIntervalSince1970
        sessionsToday = s.data.sess.values.filter { $0.last / (($0.last > 1e12) ? 1000 : 1) >= start }.count
        var st = DayStats()
        st.streak = n; st.level = Tama.shared.level; st.focusDone = Focus.shared.done
        st.lifetimeOut = s.total(days: nil).out; st.artifacts = s.data.artifacts?.count ?? 0
        st.daysUsed = s.data.days.values.filter { $0.msgs > 0 }.count
        for a in Self.all where !earned.contains(a.id) && a.test(st) {
            earned.insert(a.id)
            UserDefaults.standard.set(Array(earned), forKey: "achEarned")
            Tama.shared.coins += 5
            notifyUser(tr("Conquista desbloqueada"), tr(a.title) + " · +5🪙", force: true)
            Tama.shared.say(tr("Conquista: ") + tr(a.title))
        }
    }

    func summaryText() -> String {
        let h = Int(today.secs / 3600), m = Int(today.secs / 60) % 60
        return trf("%d mensagens · %@ tokens de saída · %dh%02d ativo · %d chats · sequência %d dias", today.msgs, fmtTokens(today.out), h, m, sessionsToday, streak)
    }

    func tick() {
        guard summaryOn else { return }
        let cal = Calendar.current
        let day = StatsStore.dayKey(Date())
        if cal.component(.hour, from: Date()) >= summaryHour, UserDefaults.standard.string(forKey: "summarySent") != day {
            UserDefaults.standard.set(day, forKey: "summarySent")
            refresh()
            if today.msgs > 0 { notifyUser(tr("Resumo do dia"), summaryText(), force: true) }
        }
    }

    /// Called when the usage meters update: one alert per window at 80% and 95%.
    func checkLimits(_ u5: Double?, _ r5: Double, _ u7: Double?, _ r7: Double) {
        guard alertsOn else { return }
        func chk(_ name: String, _ u: Double?, _ reset: Double) {
            guard let u else { return }
            for th in [95.0, 80.0] where u >= th {
                let key = "alert-\(name)-\(th)-\(Int(reset))"
                if !UserDefaults.standard.bool(forKey: key) {
                    UserDefaults.standard.set(true, forKey: key)
                    notifyUser(trf("Cota de %@ em %d%%", name, Int(u)), tr("Considere pausar tarefas pesadas ou trocar para um modelo mais leve."), force: true)
                }
                break
            }
        }
        chk("5h", u5, r5); chk(tr("semana"), u7, r7)
    }
}

func fmtTokens(_ n: Int) -> String {
    n >= 1_000_000 ? String(format: "%.1fM", Double(n) / 1e6) : (n >= 1000 ? String(format: "%.1fk", Double(n) / 1e3) : "\(n)")
}

struct DayView: View {
    @ObservedObject var p = Progress.shared
    @ObservedObject var m: Model

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 10) {
                    Image(systemName: "flame.fill").font(.system(size: 22)).foregroundStyle(.orange)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(trf("%d dias seguidos", p.streak)).font(.system(size: 15, weight: .semibold))
                        Text(tr("Hoje")).font(.system(size: 10)).foregroundStyle(.secondary)
                    }
                    Spacer()
                }
                Text(p.summaryText()).font(.system(size: 12)).foregroundStyle(.secondary)
                if let a = m.usage5 { limitRow("5h", a) }
                if let b = m.usage7 { limitRow(tr("Semana"), b) }
                Text(tr("Conquistas")).font(.system(size: 14, weight: .semibold)).padding(.top, 4)
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 6) {
                    ForEach(Progress.all) { a in
                        let on = p.earned.contains(a.id)
                        HStack(spacing: 8) {
                            Image(systemName: on ? "trophy.fill" : "lock.fill").foregroundStyle(on ? Color.yellow : Color.secondary)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(tr(a.title)).font(.system(size: 11, weight: .semibold)).lineLimit(1)
                                Text(tr(a.desc)).font(.system(size: 9)).foregroundStyle(.secondary).lineLimit(2)
                            }
                            Spacer(minLength: 0)
                        }
                        .padding(8).background(T.surface.opacity(on ? 0.7 : 0.3), in: RoundedRectangle(cornerRadius: 8)).opacity(on ? 1 : 0.6)
                    }
                }
                VStack(alignment: .leading, spacing: 6) {
                    Toggle(tr("Avisar quando a cota de 5h ou da semana passar de 80%"), isOn: Binding(get: { p.alertsOn }, set: { p.setAlerts($0) }))
                    Toggle(tr("Resumo do dia em notificação"), isOn: Binding(get: { p.summaryOn }, set: { p.setSummary($0) }))
                    if p.summaryOn {
                        Picker(tr("Horário"), selection: Binding(get: { p.summaryHour }, set: { p.setHour($0) })) {
                            ForEach(15...23, id: \.self) { Text("\($0):00").tag($0) }
                        }.frame(width: 160)
                    }
                }.font(.system(size: 12)).padding(10).background(T.surface.opacity(0.4), in: RoundedRectangle(cornerRadius: 10))
            }.padding(.trailing, 6)
        }
        .onAppear { p.refresh() }
    }

    func limitRow(_ name: String, _ v: Double) -> some View {
        HStack(spacing: 8) {
            Text(name).font(.system(size: 11)).frame(width: 60, alignment: .leading)
            ProgressView(value: min(v, 100), total: 100).tint(v >= 95 ? .red : (v >= 80 ? .orange : T.accent))
            Text("\(Int(v))%").font(.system(size: 11)).monospacedDigit().frame(width: 36, alignment: .trailing)
        }
    }
}

// MARK: - "Dev" tab

struct DevTab: View {
    @ObservedObject var m: Model
    @State private var sub = "git"
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Picker("", selection: $sub) {
                Text("Git").tag("git"); Text(tr("Portas")).tag("ports"); Text(tr("Tempo")).tag("time"); Text(tr("Dia")).tag("day")
            }.pickerStyle(.segmented).labelsHidden()
            switch sub {
            case "ports": PortsView()
            case "time": TimeView()
            case "day": DayView(m: m)
            default: GitView(m: m)
            }
            if sub != "day" && sub != "git" { EmptyView() }
        }.padding(.top, 4)
    }
}
