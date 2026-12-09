import Foundation
import SwiftUI
import AppKit

// MARK: - Presets (Spotify playlists and YouTube links were checked to exist)

struct MusicPreset: Identifiable {
    let id: String
    let icon: String
    let name: String       // PT key (translated through tr)
    let spotify: String    // spotify:playlist:<id> (plays) or spotify:search:<term> (opens the search)
    let yt: String         // https URL: a live radio on YouTube or a YouTube Music search
}

let musicPresets: [MusicPreset] = [
    MusicPreset(id: "lofi", icon: "🎧", name: "Lo-fi", spotify: "spotify:playlist:37i9dQZF1DWWQRwui0ExPn", yt: "https://www.youtube.com/watch?v=lTRiuFIWV54"),
    MusicPreset(id: "study", icon: "📚", name: "Estudo", spotify: "spotify:playlist:37i9dQZF1DX8Uebhn9wzrS", yt: "https://music.youtube.com/search?q=lofi+study+beats"),
    MusicPreset(id: "jazz", icon: "🎷", name: "Jazz", spotify: "spotify:playlist:37i9dQZF1DX0SM0LYsmbMT", yt: "https://www.youtube.com/watch?v=Dx5qFachd3A"),
    MusicPreset(id: "cafe", icon: "☕", name: "Jazz de fundo", spotify: "spotify:playlist:37i9dQZF1DWV7EzJMK2FUI", yt: "https://music.youtube.com/search?q=coffee+shop+jazz"),
    MusicPreset(id: "piano", icon: "🎹", name: "Piano", spotify: "spotify:playlist:37i9dQZF1DX4sWSpwq3LiO", yt: "https://music.youtube.com/search?q=peaceful+piano"),
    MusicPreset(id: "focus", icon: "🧠", name: "Foco profundo", spotify: "spotify:playlist:37i9dQZF1DWZeKCadgRdKQ", yt: "https://music.youtube.com/search?q=deep+focus+music"),
    MusicPreset(id: "chill", icon: "🌴", name: "Chill", spotify: "spotify:playlist:37i9dQZF1DX4WYpdgoIcn6", yt: "https://www.youtube.com/watch?v=5yx6BWlEVcY"),
    MusicPreset(id: "ambient", icon: "🌿", name: "Ambiente", spotify: "spotify:playlist:37i9dQZF1DX3Ogo9pFvBkY", yt: "https://music.youtube.com/search?q=ambient+relaxation"),
    MusicPreset(id: "synth", icon: "🌌", name: "Synthwave", spotify: "spotify:search:synthwave", yt: "https://www.youtube.com/watch?v=4xDzrJKXOOY"),
]

struct SavedList: Codable, Identifiable, Equatable {
    var uri: String; var name: String; var cover: String
    var id: String { uri }
}

struct LyricLine: Identifiable {
    let id: Int; let t: Double; let text: String
    /// Parses LRC ("[mm:ss.xx] text") into timed lines.
    static func parse(_ lrc: String) -> [LyricLine] {
        var out: [LyricLine] = []
        for raw in lrc.split(separator: "\n") {
            guard raw.hasPrefix("["), let close = raw.firstIndex(of: "]") else { continue }
            let ts = raw[raw.index(after: raw.startIndex)..<close].split(separator: ":")
            guard ts.count == 2, let m = Double(ts[0]), let sec = Double(ts[1]) else { continue }
            out.append(LyricLine(id: out.count, t: m * 60 + sec, text: raw[raw.index(after: close)...].trimmingCharacters(in: .whitespaces)))
        }
        return out
    }
}

// MARK: - Controller

