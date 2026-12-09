import Foundation
import SwiftUI
import AppKit

// MARK: - Notes (plain .md files in a folder the user owns)

struct NoteItem: Identifiable, Equatable {
    var id: String { path }
    let path: String
    let title: String
    let date: Date
    let preview: String
}

final class NotesStore: ObservableObject {
    static let shared = NotesStore()
    @Published var notes: [NoteItem] = []
    @Published var current: String?          // path of the open note
    @Published var text = "" { didSet { if !loading { scheduleSave() } } }
    @Published var preview = false
    @Published var note = ""
    private var loading = false
    private var saveWork: DispatchWorkItem?

    var dir: String {
        UserDefaults.standard.string(forKey: "notesDir") ?? NSHomeDirectory() + "/Documents/MahaBuddy Notes"
    }

    func reload() {
        let fm = FileManager.default
        try? fm.createDirectory(atPath: dir, withIntermediateDirectories: true)
        var out: [NoteItem] = []
        for f in (try? fm.contentsOfDirectory(atPath: dir)) ?? [] where f.hasSuffix(".md") {
            let p = dir + "/" + f
            let d = (try? fm.attributesOfItem(atPath: p)[.modificationDate] as? Date) ?? Date()
            let body = (try? String(contentsOfFile: p, encoding: .utf8)) ?? ""
            out.append(NoteItem(path: p, title: Self.title(of: body, fallback: (f as NSString).deletingPathExtension), date: d,
                                preview: String(body.split(separator: "\n").dropFirst().prefix(2).joined(separator: " ").prefix(120))))
        }
        notes = out.sorted { $0.date > $1.date }
    }

    static func title(of body: String, fallback: String) -> String {
        for l in body.split(separator: "\n") {
            let t = l.trimmingCharacters(in: CharacterSet(charactersIn: "# ").union(.whitespaces))
            if !t.isEmpty { return String(t.prefix(80)) }
        }
        return fallback
    }

    func open(_ path: String) {
        flush()
        loading = true
        text = (try? String(contentsOfFile: path, encoding: .utf8)) ?? ""
        loading = false
        current = path; preview = false; note = ""
    }

    func close() { flush(); current = nil; reload() }

    @discardableResult
    func create(_ body: String = "", name: String? = nil) -> String {
        flush()
        try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd HH-mm-ss"
        let path = dir + "/" + (name ?? "Nota " + f.string(from: Date())) + ".md"
        if !FileManager.default.fileExists(atPath: path) { try? body.write(toFile: path, atomically: true, encoding: .utf8) }
        open(path); reload()
        return path
    }

    /// One note per day, created on first use.
    func today() {
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"
        let day = f.string(from: Date())
        let path = dir + "/Hoje " + day + ".md"
        if FileManager.default.fileExists(atPath: path) { open(path); return }
        let h = DateFormatter(); h.dateFormat = "dd/MM/yyyy"
        create("# " + h.string(from: Date()) + "\n\n## " + tr("Tarefas") + "\n- [ ] \n\n## " + tr("Anotações") + "\n", name: "Hoje " + day)
    }

    private func scheduleSave() {
        saveWork?.cancel()
        let w = DispatchWorkItem { [weak self] in self?.flush() }
        saveWork = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6, execute: w)
    }

    func flush() {
        saveWork?.cancel()
        guard let p = current else { return }
        try? text.write(toFile: p, atomically: true, encoding: .utf8)
    }

    func delete() {
        guard let p = current else { return }
        saveWork?.cancel()
        try? FileManager.default.trashItem(at: URL(fileURLWithPath: p), resultingItemURL: nil)
        current = nil; reload()
    }

    func appendLine(_ s: String) {
        text += (text.isEmpty || text.hasSuffix("\n") ? "" : "\n") + s
    }

    /// Optional: copy the note to Apple Notes (needs the Automation permission the first time).
    func sendToAppleNotes() {
        let title = Self.title(of: text, fallback: "MahaBuddy")
        func esc(_ s: String) -> String { s.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;").replacingOccurrences(of: ">", with: "&gt;") }
        let html = text.split(separator: "\n", omittingEmptySubsequences: false).map { "<div>" + (esc(String($0)).isEmpty ? "<br>" : esc(String($0))) + "</div>" }.joined()
        let script = "on run argv\n tell application \"Notes\" to make new note with properties {name:item 1 of argv, body:item 2 of argv}\nend run"
        note = tr("Enviando ao Notas…")
        DispatchQueue.global(qos: .utility).async {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
            p.arguments = ["-e", script, title, html]
            let err = Pipe(); p.standardError = err; p.standardOutput = Pipe()
            try? p.run(); p.waitUntilExit()
            let ok = p.terminationStatus == 0
            DispatchQueue.main.async { self.note = ok ? tr("Copiada para o app Notas.") : tr("Permita o MahaBuddy controlar o Notas em Ajustes ▸ Privacidade ▸ Automação.") }
        }
    }
}

