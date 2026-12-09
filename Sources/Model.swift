import SwiftUI
import AppKit

struct Node: Identifiable, Hashable {
    let url: URL
    let name: String
    let isDir: Bool
    var depth: Int
    let size: Int64
    let mtime: Date?
    var rel: String = ""
    var id: String { url.path }
    var ext: String { url.pathExtension.lowercased() }
}

let ignoredNames: Set<String> = [".git", "node_modules", ".DS_Store", "__pycache__", ".venv", "venv", ".next", ".cache", ".pytest_cache", ".Trash", ".idea", ".mypy_cache"]

final class Explorer: ObservableObject {
    @Published var root: URL
    @Published var rows: [Node] = []
    @Published var results: [Node] = []
    @Published var expanded: Set<String> = []
    @Published var selection: Set<String> = [] { didSet { if selection != oldValue { schedulePreview() } } }
    @Published var renaming: String?
    @Published var favs: [String] = UserDefaults.standard.stringArray(forKey: "favFolders") ?? []
    var qlProc: Process?

    func addFav(_ path: String) {
        guard isDir(URL(fileURLWithPath: path)), !favs.contains(path) else { return }
        favs.append(path); UserDefaults.standard.set(favs, forKey: "favFolders")
    }
    func removeFav(_ path: String) { favs.removeAll { $0 == path }; UserDefaults.standard.set(favs, forKey: "favFolders") }

    /// Pré-visualização do macOS (Quick Look) do que está selecionado; Espaço de novo fecha.
    func quickLook(_ paths: Set<String>? = nil) {
        if let q = qlProc, q.isRunning { q.terminate(); qlProc = nil; return }
        let list = urls(paths ?? selection).filter { FileManager.default.fileExists(atPath: $0.path) }
        guard !list.isEmpty else { return }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/qlmanage")
        p.arguments = ["-p"] + list.map { $0.path }
        p.standardOutput = FileHandle.nullDevice; p.standardError = FileHandle.nullDevice
        try? p.run(); qlProc = p
    }

    func askClaude(_ paths: Set<String>? = nil) {
        let list = urls(paths ?? selection).map { $0.path }
        guard !list.isEmpty else { return }
        (NSApp.delegate as? AppDelegate)?.askAboutFiles(list)
    }
    @Published var filter = "" { didSet { scheduleSearch() } }
    @Published var showAll = false { didSet { cache.removeAll(); rebuild(); scheduleSearch() } }
    @Published var status = ""
    @Published var accessError: String?
    @Published var preview: Preview = .none
    @Published var previewNode: Node?
    @Published var canToggle = false
    @Published var runScripts = false { didSet { schedulePreview() } }
    @Published var showSource = false { didSet { schedulePreview() } }
    @Published var focusSearch = 0
    @Published var canPaste = false

    let fm = FileManager.default
    var cache: [String: [Node]] = [:]
    var stamps: [String: Date] = [:]
    var cutChange = -1
    var undoStack: [(label: String, run: () -> Void)] = []
    var previewWork: DispatchWorkItem?
    var searchWork: DispatchWorkItem?
    var statusWork: DispatchWorkItem?
    var timer: Timer?