/// Controls the music app the user already has: Spotify through its AppleScript interface (now playing, volume,
/// playlists) and YouTube Music through the browser plus the system media keys. No accounts or tokens are used.
final class Music: ObservableObject {
    static let shared = Music()
    @Published var source: String = UserDefaults.standard.string(forKey: "musicSource") ?? "spotify"
    @Published var playing = false
    @Published var title = ""
    @Published var artist = ""
    @Published var volume = 50
    @Published var active: String?
    @Published var note = ""
    @Published var album = ""
    @Published var art: NSImage?
    @Published var duration = 0.0
    @Published var trackID = ""
    @Published var lyricsOn: Bool = UserDefaults.standard.bool(forKey: "musicLyrics")
    @Published var lyrics: [LyricLine] = []
    @Published var lyricsPlain = ""
    @Published var lyricsState = ""            // "" | "loading" | "none"
    @Published var lists: [SavedList] = {
        guard let d = UserDefaults.standard.data(forKey: "musicLists"), let l = try? JSONDecoder().decode([SavedList].self, from: d) else { return [] }
        return l
    }()
    @Published var listNote = ""
    private var position = 0.0
    private var positionAt = Date()
    private var artURL = ""
    private var lyricsFor = ""
    @Published var auto: Bool = UserDefaults.standard.bool(forKey: "musicAuto")
    @Published var autoPreset: String = UserDefaults.standard.string(forKey: "musicAutoPreset") ?? "lofi"

    private var startedByUs = false
    private var workingSince: Date?
    private var idleSince: Date?
    private var lastPoll = Date.distantPast
    private var volumeWork: DispatchWorkItem?
    private let q = DispatchQueue(label: "mahabuddy.music", qos: .utility)

    var spotifyRunning: Bool { !NSRunningApplication.runningApplications(withBundleIdentifier: "com.spotify.client").isEmpty }
    var spotifyInstalled: Bool { FileManager.default.fileExists(atPath: "/Applications/Spotify.app") }

    func setSource(_ s: String) { source = s; UserDefaults.standard.set(s, forKey: "musicSource"); note = ""; poll(force: true) }
    func setAuto(_ v: Bool) { auto = v; UserDefaults.standard.set(v, forKey: "musicAuto") }
    func setAutoPreset(_ v: String) { autoPreset = v; UserDefaults.standard.set(v, forKey: "musicAutoPreset") }

    // MARK: AppleScript via osascript (off the main thread; the first call triggers macOS' Automation prompt)