// MARK: - Snippets (saved prompts)

struct Snippet: Codable, Identifiable, Equatable {
    var id = UUID().uuidString
    var title: String
    var text: String
}

final class SnippetStore: ObservableObject {
    static let shared = SnippetStore()
    @Published var items: [Snippet] = []
    private var file: String { NSHomeDirectory() + "/.claude/buddy/snippets.json" }

    init() {
        if let d = FileManager.default.contents(atPath: file), let l = try? JSONDecoder().decode([Snippet].self, from: d) { items = l }
        else {
            items = [
                Snippet(title: "Revisar o diff", text: "Revise as mudanças não commitadas (git diff). Aponte bugs, riscos e simplificações, do mais grave ao menos grave."),
                Snippet(title: "Explicar este erro", text: "Explique este erro e proponha a correção mais simples:\n\n{clipboard}"),
                Snippet(title: "Escrever testes", text: "Escreva testes para o código que acabamos de alterar, cobrindo os casos de borda."),
                Snippet(title: "Resumir", text: "Resuma o texto abaixo em 5 tópicos curtos:\n\n{clipboard}"),
            ]
            save()
        }
    }
    func save() {
        try? FileManager.default.createDirectory(atPath: NSHomeDirectory() + "/.claude/buddy", withIntermediateDirectories: true)
        if let d = try? JSONEncoder().encode(items) { try? d.write(to: URL(fileURLWithPath: file)) }
    }
    func add(_ title: String, _ text: String) { items.append(Snippet(title: title, text: text)); save() }
    func remove(_ s: Snippet) { items.removeAll { $0.id == s.id }; save() }

    /// "{clipboard}" is replaced by the current clipboard text.
    func expand(_ s: Snippet) -> String {
        s.text.replacingOccurrences(of: "{clipboard}", with: NSPasteboard.general.string(forType: .string) ?? "")
    }
}

// MARK: - Clipboard history (opt-in, memory only)

struct ClipItem: Identifiable, Equatable {
    let id = UUID()
    let text: String
    let date: Date
}

final class ClipStore: ObservableObject {
    static let shared = ClipStore()
    @Published var enabled: Bool = UserDefaults.standard.bool(forKey: "clipOn")
    @Published var items: [ClipItem] = []
    private var lastCount = NSPasteboard.general.changeCount

    func setEnabled(_ v: Bool) {
        enabled = v; UserDefaults.standard.set(v, forKey: "clipOn")
        lastCount = NSPasteboard.general.changeCount
        if !v { items = [] }
    }

    /// Called from the main poll. Skips password-manager and transient copies, long text and duplicates.
    func tick() {
        guard enabled else { return }
        let pb = NSPasteboard.general
        guard pb.changeCount != lastCount else { return }
        lastCount = pb.changeCount
        let types = Set((pb.types ?? []).map(\.rawValue))
        if !types.isDisjoint(with: ["org.nspasteboard.ConcealedType", "org.nspasteboard.TransientType", "org.nspasteboard.AutoGeneratedType", "com.agilebits.onepassword"]) { return }
        guard let s = pb.string(forType: .string)?.trimmingCharacters(in: .whitespacesAndNewlines), !s.isEmpty, s.count <= 8000 else { return }
        items.removeAll { $0.text == s }
        items.insert(ClipItem(text: s, date: Date()), at: 0)
        if items.count > 30 { items.removeLast(items.count - 30) }
    }

    func copy(_ i: ClipItem) {
        let pb = NSPasteboard.general
        pb.clearContents(); pb.setString(i.text, forType: .string)
        lastCount = pb.changeCount
    }
}

// MARK: - UI

private func sendToClaude(_ t: String) { (NSApp.delegate as? AppDelegate)?.submitQuick(t) }