    init() {
        let saved = UserDefaults.standard.string(forKey: "root")
        let home = workspaceDir
        root = URL(fileURLWithPath: saved ?? (fm.fileExists(atPath: home) ? home : NSHomeDirectory()))
        rebuild()
        timer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in self?.poll() }
    }

    // MARK: árvore

    func mtime(_ path: String) -> Date? {
        (try? fm.attributesOfItem(atPath: path))?[.modificationDate] as? Date
    }

    func list(_ dir: URL) -> [Node] {
        let keys: [URLResourceKey] = [.isDirectoryKey, .fileSizeKey, .contentModificationDateKey]
        let urls: [URL]
        do { urls = try fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: keys, options: []) }
        catch {
            if dir.path == root.path {
                let msg = tr("Sem permissão para abrir esta pasta. Libere em Ajustes do Sistema › Privacidade e Segurança › Acesso total ao disco (ClaudeBuddy).")
                DispatchQueue.main.async { self.accessError = msg }
            }
            return []
        }
        if dir.path == root.path { DispatchQueue.main.async { if self.accessError != nil { self.accessError = nil } } }
        var out: [Node] = []
        for u in urls {
            let name = u.lastPathComponent
            if !showAll && ignoredNames.contains(name) { continue }
            let v = try? u.resourceValues(forKeys: Set(keys))
            out.append(Node(url: u, name: name, isDir: v?.isDirectory ?? false, depth: 0, size: Int64(v?.fileSize ?? 0), mtime: v?.contentModificationDate))
        }
        return out.sorted { a, b in a.isDir != b.isDir ? a.isDir : a.name.localizedStandardCompare(b.name) == .orderedAscending }
    }

    func flatten(_ dir: URL, depth: Int, into out: inout [Node]) {
        let key = dir.path
        if cache[key] == nil { cache[key] = list(dir); stamps[key] = mtime(key) }
        for var n in cache[key] ?? [] {
            n.depth = depth
            out.append(n)
            if n.isDir && expanded.contains(n.id) { flatten(n.url, depth: depth + 1, into: &out) }
            if out.count > 6000 { return }
        }
    }

    func rebuild() {
        var o: [Node] = []
        flatten(root, depth: 0, into: &o)
        rows = o
        canPaste = NSPasteboard.general.canReadObject(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true])
    }

    func poll() {
        var changed = false
        for key in Array(cache.keys) where mtime(key) != stamps[key] {
            cache[key] = nil
            changed = true
        }
        if changed { rebuild() }
        let can = NSPasteboard.general.canReadObject(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true])
        if can != canPaste { canPaste = can }
    }

    func toggle(_ n: Node) {
        guard n.isDir else { return }
        if expanded.contains(n.id) {
            expanded = expanded.filter { $0 != n.id && !$0.hasPrefix(n.id + "/") }
        } else {
            expanded.insert(n.id)
        }
        rebuild()
    }

    func expandTo(_ dir: URL) {
        var p = dir.path
        while p.hasPrefix(root.path) && p != root.path {
            expanded.insert(p)
            p = (p as NSString).deletingLastPathComponent
        }
    }

    func setRoot(_ url: URL) {
        root = url
        accessError = nil
        UserDefaults.standard.set(url.path, forKey: "root")
        expanded = []
        cache.removeAll()
        selection = []
        filter = ""
        rebuild()
    }

    func reload() { cache.removeAll(); rebuild(); scheduleSearch(); say("Atualizado") }

    func say(_ s: String) {
        status = tr(s)
        statusWork?.cancel()
        let w = DispatchWorkItem { [weak self] in self?.status = "" }
        statusWork = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 5, execute: w)
    }

    func fail(_ e: Error) { say(tr("Erro:") + " " + e.localizedDescription) }

    // MARK: busca

    func scheduleSearch() {
        searchWork?.cancel()
        let q = filter.trimmingCharacters(in: .whitespaces)
        if q.isEmpty { results = []; return }
        let w = DispatchWorkItem { [weak self] in
            guard let self else { return }
            let root = self.root, showAll = self.showAll
            DispatchQueue.global(qos: .userInitiated).async {
                var out: [Node] = []
                let keys: [URLResourceKey] = [.isDirectoryKey, .fileSizeKey, .contentModificationDateKey]
                if let en = FileManager.default.enumerator(at: root, includingPropertiesForKeys: keys, options: [.skipsPackageDescendants]) {
                    var visited = 0
                    for case let u as URL in en {
                        visited += 1
                        if visited > 40000 { break }
                        let name = u.lastPathComponent
                        let v = try? u.resourceValues(forKeys: Set(keys))
                        let isDir = v?.isDirectory ?? false
                        if !showAll && ignoredNames.contains(name) { if isDir { en.skipDescendants() }; continue }
                        if name.range(of: q, options: [.caseInsensitive, .diacriticInsensitive]) != nil {
                            let rel = ((u.deletingLastPathComponent().path as NSString).replacingOccurrences(of: root.path, with: "") as String)
                            out.append(Node(url: u, name: name, isDir: isDir, depth: 0, size: Int64(v?.fileSize ?? 0), mtime: v?.contentModificationDate, rel: rel))
                            if out.count >= 400 { break }
                        }
                    }
                }
                DispatchQueue.main.async { if self.filter.trimmingCharacters(in: .whitespaces) == q { self.results = out } }
            }
        }
        searchWork = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25, execute: w)
    }

    // MARK: prévia

    func node(for path: String) -> Node? {
        rows.first { $0.id == path } ?? results.first { $0.id == path }
    }

    func schedulePreview() {
        previewWork?.cancel()
        let w = DispatchWorkItem { [weak self] in self?.buildPreview() }
        previewWork = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12, execute: w)
    }

    func buildPreview() {
        let sel = selection
        if sel.isEmpty { preview = .none; previewNode = nil; canToggle = false; return }
        if sel.count > 1 { preview = .message("\(sel.count) itens selecionados"); previewNode = nil; canToggle = false; return }
        let path = sel.first!
        let url = URL(fileURLWithPath: path)
        let n = node(for: path) ?? Node(url: url, name: url.lastPathComponent, isDir: false, depth: 0, size: 0, mtime: nil)
        previewNode = n
        if n.isDir {
            let count = (try? fm.contentsOfDirectory(atPath: path).filter { showAll || !ignoredNames.contains($0) }.count) ?? 0
            preview = .message("Pasta · \(count) \(count == 1 ? "item" : "itens")")
            canToggle = false
            return
        }
        let src = showSource, scripts = runScripts
        DispatchQueue.global(qos: .userInitiated).async {
            let (p, toggle) = makePreview(url, showSource: src, runScripts: scripts)
            DispatchQueue.main.async {
                guard self.selection == sel else { return }
                self.preview = p
                self.canToggle = toggle
            }
        }
    }

    func handleLink(_ url: URL) {
        if url.scheme == "http" || url.scheme == "https" || url.scheme == "mailto" { NSWorkspace.shared.open(url); return }
        if url.isFileURL {
            let p = url.path
            guard fm.fileExists(atPath: p) else { say(trf("Não encontrado: %@", url.lastPathComponent)); return }
            if p.hasPrefix(root.path) {
                expandTo(url.deletingLastPathComponent())
                rebuild()
                selection = [p]
            } else { NSWorkspace.shared.open(url) }
        }
    }

    // MARK: helpers de arquivos

    func urls(_ paths: Set<String>) -> [URL] { paths.sorted().map { URL(fileURLWithPath: $0) } }

    func isDir(_ url: URL) -> Bool {
        var d: ObjCBool = false
        return fm.fileExists(atPath: url.path, isDirectory: &d) && d.boolValue
    }

    func targetDir(_ paths: Set<String>? = nil) -> URL {
        let p = paths ?? selection
        if let first = p.sorted().first {
            let u = URL(fileURLWithPath: first)
            return isDir(u) ? u : u.deletingLastPathComponent()
        }
        return root
    }

    func unique(in dir: URL, base: String, ext: String, copy: Bool) -> URL {
        let suffix = copy ? " cópia" : ""
        func make(_ n: Int) -> URL {
            let mid = n <= 1 ? suffix : (copy ? "\(suffix) \(n)" : " \(n)")
            let name = base + mid + (ext.isEmpty ? "" : ".\(ext)")
            return dir.appendingPathComponent(name)
        }
        var n = copy ? 1 : 0
        var u = make(n)
        if !copy && !fm.fileExists(atPath: u.path) { return u }
        if copy { u = make(1); if !fm.fileExists(atPath: u.path) { return u }; n = 2 } else { n = 2 }
        while fm.fileExists(atPath: make(n).path) { n += 1 }
        u = make(n)
        return u
    }

    func uniqueFor(_ src: URL, in dir: URL, copy: Bool) -> URL {
        let ext = src.pathExtension
        let base = ext.isEmpty ? src.lastPathComponent : String(src.lastPathComponent.dropLast(ext.count + 1))
        let direct = dir.appendingPathComponent(src.lastPathComponent)
        if !fm.fileExists(atPath: direct.path) { return direct }
        return unique(in: dir, base: base, ext: ext, copy: copy)
    }

    func refreshAfterChange(select: [URL]? = nil, expand dir: URL? = nil) {
        cache.removeAll()
        if let dir { expandTo(dir) }
        rebuild()
        scheduleSearch()
        if let select { selection = Set(select.map { $0.path }) }
    }

    func pushUndo(_ label: String, _ run: @escaping () -> Void) {
        undoStack.append((label, run))
        if undoStack.count > 30 { undoStack.removeFirst() }
    }

    func undo() {
        guard let last = undoStack.popLast() else { say("Nada para desfazer"); return }
        last.run()
        say(trf("Desfeito: %@", last.label))
    }

    // MARK: operações

    func newItem(folder: Bool, in paths: Set<String>? = nil) {
        let dir = targetDir(paths)
        let url = folder ? unique(in: dir, base: "Nova pasta", ext: "", copy: false) : unique(in: dir, base: "Novo arquivo", ext: "txt", copy: false)
        do {
            if folder { try fm.createDirectory(at: url, withIntermediateDirectories: false) } else { try Data().write(to: url) }
            refreshAfterChange(select: [url], expand: dir)
            renaming = url.path
            pushUndo(tr("criar") + " " + url.lastPathComponent) { [weak self] in self?.trashURLs([url], recordUndo: false) }
        } catch { fail(error) }
    }

    func beginRename(_ paths: Set<String>? = nil) {
        let p = paths ?? selection
        guard p.count == 1, let one = p.first else { return }
        selection = [one]
        renaming = one
    }

    func commitRename(_ path: String, to newName: String) {
        renaming = nil
        let name = newName.trimmingCharacters(in: .whitespaces)
        let old = URL(fileURLWithPath: path)
        guard !name.isEmpty, !name.contains("/"), name != old.lastPathComponent else { return }
        let new = old.deletingLastPathComponent().appendingPathComponent(name)
        if fm.fileExists(atPath: new.path) { say(trf("Já existe um item chamado “%@”", name)); return }
        do {
            try fm.moveItem(at: old, to: new)
            expanded = Set(expanded.map { $0 == old.path ? new.path : ($0.hasPrefix(old.path + "/") ? new.path + $0.dropFirst(old.path.count) : $0) })
            refreshAfterChange(select: [new])
            pushUndo(tr("renomear") + " " + old.lastPathComponent) { [weak self] in
                try? self?.fm.moveItem(at: new, to: old)
                self?.refreshAfterChange(select: [old])
            }
        } catch { fail(error) }
    }

    func copy(_ paths: Set<String>? = nil, cut: Bool = false) {
        let list = urls(paths ?? selection)
        guard !list.isEmpty else { return }
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.writeObjects(list as [NSURL])
        cutChange = cut ? pb.changeCount : -1
        canPaste = true
        say(cut ? "Recortado: \(list.count) item(ns)" : "Copiado: \(list.count) item(ns)")
    }

    func paste(into paths: Set<String>? = nil) {
        let pb = NSPasteboard.general
        guard let list = pb.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL], !list.isEmpty else { return }
        let dir = targetDir(paths)
        let isCut = cutChange == pb.changeCount
        var made: [(from: URL, to: URL)] = []
        for src in list {
            if isDir(src) && (dir.path == src.path || dir.path.hasPrefix(src.path + "/")) { say("Não dá para colar uma pasta dentro dela mesma"); continue }
            do {
                if isCut {
                    if src.deletingLastPathComponent().path == dir.path { continue }
                    let dest = uniqueFor(src, in: dir, copy: false)
                    try fm.moveItem(at: src, to: dest)
                    made.append((src, dest))
                } else {
                    let dest = uniqueFor(src, in: dir, copy: true)
                    try fm.copyItem(at: src, to: dest)
                    made.append((src, dest))
                }
            } catch { fail(error) }
        }
        guard !made.isEmpty else { return }
        if isCut { cutChange = -1 }
        refreshAfterChange(select: made.map { $0.to }, expand: dir)
        if isCut {
            pushUndo(tr("mover")) { [weak self] in
                for m in made { try? self?.fm.moveItem(at: m.to, to: m.from) }
                self?.refreshAfterChange(select: made.map { $0.from })
            }
        } else {
            pushUndo(tr("colar")) { [weak self] in self?.trashURLs(made.map { $0.to }, recordUndo: false) }
        }
        say(trf(isCut ? "Movido: %lld item(ns)" : "Colado: %lld item(ns)", made.count))
    }

    func duplicate(_ paths: Set<String>? = nil) {
        var made: [URL] = []
        for src in urls(paths ?? selection) {
            let dest = unique(in: src.deletingLastPathComponent(), base: src.pathExtension.isEmpty ? src.lastPathComponent : String(src.lastPathComponent.dropLast(src.pathExtension.count + 1)), ext: src.pathExtension, copy: true)
            do { try fm.copyItem(at: src, to: dest); made.append(dest) } catch { fail(error) }
        }
        guard !made.isEmpty else { return }
        refreshAfterChange(select: made)
        pushUndo(tr("duplicar")) { [weak self] in self?.trashURLs(made, recordUndo: false) }
    }

    func move(_ list: [URL], to dir: URL) {
        var made: [(from: URL, to: URL)] = []
        for src in list {
            if src.deletingLastPathComponent().path == dir.path { continue }
            if isDir(src) && (dir.path == src.path || dir.path.hasPrefix(src.path + "/")) { say("Não dá para mover uma pasta para dentro dela mesma"); continue }
            do {
                let dest = uniqueFor(src, in: dir, copy: false)
                try fm.moveItem(at: src, to: dest)
                made.append((src, dest))
            } catch { fail(error) }
        }
        guard !made.isEmpty else { return }
        refreshAfterChange(select: made.map { $0.to }, expand: dir)
        pushUndo(tr("mover")) { [weak self] in
            for m in made { try? self?.fm.moveItem(at: m.to, to: m.from) }
            self?.refreshAfterChange(select: made.map { $0.from })
        }
        say(trf("Movido: %lld item(ns)", made.count))
    }

    var inTrash: Bool { root.path.hasPrefix(NSHomeDirectory() + "/.Trash") }

    func trash(_ paths: Set<String>? = nil) {
        let list = urls(paths ?? selection)
        guard !list.isEmpty else { return }
        if inTrash {
            let a = NSAlert()
            a.messageText = list.count == 1 ? trf("Apagar “%@” definitivamente?", list[0].lastPathComponent) : trf("Apagar %lld itens definitivamente?", list.count)
            a.informativeText = tr("Isso não pode ser desfeito.")
            a.alertStyle = .warning
            a.addButton(withTitle: tr("Apagar definitivamente"))
            a.addButton(withTitle: tr("Cancelar"))
            if a.runModal() != .alertFirstButtonReturn { return }
            var n = 0
            for u in list { do { try fm.removeItem(at: u); n += 1 } catch { fail(error) } }
            selection = []
            refreshAfterChange()
            say(trf("Apagado: %lld item(ns)", n))
            return
        }
        if list.count > 5 {
            let a = NSAlert()
            a.messageText = trf("Mover %lld itens para a Lixeira?", list.count)
            a.informativeText = tr("Você pode recuperá-los da Lixeira ou desfazer com ⌘Z.")
            a.addButton(withTitle: tr("Mover para a Lixeira"))
            a.addButton(withTitle: tr("Cancelar"))
            if a.runModal() != .alertFirstButtonReturn { return }
        }
        trashURLs(list, recordUndo: true)
    }

    func trashURLs(_ list: [URL], recordUndo: Bool) {
        var moved: [(from: URL, trashed: URL)] = []
        for u in list {
            var res: NSURL?
            do {
                try fm.trashItem(at: u, resultingItemURL: &res)
                if let r = res { moved.append((u, r as URL)) }
            } catch { fail(error) }
        }
        guard !moved.isEmpty else { return }
        selection = selection.subtracting(moved.map { $0.from.path })
        refreshAfterChange()
        if recordUndo {
            pushUndo(tr("lixeira")) { [weak self] in
                guard let self else { return }
                var back: [URL] = []
                for m in moved {
                    let dest = self.fm.fileExists(atPath: m.from.path) ? self.uniqueFor(m.from, in: m.from.deletingLastPathComponent(), copy: true) : m.from
                    try? self.fm.moveItem(at: m.trashed, to: dest)
                    back.append(dest)
                }
                self.refreshAfterChange(select: back)
            }
        }
        say(trf("Na Lixeira: %lld item(ns) — ⌘Z desfaz", moved.count))
    }

    func open(_ paths: Set<String>? = nil) {
        let list = urls(paths ?? selection)
        if list.count == 1, isDir(list[0]), let n = node(for: list[0].path) { toggle(n); return }
        for u in list { NSWorkspace.shared.open(u) }
    }

    func reveal(_ paths: Set<String>? = nil) {
        let list = urls(paths ?? selection)
        NSWorkspace.shared.activateFileViewerSelecting(list.isEmpty ? [root] : list)
    }

    func copyPath(_ paths: Set<String>? = nil) {
        let p = (paths ?? selection).sorted().joined(separator: "\n")
        guard !p.isEmpty else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(p, forType: .string)
        say("Caminho copiado")
    }

    func chooseRoot() {
        let p = NSOpenPanel()
        p.canChooseDirectories = true
        p.canChooseFiles = false
        p.directoryURL = root
        p.prompt = tr("Abrir pasta")
        if p.runModal() == .OK, let u = p.url { setRoot(u) }
    }

    /// Shows a file (e.g. one mentioned in a chat) in the preview: moves the tree to its folder and selects it.
    func showFile(_ path: String) {
        let p = (path as NSString).expandingTildeInPath
        guard fm.fileExists(atPath: p) else { say(trf("Não encontrado: %@", (p as NSString).lastPathComponent)); return }
        runScripts = false
        if !p.hasPrefix(root.path) { setRoot(URL(fileURLWithPath: (p as NSString).deletingLastPathComponent)) }
        expandTo(URL(fileURLWithPath: p).deletingLastPathComponent())
        rebuild()
        selection = [p]
    }

    func goUp() { setRoot(root.deletingLastPathComponent()) }
    func goHome() { setRoot(URL(fileURLWithPath: workspaceDir)) }

    /// Ir para uma pasta digitada (aceita ~ e caminhos relativos ao início).
    func goTo(_ text: String) {
        var p = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if p.isEmpty { return }
        p = (p as NSString).expandingTildeInPath
        if !p.hasPrefix("/") { p = NSHomeDirectory() + "/" + p }
        var d: ObjCBool = false
        if fm.fileExists(atPath: p, isDirectory: &d) {
            setRoot(URL(fileURLWithPath: d.boolValue ? p : (p as NSString).deletingLastPathComponent))
        } else { say("Pasta não encontrada") }
    }
}