    @discardableResult
    private func osa(_ script: String) -> String? {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        p.arguments = ["-e", script]
        let out = Pipe(), err = Pipe()
        p.standardOutput = out; p.standardError = err
        do { try p.run() } catch { return nil }
        p.waitUntilExit()
        if p.terminationStatus != 0 {
            let e = String(data: err.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
            if e.contains("-1743") || e.lowercased().contains("not authorized") {
                DispatchQueue.main.async { self.note = tr("Permita o MahaBuddy controlar o Spotify em Ajustes ▸ Privacidade ▸ Automação.") }
            }
            return nil
        }
        return String(data: out.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Set once the user touches the music UI; until then nothing talks to Spotify.
    var enabled: Bool { get { UserDefaults.standard.bool(forKey: "musicEnabled") } set { UserDefaults.standard.set(newValue, forKey: "musicEnabled") } }

    func poll(force: Bool = false) {
        guard source == "spotify", enabled else { return }
        if !force && Date().timeIntervalSince(lastPoll) < 3 { return }
        lastPoll = Date()
        guard spotifyRunning else {
            if playing || !title.isEmpty { playing = false; title = ""; artist = "" }
            return
        }
        q.async {
            let r = self.osa("""
            tell application "Spotify"
              set d to (ASCII character 31)
              if player state is stopped then return "stopped" & d & d & d & (sound volume as string)
              set t to current track
              return (player state as string) & d & (name of t) & d & (artist of t) & d & (sound volume as string) & d & (artwork url of t) & d & (album of t) & d & ((duration of t) as string) & d & (player position as string) & d & (id of t)
            end tell
            """)
            guard let r else { return }
            let f = r.components(separatedBy: "\u{1F}")
            DispatchQueue.main.async {
                guard f.count >= 4 else { return }
                self.playing = f[0] == "playing"
                self.title = f[1]; self.artist = f[2]
                if let v = Int(f[3]) { self.volume = v }
                self.note = ""
                if f.count >= 9 {
                    self.album = f[5]
                    self.duration = (Double(f[6]) ?? 0) / 1000
                    self.position = Double(f[7].replacingOccurrences(of: ",", with: ".")) ?? 0
                    self.positionAt = Date()
                    self.trackID = f[8]
                    self.loadArt(f[4])
                    if self.lyricsOn { self.loadLyrics() }
                } else { self.album = ""; self.duration = 0; self.trackID = "" }
            }
        }
    }

    /// Current playback position in seconds, extrapolated between polls.
    var nowPosition: Double { playing ? position + Date().timeIntervalSince(positionAt) : position }

    private func loadArt(_ url: String) {
        guard url != artURL else { return }
        artURL = url
        guard let u = URL(string: url), !url.isEmpty else { art = nil; return }
        URLSession.shared.dataTask(with: u) { d, _, _ in
            guard let d, let img = NSImage(data: d) else { return }
            DispatchQueue.main.async { if self.artURL == url { self.art = img } }
        }.resume()
    }

    // MARK: lyrics (opt-in: sends the track and artist names to lrclib.net, a public lyrics database)

    func setLyrics(_ on: Bool) {
        lyricsOn = on; UserDefaults.standard.set(on, forKey: "musicLyrics")
        if on { loadLyrics() }
    }

    func loadLyrics() {
        guard !title.isEmpty else { return }
        let key = trackID.isEmpty ? title + artist : trackID
        guard key != lyricsFor else { return }
        lyricsFor = key; lyrics = []; lyricsPlain = ""; lyricsState = "loading"
        var c = URLComponents(string: "https://lrclib.net/api/get")!
        c.queryItems = [URLQueryItem(name: "track_name", value: title), URLQueryItem(name: "artist_name", value: artist),
                        URLQueryItem(name: "album_name", value: album), URLQueryItem(name: "duration", value: String(Int(duration.rounded())))]
        var req = URLRequest(url: c.url!)
        req.setValue("MahaBuddy", forHTTPHeaderField: "User-Agent")
        req.timeoutInterval = 10
        URLSession.shared.dataTask(with: req) { d, _, _ in
            var lines: [LyricLine] = [], plain = ""
            if let d, let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any] {
                plain = o["plainLyrics"] as? String ?? ""
                if let syn = o["syncedLyrics"] as? String { lines = LyricLine.parse(syn) }
            }
            DispatchQueue.main.async {
                guard self.lyricsFor == key else { return }
                self.lyrics = lines; self.lyricsPlain = plain
                self.lyricsState = (lines.isEmpty && plain.isEmpty) ? "none" : ""
            }
        }.resume()
    }

    // MARK: saved playlists (pasted Spotify links; names and covers come from Spotify's public oEmbed)

    func addList(_ link: String) {
        let t = link.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let r = t.range(of: #"(playlist|album|artist)[/:]([A-Za-z0-9]{10,})"#, options: .regularExpression) else {
            listNote = tr("Cole um link de playlist, álbum ou artista do Spotify."); return
        }
        let parts = t[r].components(separatedBy: CharacterSet(charactersIn: "/:"))
        let kind = parts[0], id = parts[1]
        let uri = "spotify:\(kind):\(id)"
        if lists.contains(where: { $0.uri == uri }) { listNote = tr("Essa já está na lista."); return }
        listNote = tr("Buscando…")
        var name = kind.capitalized, cover = ""
        let oe = URL(string: "https://open.spotify.com/oembed?url=https://open.spotify.com/\(kind)/\(id)")!
        URLSession.shared.dataTask(with: oe) { d, _, _ in
            if let d, let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any] {
                name = o["title"] as? String ?? name; cover = o["thumbnail_url"] as? String ?? ""
            }
            DispatchQueue.main.async {
                self.lists.append(SavedList(uri: uri, name: name, cover: cover)); self.saveLists(); self.listNote = ""
            }
        }.resume()
    }
    func removeList(_ l: SavedList) { lists.removeAll { $0.uri == l.uri }; saveLists() }
    private func saveLists() { if let d = try? JSONEncoder().encode(lists) { UserDefaults.standard.set(d, forKey: "musicLists") } }

    func playURI(_ uri: String, id: String) {
        enabled = true; active = id; startedByUs = false
        let run = { self.q.async { self.osa("tell application \"Spotify\" to play track \"\(uri)\""); DispatchQueue.main.async { self.poll(force: true) } } }
        if spotifyRunning { run() } else { launchSpotify(run) }
    }

    // MARK: transport

    private func mediaKey(_ key: Int) {
        func send(_ down: Bool) {
            let flags = down ? 0xa00 : 0xb00
            NSEvent.otherEvent(with: .systemDefined, location: .zero, modifierFlags: NSEvent.ModifierFlags(rawValue: UInt(flags)), timestamp: 0,
                               windowNumber: 0, context: nil, subtype: 8, data1: (key << 16) | flags, data2: -1)?.cgEvent?.post(tap: .cghidEventTap)
        }
        send(true); send(false)
    }

    func toggle() {
        enabled = true
        if source == "spotify" {
            guard spotifyRunning else { launchSpotify { self.q.async { self.osa("tell application \"Spotify\" to play") } }; return }
            playing.toggle()
            q.async { self.osa("tell application \"Spotify\" to playpause"); DispatchQueue.main.async { self.poll(force: true) } }
        } else { mediaKey(16); playing.toggle() }
    }
    func next() {
        if source == "spotify", spotifyRunning { q.async { self.osa("tell application \"Spotify\" to next track"); DispatchQueue.main.async { self.poll(force: true) } } }
        else { mediaKey(17) }
    }
    func previous() {
        if source == "spotify", spotifyRunning { q.async { self.osa("tell application \"Spotify\" to previous track"); DispatchQueue.main.async { self.poll(force: true) } } }
        else { mediaKey(18) }
    }
    func setVolume(_ v: Int) {
        volume = v
        volumeWork?.cancel()
        let w = DispatchWorkItem { [weak self] in self?.q.async { self?.osa("tell application \"Spotify\" to set sound volume to \(v)") } }
        volumeWork = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25, execute: w)
    }