struct NotesTab: View {
    @ObservedObject var m: Model
    @ObservedObject var notes = NotesStore.shared
    @State private var sub = "notes"

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if notes.current == nil || sub != "notes" {
                Picker("", selection: $sub) {
                    Text(tr("Notas")).tag("notes")
                    Text(tr("Snippets")).tag("snips")
                    Text(tr("Clipboard")).tag("clip")
                }.pickerStyle(.segmented).labelsHidden()
            }
            switch sub {
            case "snips": SnippetsView()
            case "clip": ClipView()
            default: if notes.current != nil { NoteEditor() } else { NotesList() }
            }
        }
        .padding(.top, 4)
        .onAppear { notes.reload(); if m.pendingQuickNote { m.pendingQuickNote = false; sub = "notes"; notes.create() } }
        .onChange(of: m.pendingQuickNote) { _, v in if v { m.pendingQuickNote = false; sub = "notes"; notes.create() } }
    }
}

struct NotesList: View {
    @ObservedObject var notes = NotesStore.shared
    @State private var q = ""

    var shown: [NoteItem] {
        q.isEmpty ? notes.notes : notes.notes.filter { $0.title.localizedCaseInsensitiveContains(q) || $0.preview.localizedCaseInsensitiveContains(q) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Button { notes.create() } label: { Label(tr("Nova nota"), systemImage: "square.and.pencil") }.buttonStyle(.borderedProminent).controlSize(.small)
                Button { notes.today() } label: { Label(tr("Hoje"), systemImage: "sun.max") }.controlSize(.small)
                Spacer()
                Button { NSWorkspace.shared.open(URL(fileURLWithPath: notes.dir)) } label: { Image(systemName: "folder") }.buttonStyle(.plain).help(tr("Abrir a pasta das notas"))
            }
            TextField(tr("Buscar nas notas"), text: $q).textFieldStyle(.roundedBorder)
            if shown.isEmpty {
                Text(tr("Nenhuma nota ainda. Atalho global: crie uma nota de qualquer app.")).font(.system(size: 11)).foregroundStyle(.secondary)
            }
            ScrollView {
                VStack(spacing: 6) {
                    ForEach(shown) { n in
                        VStack(alignment: .leading, spacing: 2) {
                            HStack {
                                Text(n.title).font(.system(size: 12, weight: .semibold)).lineLimit(1)
                                Spacer()
                                Text(n.date, style: .relative).font(.system(size: 10)).foregroundStyle(.tertiary)
                            }
                            if !n.preview.isEmpty { Text(n.preview).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(2) }
                        }
                        .padding(8).frame(maxWidth: .infinity, alignment: .leading)
                        .background(T.surface.opacity(0.6), in: RoundedRectangle(cornerRadius: 8))
                        .contentShape(Rectangle()).onTapGesture { notes.open(n.path) }
                    }
                }
            }
            if !notes.note.isEmpty { Text(notes.note).font(.system(size: 11)).foregroundStyle(.orange) }
        }
    }
}

struct NoteEditor: View {
    @ObservedObject var notes = NotesStore.shared
    @State private var confirmDelete = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Button { notes.close() } label: { Label(tr("Notas"), systemImage: "chevron.left") }.buttonStyle(.plain).font(.system(size: 12))
                Spacer()
                Button { notes.appendLine("- [ ] ") } label: { Image(systemName: "checklist") }.buttonStyle(.plain).help(tr("Adicionar item de checklist"))
                Button { notes.preview.toggle() } label: { Image(systemName: notes.preview ? "pencil" : "eye") }.buttonStyle(.plain).help(notes.preview ? tr("Editar") : tr("Visualizar"))
                Button { notes.sendToAppleNotes() } label: { Image(systemName: "note.text") }.buttonStyle(.plain).help(tr("Copiar para o app Notas"))
                Button { confirmDelete = true } label: { Image(systemName: "trash") }.buttonStyle(.plain).help(tr("Mover para a Lixeira"))
                    .confirmationDialog(tr("Mover esta nota para a Lixeira?"), isPresented: $confirmDelete) {
                        Button(tr("Mover para a Lixeira"), role: .destructive) { notes.delete() }
                    }
            }
            if notes.preview {
                ScrollView { MarkdownView(text: notes.text).frame(maxWidth: .infinity, alignment: .leading).padding(8) }
                    .background(T.surface.opacity(0.4), in: RoundedRectangle(cornerRadius: 8))
            } else {
                TextEditor(text: $notes.text).font(.system(size: 13)).scrollContentBackground(.hidden)
                    .padding(6).background(T.surface.opacity(0.4), in: RoundedRectangle(cornerRadius: 8))
            }
            HStack {
                Button { notes.flush(); sendToClaude(tr("Leia esta nota e me ajude a avançar com ela:") + "\n\n" + notes.text) } label: {
                    Label(tr("Mandar ao Claude"), systemImage: "paperplane")
                }.controlSize(.small).disabled(notes.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                Spacer()
                if !notes.note.isEmpty { Text(notes.note).font(.system(size: 10)).foregroundStyle(.orange) }
            }
        }
    }
}