    private func launchSpotify(_ then: @escaping () -> Void) {
        guard spotifyInstalled else { note = tr("Spotify não está instalado."); return }
        note = tr("Abrindo o Spotify…")
        NSWorkspace.shared.openApplication(at: URL(fileURLWithPath: "/Applications/Spotify.app"), configuration: NSWorkspace.OpenConfiguration()) { _, _ in }
        var tries = 0
        func wait() {
            tries += 1
            if self.spotifyRunning { DispatchQueue.main.asyncAfter(deadline: .now() + 3) { self.note = ""; then() } }
            else if tries < 20 { DispatchQueue.main.asyncAfter(deadline: .now() + 1, execute: wait) }
            else { self.note = tr("Não consegui abrir o Spotify.") }
        }
        wait()
    }

    func play(_ p: MusicPreset, auto isAuto: Bool = false) {
        enabled = true
        active = p.id
        startedByUs = isAuto
        if source == "spotify" {
            let run = {
                if p.spotify.hasPrefix("spotify:search:") {
                    if let u = URL(string: p.spotify.replacingOccurrences(of: " ", with: "%20")) { NSWorkspace.shared.open(u) }
                } else {
                    self.q.async { self.osa("tell application \"Spotify\" to play track \"\(p.spotify)\""); DispatchQueue.main.async { self.poll(force: true) } }
                }
            }
            if spotifyRunning { run() } else { launchSpotify(run) }
        } else {
            if let u = URL(string: p.yt) { NSWorkspace.shared.open(u); playing = true; note = tr("Aberto no navegador. Use os botões para pausar e pular.") }
        }
    }

    // MARK: automatic focus music (opt-in)

    /// Called every poll tick: starts the chosen preset when Claude has been working for a while, pauses it afterwards.
    func tick(working: Bool) {
        poll()
        guard auto else { workingSince = nil; idleSince = nil; return }
        let now = Date()
        if working {
            idleSince = nil
            if workingSince == nil { workingSince = now }
            if !playing, let w = workingSince, now.timeIntervalSince(w) > 20,
               let p = musicPresets.first(where: { $0.id == autoPreset }) {
                workingSince = nil
                play(p, auto: true)
            }
        } else {
            workingSince = nil
            if idleSince == nil { idleSince = now }
            if startedByUs, playing, let i = idleSince, now.timeIntervalSince(i) > 60 { startedByUs = false; toggle() }
        }
    }
}

// MARK: - Focus timer (Pomodoro)

final class Focus: ObservableObject {
    static let shared = Focus()
    @Published var phase: String? = nil        // "focus" | "break"
    @Published var remaining = 0
    @Published var focusMinutes = UserDefaults.standard.object(forKey: "focusMin") as? Int ?? 25
    @Published var done = UserDefaults.standard.integer(forKey: "focusDone")
    private var end = Date()

    func setMinutes(_ m: Int) { focusMinutes = m; UserDefaults.standard.set(m, forKey: "focusMin") }
    func start() { phase = "focus"; end = Date().addingTimeInterval(Double(focusMinutes) * 60); remaining = focusMinutes * 60 }
    func stop() { phase = nil }

    func tick() {
        guard let ph = phase else { return }
        let left = Int(end.timeIntervalSinceNow.rounded(.up))
        remaining = max(0, left)
        if left > 0 { return }
        if ph == "focus" {
            done += 1; UserDefaults.standard.set(done, forKey: "focusDone")
            Tama.shared.focusDone()
            phase = "break"; end = Date().addingTimeInterval(5 * 60); remaining = 300
        } else {
            phase = nil
            notifyUser(tr("Pausa terminou"), tr("Quer começar outro foco?"), force: true)
        }
    }
}

// MARK: - UI

struct MusicPanel: View {
    @ObservedObject var m: Model
    @ObservedObject var music = Music.shared
    @ObservedObject var focus = Focus.shared
    var compact = false
    @State private var sub = "now"
    @State private var link = ""

    var body: some View {
        VStack(alignment: .leading, spacing: compact ? 8 : 12) {
            HStack(spacing: 8) {
                Text(tr(compact ? "Música" : "Música & foco")).font(.system(size: compact ? 13 : 20, weight: .semibold))
                Spacer(minLength: 4)
                Picker("", selection: Binding(get: { music.source }, set: { music.setSource($0) })) {
                    Text("Spotify").tag("spotify")
                    Text("YouTube Music").tag("ytm")
                }.pickerStyle(.segmented).labelsHidden().frame(width: compact ? 170 : 230)
                if compact {
                    Button { m.showMusic = false } label: {
                        Image(systemName: "chevron.down").font(.system(size: 11, weight: .semibold)).frame(width: 24, height: 22)
                            .background(T.surface, in: RoundedRectangle(cornerRadius: 6)).contentShape(Rectangle())
                    }.buttonStyle(.plain).help(tr("Recolher (a música continua)"))
                }
            }
            if !compact && music.source == "spotify" {
                Picker("", selection: $sub) {
                    Text(tr("Tocando")).tag("now")
                    Text(tr("Letra")).tag("lyrics")
                    Text(tr("Playlists")).tag("lists")
                }.pickerStyle(.segmented).labelsHidden()
            }
            if compact || sub == "now" || music.source != "spotify" {
                nowPlaying
                presets
                focusBox
                if !compact { options }
            } else if sub == "lyrics" {
                nowPlaying
                lyricsView
            } else {
                nowPlaying
                listsView
            }
            if !music.note.isEmpty { Text(music.note).font(.system(size: 11)).foregroundStyle(.orange) }
        }
        .onAppear { music.enabled = true; music.poll(force: true) }
    }