struct SnippetsView: View {
    @ObservedObject var store = SnippetStore.shared
    @State private var title = ""
    @State private var text = ""
    @State private var adding = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(tr("Prompts salvos")).font(.system(size: 14, weight: .semibold))
                Spacer()
                Button { adding.toggle() } label: { Label(tr("Novo"), systemImage: "plus") }.controlSize(.small)
            }
            if adding {
                VStack(alignment: .leading, spacing: 6) {
                    TextField(tr("Título"), text: $title).textFieldStyle(.roundedBorder)
                    TextEditor(text: $text).font(.system(size: 12)).frame(height: 80).padding(4).background(T.surface.opacity(0.5), in: RoundedRectangle(cornerRadius: 6))
                    Text(tr("Use {clipboard} para inserir o que você copiou.")).font(.system(size: 10)).foregroundStyle(.tertiary)
                    HStack { Spacer(); Button(tr("Salvar")) {
                        if !title.isEmpty && !text.isEmpty { store.add(title, text); title = ""; text = ""; adding = false }
                    }.buttonStyle(.borderedProminent).controlSize(.small) }
                }
            }
            ScrollView {
                VStack(spacing: 6) {
                    ForEach(store.items) { s in
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text(s.title).font(.system(size: 12, weight: .semibold)).lineLimit(1)
                                Spacer()
                                Button { store.remove(s) } label: { Image(systemName: "xmark").font(.system(size: 9)) }.buttonStyle(.plain).foregroundStyle(.tertiary)
                            }
                            Text(s.text).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(2)
                            HStack(spacing: 6) {
                                Button(tr("Enviar ao Claude")) { sendToClaude(store.expand(s)) }.controlSize(.small)
                                Button(tr("Copiar")) { let pb = NSPasteboard.general; pb.clearContents(); pb.setString(store.expand(s), forType: .string) }.controlSize(.small)
                            }
                        }
                        .padding(8).frame(maxWidth: .infinity, alignment: .leading)
                        .background(T.surface.opacity(0.6), in: RoundedRectangle(cornerRadius: 8))
                    }
                }
            }
        }
    }
}

struct ClipView: View {
    @ObservedObject var clip = ClipStore.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Toggle(tr("Guardar o histórico do que eu copiar"), isOn: Binding(get: { clip.enabled }, set: { clip.setEnabled($0) })).font(.system(size: 12))
            Text(tr("Fica só na memória (some ao fechar o app). Itens marcados como senha pelos gerenciadores são ignorados."))
                .font(.system(size: 10)).foregroundStyle(.tertiary)
            if clip.enabled && clip.items.isEmpty { Text(tr("Copie algo e ele aparece aqui.")).font(.system(size: 11)).foregroundStyle(.secondary) }
            if clip.enabled && !clip.items.isEmpty {
                HStack { Spacer(); Button(tr("Limpar")) { clip.items = [] }.controlSize(.small) }
            }
            ScrollView {
                VStack(spacing: 6) {
                    ForEach(clip.items) { i in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(i.text).font(.system(size: 11, design: .monospaced)).lineLimit(3).frame(maxWidth: .infinity, alignment: .leading)
                            HStack(spacing: 6) {
                                Button(tr("Enviar ao Claude")) { sendToClaude(i.text) }.controlSize(.small)
                                Button(tr("Copiar")) { clip.copy(i) }.controlSize(.small)
                                Spacer()
                                Text(i.date, style: .time).font(.system(size: 10)).foregroundStyle(.tertiary)
                            }
                        }
                        .padding(8).background(T.surface.opacity(0.6), in: RoundedRectangle(cornerRadius: 8))
                    }
                }
            }
        }
    }
}