    var cover: some View {
        let size: CGFloat = compact ? 44 : 84
        return Group {
            if let a = music.art, music.source == "spotify", !music.title.isEmpty {
                Image(nsImage: a).resizable().scaledToFill()
            } else {
                ZStack { T.surface; Image(systemName: "music.note").font(.system(size: size * 0.4)).foregroundStyle(T.accent) }
            }
        }.frame(width: size, height: size).clipShape(RoundedRectangle(cornerRadius: compact ? 6 : 10))
    }

    var nowPlaying: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                cover
                VStack(alignment: .leading, spacing: 2) {
                    Text(music.title.isEmpty ? (music.source == "spotify" ? tr("Nada tocando") : tr("YouTube Music no navegador")) : music.title)
                        .font(.system(size: compact ? 13 : 15, weight: .semibold)).lineLimit(compact ? 1 : 2)
                    Text(music.artist.isEmpty ? (music.source == "spotify" ? tr("Escolha um estilo abaixo") : tr("Controle por teclas de mídia")) : music.artist)
                        .font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
                    if !compact && !music.album.isEmpty { Text(music.album).font(.system(size: 10)).foregroundStyle(.tertiary).lineLimit(1) }
                }
                Spacer(minLength: 4)
                if compact {
                    ctl("backward.fill") { music.previous() }
                    ctl(music.playing ? "pause.fill" : "play.fill") { music.toggle() }
                    ctl("forward.fill") { music.next() }
                }
            }
            if !compact {
                if music.source == "spotify" && music.duration > 0 {
                    TimelineView(.periodic(from: .now, by: 1)) { _ in
                        let pos = min(music.nowPosition, music.duration)
                        HStack(spacing: 6) {
                            Text(clock(pos)).font(.system(size: 10)).monospacedDigit().foregroundStyle(.secondary)
                            ProgressView(value: pos, total: max(music.duration, 1)).progressViewStyle(.linear).tint(T.accent)
                            Text(clock(music.duration)).font(.system(size: 10)).monospacedDigit().foregroundStyle(.secondary)
                        }
                    }
                }
                HStack(spacing: 18) {
                    Spacer()
                    ctl("backward.fill") { music.previous() }
                    ctl(music.playing ? "pause.circle.fill" : "play.circle.fill", size: 30) { music.toggle() }
                    ctl("forward.fill") { music.next() }
                    Spacer()
                }
                if music.source == "spotify" {
                    HStack(spacing: 8) {
                        Image(systemName: "speaker.fill").font(.system(size: 10)).foregroundStyle(.secondary)
                        Slider(value: Binding(get: { Double(music.volume) }, set: { music.setVolume(Int($0)) }), in: 0...100)
                        Image(systemName: "speaker.wave.3.fill").font(.system(size: 10)).foregroundStyle(.secondary)
                    }
                }
            }
        }
        .padding(10).background(T.surface.opacity(0.6), in: RoundedRectangle(cornerRadius: 12))
    }

    func clock(_ s: Double) -> String { String(format: "%d:%02d", Int(s) / 60, Int(s) % 60) }

    func ctl(_ icon: String, size: CGFloat = 13, _ f: @escaping () -> Void) -> some View {
        Button(action: f) { Image(systemName: icon).font(.system(size: size)).frame(width: size + 15, height: size + 13).contentShape(Rectangle()) }.buttonStyle(.plain)
    }

    var lyricsView: some View {
        VStack(alignment: .leading, spacing: 8) {
            if !music.lyricsOn {
                Text(tr("Ver a letra envia o título e o artista da música para o lrclib.net, um banco público de letras. Nada mais é enviado."))
                    .font(.system(size: 11)).foregroundStyle(.secondary)
                Button(tr("Mostrar letras")) { music.setLyrics(true) }.buttonStyle(.borderedProminent).controlSize(.small)
            } else if music.title.isEmpty {
                Text(tr("Toque uma música para ver a letra.")).font(.system(size: 12)).foregroundStyle(.secondary)
            } else if music.lyricsState == "loading" {
                Text(tr("Buscando a letra…")).font(.system(size: 12)).foregroundStyle(.secondary)
            } else if music.lyricsState == "none" {
                Text(tr("Não encontrei a letra desta música.")).font(.system(size: 12)).foregroundStyle(.secondary)
            } else if !music.lyrics.isEmpty {
                TimelineView(.periodic(from: .now, by: 0.5)) { _ in
                    let pos = music.nowPosition + 0.3
                    let cur = music.lyrics.lastIndex(where: { $0.t <= pos }) ?? -1
                    ScrollViewReader { sp in
                        ScrollView {
                            VStack(alignment: .leading, spacing: 8) {
                                ForEach(music.lyrics) { l in
                                    Text(l.text.isEmpty ? "♪" : l.text)
                                        .font(.system(size: l.id == cur ? 16 : 14, weight: l.id == cur ? .bold : .regular))
                                        .foregroundStyle(l.id == cur ? Color.primary : Color.secondary.opacity(0.6))
                                        .id(l.id)
                                }
                            }.frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 40)
                        }
                        .onChange(of: cur) { c in withAnimation(.easeInOut(duration: 0.3)) { sp.scrollTo(max(c, 0), anchor: .center) } }
                    }
                }.frame(height: 240)
            } else {
                ScrollView { Text(music.lyricsPlain).font(.system(size: 13)).frame(maxWidth: .infinity, alignment: .leading) }.frame(height: 240)
            }
            if music.lyricsOn { Button(tr("Desligar letras")) { music.setLyrics(false) }.buttonStyle(.link).font(.system(size: 10)) }
        }
        .padding(10).background(T.surface.opacity(0.4), in: RoundedRectangle(cornerRadius: 12))
    }

    var listsView: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(tr("Suas playlists")).font(.system(size: 14, weight: .semibold))
            if music.lists.isEmpty {
                Text(tr("No Spotify, abra uma playlist, clique em ••• ▸ Compartilhar ▸ Copiar link e cole aqui. Ela fica salva para tocar com um clique."))
                    .font(.system(size: 11)).foregroundStyle(.secondary)
            }
            ForEach(music.lists) { l in
                HStack(spacing: 10) {
                    AsyncImage(url: URL(string: l.cover)) { i in i.resizable().scaledToFill() } placeholder: { T.surface }
                        .frame(width: 38, height: 38).clipShape(RoundedRectangle(cornerRadius: 6))
                    Text(l.name).font(.system(size: 12, weight: .medium)).lineLimit(1)
                    Spacer()
                    Button { music.removeList(l) } label: { Image(systemName: "xmark").font(.system(size: 9)) }.buttonStyle(.plain).foregroundStyle(.tertiary)
                }
                .padding(6).background(music.active == l.uri ? T.accent.opacity(0.2) : T.surface.opacity(0.6), in: RoundedRectangle(cornerRadius: 8))
                .contentShape(Rectangle()).onTapGesture { music.playURI(l.uri, id: l.uri) }
            }
            HStack {
                TextField(tr("Link da playlist no Spotify"), text: $link).textFieldStyle(.roundedBorder).onSubmit { music.addList(link); link = "" }
                Button(tr("Adicionar")) { music.addList(link); link = "" }.controlSize(.small)
            }
            if !music.listNote.isEmpty { Text(music.listNote).font(.system(size: 11)).foregroundStyle(.orange) }
            Divider()
            presets
        }
        .padding(10).background(T.surface.opacity(0.4), in: RoundedRectangle(cornerRadius: 12))
    }

    var presets: some View {
        VStack(alignment: .leading, spacing: 6) {
            if !compact { Text(tr("Estilos")).font(.system(size: 14, weight: .semibold)) }
            FlowRow(spacing: 6) {
                ForEach(compact ? Array(musicPresets.prefix(6)) : musicPresets) { p in
                    let on = music.active == p.id
                    Button { music.play(p) } label: {
                        Text(tr(p.name)).font(.system(size: 11)).lineLimit(1)
                            .padding(.horizontal, 10).padding(.vertical, 4)
                            .background(on ? T.accent.opacity(0.25) : T.surface, in: Capsule())
                            .overlay(Capsule().stroke(on ? T.accent : T.line))
                    }.buttonStyle(.plain)
                }
            }
        }
    }

    var focusBox: some View {
        HStack(spacing: 10) {
            Image(systemName: "timer").foregroundStyle(T.accent)
            if let ph = focus.phase {
                Text(String(format: "%02d:%02d", focus.remaining / 60, focus.remaining % 60)).font(.system(size: 18, weight: .semibold, design: .rounded)).monospacedDigit()
                Text(ph == "focus" ? tr("Foco") : tr("Pausa")).font(.system(size: 11)).foregroundStyle(.secondary)
                Spacer()
                Button(tr("Parar")) { focus.stop() }.controlSize(.small)
            } else {
                Text(tr("Foco")).font(.system(size: 12, weight: .medium))
                Picker("", selection: Binding(get: { focus.focusMinutes }, set: { focus.setMinutes($0) })) {
                    ForEach([15, 25, 45, 60], id: \.self) { Text("\($0) min").tag($0) }
                }.labelsHidden().frame(width: 90).controlSize(.small)
                Spacer()
                if !compact && focus.done > 0 { Text(trf("%d focos concluídos", focus.done)).font(.system(size: 10)).foregroundStyle(.tertiary) }
                Button(tr("Começar")) { focus.start() }.buttonStyle(.borderedProminent).controlSize(.small)
            }
        }
        .padding(10).background(T.surface.opacity(0.6), in: RoundedRectangle(cornerRadius: 12))
    }

    var options: some View {
        VStack(alignment: .leading, spacing: 6) {
            Toggle(tr("Tocar música sozinho quando o Claude estiver trabalhando"), isOn: Binding(get: { music.auto }, set: { music.setAuto($0) }))
            if music.auto {
                Picker(tr("Estilo"), selection: Binding(get: { music.autoPreset }, set: { music.setAutoPreset($0) })) {
                    ForEach(musicPresets) { Text(tr($0.name)).tag($0.id) }
                }.frame(width: 260)
            }
            Text(tr("O foco concluído rende XP e moedas ao pet. A música só pausa sozinha se foi o MahaBuddy que começou.")).font(.system(size: 10)).foregroundStyle(.tertiary)
            Text(tr("Spotify: precisa do app aberto no Mac e da permissão de Automação. YouTube Music: abre no navegador; pausar e pular usam as teclas de mídia.")).font(.system(size: 10)).foregroundStyle(.tertiary)
        }
        .font(.system(size: 12))
        .padding(10).background(T.surface.opacity(0.4), in: RoundedRectangle(cornerRadius: 12))
    }
}

/// Floating compact card (next to the care card).
struct MusicCard: View {
    @ObservedObject var m: Model
    var body: some View {
        MusicPanel(m: m, compact: true)
            .padding(10).frame(width: 300)
            .background(T.bg, in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(T.line))
    }
}
