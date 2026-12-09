import SwiftUI
import WebKit
import Quartz

// MARK: - Prévias nativas

struct WebPreview: NSViewRepresentable {
    let file: URL
    let readAccess: URL
    let js: Bool
    let onLink: (URL) -> Void

    final class Coord: NSObject, WKNavigationDelegate {
        var current: URL?
        var js = false
        var onLink: (URL) -> Void = { _ in }
        func webView(_ w: WKWebView, decidePolicyFor action: WKNavigationAction, preferences: WKWebpagePreferences, decisionHandler: @escaping (WKNavigationActionPolicy, WKWebpagePreferences) -> Void) {
            preferences.allowsContentJavaScript = js
            if action.navigationType == .linkActivated, let url = action.request.url {
                if url.fragment != nil && url.path == current?.path { decisionHandler(.allow, preferences); return }
                decisionHandler(.cancel, preferences)
                onLink(url)
                return
            }
            decisionHandler(.allow, preferences)
        }
    }

    func makeCoordinator() -> Coord { Coord() }

    func makeNSView(context: Context) -> WKWebView {
        let v = WKWebView(frame: .zero, configuration: WKWebViewConfiguration())
        v.navigationDelegate = context.coordinator
        return v
    }

    func updateNSView(_ v: WKWebView, context: Context) {
        context.coordinator.js = js
        context.coordinator.onLink = onLink
        if context.coordinator.current != file {
            context.coordinator.current = file
            v.loadFileURL(file, allowingReadAccessTo: readAccess)
        }
    }
}

struct QLView: NSViewRepresentable {
    let url: URL
    func makeNSView(context: Context) -> QLPreviewView {
        let v = QLPreviewView(frame: .zero, style: .normal)!
        v.previewItem = url as NSURL
        return v
    }
    func updateNSView(_ v: QLPreviewView, context: Context) {
        if (v.previewItem as? NSURL) as URL? != url { v.previewItem = url as NSURL }
    }
    static func dismantleNSView(_ v: QLPreviewView, coordinator: ()) { v.close() }
}

/// Verdadeiro quando a árvore roda dentro do cartão do Buddy (menos colunas, barra enxuta).
var explorerCompact = false

// MARK: - Ícones

func iconFor(_ n: Node) -> (String, Color) {
    if n.isDir { return ("folder.fill", Color(red: 0.36, green: 0.62, blue: 0.95)) }
    switch n.ext {
    case "md", "markdown", "mdx": return ("doc.richtext", .cyan)
    case "csv", "tsv", "xlsx", "xls", "numbers": return ("tablecells", .green)
    case "html", "htm", "xml", "svg": return ("globe", .orange)
    case "json", "yml", "yaml", "toml": return ("curlybraces", .yellow)
    case "py", "js", "ts", "tsx", "jsx", "swift", "go", "rs", "java", "c", "cpp", "h", "cs", "rb", "php", "sh", "sql", "css", "scss": return ("chevron.left.forwardslash.chevron.right", .purple)
    case "png", "jpg", "jpeg", "gif", "webp", "heic", "bmp", "tiff", "ico": return ("photo", .pink)
    case "pdf": return ("doc.text", .red)
    case "zip", "gz", "tar", "7z": return ("doc.zipper", .gray)
    case "mp4", "mov", "mp3", "wav", "m4a": return ("play.rectangle", .indigo)
    default: return ("doc", Color.secondary)
    }
}

let dateFmt: DateFormatter = {
    let f = DateFormatter()
    f.locale = Locale(identifier: "pt_BR")
    f.dateFormat = "dd/MM/yy HH:mm"
    return f
}()

func sizeText(_ n: Node) -> String {
    n.isDir ? "" : ByteCountFormatter.string(fromByteCount: n.size, countStyle: .file)
}

// MARK: - Linha da árvore

struct RowView: View {
    @ObservedObject var m: Explorer
    let n: Node
    let showTree: Bool
    @State private var text = ""
    @FocusState private var focused: Bool

    var isRenaming: Bool { m.renaming == n.id }

    var body: some View {
        let (sym, color) = iconFor(n)
        HStack(spacing: 6) {
            if showTree { Color.clear.frame(width: CGFloat(n.depth) * 14, height: 1) }
            if showTree && n.isDir {
                Button { m.toggle(n) } label: {
                    Image(systemName: "chevron.right").font(.system(size: 9, weight: .bold))
                        .rotationEffect(.degrees(m.expanded.contains(n.id) ? 90 : 0))
                        .frame(width: 12)
                }.buttonStyle(.plain).foregroundStyle(.secondary)
            } else if showTree { Color.clear.frame(width: 12, height: 1) }
            Image(systemName: sym).foregroundStyle(color).frame(width: 18)
            if isRenaming {
                TextField("", text: $text)
                    .textFieldStyle(.roundedBorder)
                    .focused($focused)
                    .onSubmit { m.commitRename(n.id, to: text) }
                    .onExitCommand { m.renaming = nil }
                    .onAppear {
                        text = n.name
                        focused = true
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.06) {
                            if let tv = NSApp.keyWindow?.firstResponder as? NSTextView {
                                let stem = (n.name as NSString).deletingPathExtension
                                tv.setSelectedRange(NSRange(location: 0, length: n.isDir ? n.name.count : stem.count))
                            }
                        }
                    }
                    .onChange(of: focused) { _, f in if !f && m.renaming == n.id { m.commitRename(n.id, to: text) } }
            } else {
                Text(n.name).lineLimit(1).truncationMode(.middle)
                if !n.rel.isEmpty { Text(n.rel).font(.caption).foregroundStyle(.tertiary).lineLimit(1).truncationMode(.head) }
            }
            Spacer(minLength: 8)
            if !isRenaming && !explorerCompact {
                Text(n.mtime.map { dateFmt.string(from: $0) } ?? "").font(.caption).foregroundStyle(.tertiary).frame(width: 96, alignment: .trailing)
                Text(sizeText(n)).font(.caption).foregroundStyle(.tertiary).frame(width: 62, alignment: .trailing)
            }
        }
        .padding(.vertical, 1)
        .contentShape(Rectangle())
        .draggable(n.url)
        .dropDestination(for: URL.self) { urls, _ in
            m.move(urls, to: n.isDir ? n.url : n.url.deletingLastPathComponent())
            return true
        }
    }
}

// MARK: - Árvore

struct TreeView: View {
    @ObservedObject var m: Explorer

    var searching: Bool { !m.filter.trimmingCharacters(in: .whitespaces).isEmpty }
    var data: [Node] { searching ? m.results : m.rows }

    @ViewBuilder func menu(_ sel: Set<String>) -> some View {
        if sel.isEmpty {
            Button("Novo arquivo") { m.newItem(folder: false, in: []) }
            Button("Nova pasta") { m.newItem(folder: true, in: []) }
            Divider()
            Button("Colar") { m.paste(into: []) }.disabled(!m.canPaste)
            Button("Mostrar no Finder") { m.reveal([]) }
        } else {
            Button("Abrir") { m.open(sel) }
            Button(tr("Pré-visualizar  (Espaço)")) { m.quickLook(sel) }
            Button(tr("Perguntar ao Claude sobre isto")) { m.askClaude(sel) }
            if sel.count == 1, let p = sel.first, m.node(for: p)?.isDir == true {
                Button(m.favs.contains(p) ? tr("Remover dos favoritos") : tr("Adicionar aos favoritos")) {
                    if m.favs.contains(p) { m.removeFav(p) } else { m.addFav(p) }
                }
            }
            Button("Mostrar no Finder") { m.reveal(sel) }
            Divider()
            Button("Copiar") { m.copy(sel) }
            Button("Recortar") { m.copy(sel, cut: true) }
            Button("Colar") { m.paste(into: sel) }.disabled(!m.canPaste)
            Button("Duplicar") { m.duplicate(sel) }
            Divider()
            Button("Renomear") { m.beginRename(sel) }.disabled(sel.count != 1)
            Button("Copiar caminho") { m.copyPath(sel) }
            Divider()
            Button("Novo arquivo aqui") { m.newItem(folder: false, in: sel) }
            Button("Nova pasta aqui") { m.newItem(folder: true, in: sel) }
            Divider()
            Button("Mover para a Lixeira", role: .destructive) { m.trash(sel) }
        }
    }

    var body: some View {
        List(selection: $m.selection) {
            ForEach(data) { n in
                RowView(m: m, n: n, showTree: !searching)
            }
        }
        .listStyle(.inset)
        .scrollContentBackground(.hidden)
        .background(T.surface)
        .contextMenu(forSelectionType: String.self) { sel in menu(sel) } primaryAction: { sel in m.open(sel) }
        .onKeyPress(.space) {
            if m.renaming != nil || m.selection.isEmpty { return .ignored }
            m.quickLook(); return .handled
        }
        .onKeyPress(.return) {
            if m.renaming != nil || m.selection.count != 1 { return .ignored }
            m.beginRename()
            return .handled
        }
        .onKeyPress(.deleteForward) { m.trash(); return .handled }
        .onKeyPress(.delete) { if m.renaming == nil { m.trash(); return .handled }; return .ignored }
        .onKeyPress(.rightArrow) {
            if m.selection.count == 1, let p = m.selection.first, let n = m.node(for: p), n.isDir, !m.expanded.contains(n.id) { m.toggle(n); return .handled }
            return .ignored
        }
        .onKeyPress(.leftArrow) {
            guard m.selection.count == 1, let p = m.selection.first, let n = m.node(for: p) else { return .ignored }
            if n.isDir && m.expanded.contains(n.id) { m.toggle(n); return .handled }
            let parent = n.url.deletingLastPathComponent().path
            if parent != m.root.path || true, m.node(for: parent) != nil { m.selection = [parent]; return .handled }
            return .ignored
        }
        .overlay {
            if data.isEmpty {
                Text(searching ? "Nada encontrado." : "Pasta vazia.").foregroundStyle(.secondary)
            }
        }
    }
}

// MARK: - Barra de topo

struct TopBar: View {
    @ObservedObject var m: Explorer
    @FocusState private var searchFocused: Bool

    func iconButton(_ sym: String, _ help: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: sym).font(.system(size: 13)).frame(width: 26, height: 24) }
            .buttonStyle(.plain)
            .help(tr(help))
    }

    var crumbs: [(String, URL)] {
        let comps = m.root.pathComponents
        var out: [(String, URL)] = []
        var path = ""
        for c in comps.dropFirst() {
            path += "/" + c
            out.append((c, URL(fileURLWithPath: path)))
        }
        return Array(out.suffix(4))
    }

    var body: some View {
        HStack(spacing: 6) {
            iconButton("house", "Ir para a pasta de trabalho (⇧⌘H)") { m.goHome() }
            iconButton("arrow.up", "Pasta acima (⌘↑)") { m.goUp() }
            iconButton("arrow.clockwise", "Atualizar (⌘R)") { m.reload() }
            Divider().frame(height: 16)
            iconButton("doc.badge.plus", "Novo arquivo (⌘N)") { m.newItem(folder: false) }
            iconButton("folder.badge.plus", "Nova pasta (⇧⌘N)") { m.newItem(folder: true) }
            if !explorerCompact { Divider().frame(height: 16) }
            ForEach(Array((explorerCompact ? [] : crumbs).enumerated()), id: \.offset) { i, c in
                if i > 0 { Image(systemName: "chevron.right").font(.system(size: 8)).foregroundStyle(.tertiary) }
                Button(c.0) { m.setRoot(c.1) }
                    .buttonStyle(.plain)
                    .fontWeight(i == crumbs.count - 1 ? .semibold : .regular)
                    .foregroundStyle(i == crumbs.count - 1 ? .primary : .secondary)
            }
            Spacer()
            HStack(spacing: 4) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Filtrar arquivos…", text: $m.filter).textFieldStyle(.plain).focused($searchFocused).frame(width: explorerCompact ? 120 : 190)
                if !m.filter.isEmpty {
                    Button { m.filter = "" } label: { Image(systemName: "xmark.circle.fill") }.buttonStyle(.plain).foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 8).padding(.vertical, 4)
            .background(Color.primary.opacity(0.07), in: RoundedRectangle(cornerRadius: 7))
            iconButton(m.showAll ? "eye" : "eye.slash", m.showAll ? "Ocultar pastas técnicas (.git, node_modules…)" : "Mostrar tudo (⇧⌘.)") { m.showAll.toggle() }
            iconButton("folder", "Abrir pasta… (⇧⌘O)") { m.chooseRoot() }
        }
        .padding(.horizontal, 10).padding(.vertical, 6)
        .onChange(of: m.focusSearch) { _, _ in searchFocused = true }
    }
}

// MARK: - Prévia

struct PreviewPane: View {
    @ObservedObject var m: Explorer

    @ViewBuilder var header: some View {
        if let n = m.previewNode {
            let (sym, color) = iconFor(n)
            HStack(spacing: 8) {
                Image(systemName: sym).foregroundStyle(color)
                VStack(alignment: .leading, spacing: 1) {
                    Text(n.name).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                    Text([sizeText(n), n.mtime.map { dateFmt.string(from: $0) } ?? ""].filter { !$0.isEmpty }.joined(separator: " · "))
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                if m.canToggle {
                    Picker("", selection: $m.showSource) {
                        Text("Visual").tag(false)
                        Text("Código").tag(true)
                    }.pickerStyle(.segmented).frame(width: 140).labelsHidden()
                }
                if ["html", "htm", "xhtml"].contains((n.name as NSString).pathExtension.lowercased()), !m.showSource {
                    Toggle(tr("Executar scripts"), isOn: $m.runScripts).toggleStyle(.checkbox).font(.caption)
                        .help(tr("Permite que a página execute JavaScript (e acesse a rede). Ative só em arquivos em que você confia."))
                }
                Button { m.open([n.id]) } label: { Image(systemName: "arrow.up.forward.app") }.buttonStyle(.plain).help("Abrir no app padrão")
                Button { m.reveal([n.id]) } label: { Image(systemName: "magnifyingglass") }.buttonStyle(.plain).help("Mostrar no Finder")
            }
            .padding(.horizontal, 12).padding(.vertical, 8)
            Divider()
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            switch m.preview {
            case .none:
                VStack(spacing: 8) {
                    Image(systemName: "doc.text.magnifyingglass").font(.system(size: 34)).foregroundStyle(.tertiary)
                    Text("Selecione um arquivo para ver a prévia").foregroundStyle(.secondary)
                }.frame(maxWidth: .infinity, maxHeight: .infinity)
            case .message(let s):
                Text(s).foregroundStyle(.secondary).frame(maxWidth: .infinity, maxHeight: .infinity)
            case .web(let f, let r, let js):
                WebPreview(file: f, readAccess: r, js: js, onLink: m.handleLink)
            case .ql(let u):
                QLView(url: u)
            }
        }
    }
}

// MARK: - Conteúdo

struct ContentView: View {
    @ObservedObject var m: Explorer

    var body: some View {
        VStack(spacing: 0) {
            TopBar(m: m)
            Divider()
            HSplitView {
                TreeView(m: m).frame(minWidth: 340, idealWidth: 460)
                PreviewPane(m: m).frame(minWidth: 380)
            }
            Divider()
            HStack(spacing: 10) {
                Text("\(m.filter.isEmpty ? m.rows.count : m.results.count) itens")
                if !m.selection.isEmpty { Text("· \(m.selection.count) selecionado(s)") }
                Spacer()
                Text(m.status)
                Text("⌘Z desfaz").foregroundStyle(.tertiary)
            }
            .font(.caption).foregroundStyle(.secondary)
            .padding(.horizontal, 12).padding(.vertical, 5)
        }
    }
}


// MARK: - Aba "Arquivos" (usada no cartão do Buddy)

// MARK: idioma (pt/en) — textos em en.lproj/Localizable.strings; pt é o idioma base

/// Pasta de trabalho padrão (defaults: `workspace`). Sem configuração, usa a pasta pessoal.
let workspaceDir: String = {
    if let d = UserDefaults.standard.string(forKey: "workspace"), !d.isEmpty { return (d as NSString).expandingTildeInPath }
    return NSHomeDirectory()
}()

enum Lang {
    static var current: String = UserDefaults.standard.string(forKey: "lang") ?? "pt"
}
private let enBundle: Bundle? = Bundle.main.path(forResource: "en", ofType: "lproj").flatMap { Bundle(path: $0) }
func tr(_ s: String) -> String { Lang.current == "pt" ? s : (enBundle?.localizedString(forKey: s, value: s, table: nil) ?? s) }
func trf(_ s: String, _ args: CVarArg...) -> String { String(format: tr(s), arguments: args) }

// MARK: tema próprio (claro/escuro seguem o modo do macOS)

func dyn(_ light: UInt32, _ dark: UInt32) -> Color {
    func c(_ h: UInt32) -> NSColor { NSColor(srgbRed: CGFloat((h >> 16) & 255) / 255, green: CGFloat((h >> 8) & 255) / 255, blue: CGFloat(h & 255) / 255, alpha: 1) }
    return Color(nsColor: NSColor(name: nil) { ap in ap.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? c(dark) : c(light) })
}

enum T {
    static let bg = dyn(0xF4F4F2, 0x1E1E20)        // moldura do card
    static let surface = dyn(0xFFFFFF, 0x252528)    // áreas de conteúdo (árvore, prévia, campos)
    static let side = dyn(0xECECE9, 0x19191B)       // barra lateral
    static let code = dyn(0xEEEEF2, 0x151517)       // blocos de código
    static let codeText = dyn(0xB4440A, 0xFFB880)   // código em linha
    static let line = dyn(0xD9D9D4, 0x38383C)       // bordas
    static let accent = dyn(0x4F5BD5, 0x8B93FF)
}

struct Place: Identifiable {
    let id: String
    let name: String
    let icon: String
    let path: String
}

struct Sidebar: View {
    @ObservedObject var m: Explorer
    let home = NSHomeDirectory()

    var favorites: [Place] {
        var l: [Place] = [
            Place(id: "home", name: NSUserName(), icon: "house", path: home),
            Place(id: "desk", name: "Mesa", icon: "menubar.dock.rectangle", path: home + "/Desktop"),
            Place(id: "docs", name: "Documentos", icon: "doc", path: home + "/Documents"),
            Place(id: "down", name: "Downloads", icon: "arrow.down.circle", path: home + "/Downloads"),
            Place(id: "apps", name: "Aplicativos", icon: "square.grid.2x2", path: "/Applications"),
            Place(id: "trash", name: "Lixeira", icon: "trash", path: home + "/.Trash"),
        ]
        if workspaceDir != home { l.insert(Place(id: "work", name: (workspaceDir as NSString).lastPathComponent, icon: "star.fill", path: workspaceDir), at: 0) }
        let icloud = home + "/Library/Mobile Documents/com~apple~CloudDocs"
        if FileManager.default.fileExists(atPath: icloud) { l.insert(Place(id: "icloud", name: "iCloud Drive", icon: "icloud", path: icloud), at: 5) }
        return l
    }

    var volumes: [Place] {
        let urls = FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: [.volumeNameKey], options: [.skipHiddenVolumes]) ?? []
        return urls.map { u in
            let name = (try? u.resourceValues(forKeys: [.volumeNameKey]))?.volumeName ?? u.lastPathComponent
            return Place(id: "vol" + u.path, name: u.path == "/" ? "Macintosh HD" : name, icon: u.path == "/" ? "internaldrive" : "externaldrive", path: u.path)
        }
    }

    func row(_ p: Place) -> some View {
        let active = m.root.path == p.path
        return Button { m.setRoot(URL(fileURLWithPath: p.path)) } label: {
            HStack(spacing: 7) {
                Image(systemName: p.icon).frame(width: 16).foregroundStyle(active ? Color.accentColor : .secondary)
                Text(p.name).lineLimit(1).font(.system(size: 12))
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 8).padding(.vertical, 4)
            .background(active ? Color.accentColor.opacity(0.18) : .clear, in: RoundedRectangle(cornerRadius: 6))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 2) {
                Text("Favoritos").font(.system(size: 10, weight: .semibold)).foregroundStyle(.tertiary).padding(.horizontal, 8).padding(.bottom, 2)
                ForEach(favorites) { row($0) }
                HStack {
                    Text(tr("Minhas pastas")).font(.system(size: 10, weight: .semibold)).foregroundStyle(.tertiary)
                    Spacer()
                    Button { m.addFav(m.root.path) } label: { Image(systemName: "plus").font(.system(size: 10)) }
                        .buttonStyle(.plain).foregroundStyle(.secondary).help(tr("Adicionar a pasta atual"))
                }.padding(.horizontal, 8).padding(.top, 10).padding(.bottom, 2)
                if m.favs.isEmpty { Text(tr("Toque em + para fixar a pasta atual")).font(.system(size: 10)).foregroundStyle(.tertiary).padding(.horizontal, 8) }
                ForEach(m.favs, id: \.self) { f in
                    row(Place(id: "fav" + f, name: (f as NSString).lastPathComponent, icon: "folder.badge.star", path: f))
                        .contextMenu { Button(tr("Remover dos favoritos")) { m.removeFav(f) } }
                }
                Text("Locais").font(.system(size: 10, weight: .semibold)).foregroundStyle(.tertiary).padding(.horizontal, 8).padding(.top, 10).padding(.bottom, 2)
                ForEach(volumes) { row($0) }
            }
            .padding(8)
        }
        .background(T.side)
    }
}

struct FilesTab: View {
    @ObservedObject var m: Explorer
    @State private var editingPath = false
    @State private var pathText = ""

    var crumbs: [(String, URL)] {
        var out: [(String, URL)] = [("/", URL(fileURLWithPath: "/"))]
        var path = ""
        for c in m.root.pathComponents.dropFirst() {
            path += "/" + c
            out.append((c == NSUserName() && path == NSHomeDirectory() ? "~" : c, URL(fileURLWithPath: path)))
        }
        return out
    }

    var pathBar: some View {
        HStack(spacing: 4) {
            if editingPath {
                TextField("Ir para pasta (ex.: ~/Downloads)", text: $pathText, onCommit: {
                    m.goTo(pathText); editingPath = false
                })
                .textFieldStyle(.roundedBorder).font(.caption)
                Button("Cancelar") { editingPath = false }.buttonStyle(.plain).font(.caption).foregroundStyle(.secondary)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 3) {
                        ForEach(Array(crumbs.enumerated()), id: \.offset) { i, c in
                            if i > 0 { Image(systemName: "chevron.right").font(.system(size: 8)).foregroundStyle(.tertiary) }
                            Button(c.0) { m.setRoot(c.1) }
                                .buttonStyle(.plain).font(.caption)
                                .fontWeight(i == crumbs.count - 1 ? .semibold : .regular)
                                .foregroundStyle(i == crumbs.count - 1 ? .primary : .secondary)
                        }
                    }
                }
                Spacer(minLength: 0)
                Button { pathText = m.root.path; editingPath = true } label: { Image(systemName: "pencil.line") }
                    .buttonStyle(.plain).foregroundStyle(.secondary).help("Ir para pasta… (digitar caminho)")
            }
        }
        .padding(.horizontal, 12).padding(.bottom, 4)
    }

    var body: some View {
        HStack(spacing: 0) {
            Sidebar(m: m).frame(width: 150)
            Rectangle().fill(T.line).frame(width: 1)
            VStack(spacing: 0) {
                TopBar(m: m)
                pathBar
                Divider()
                if let e = m.accessError {
                    VStack(spacing: 8) {
                        Image(systemName: "lock.fill").font(.system(size: 22)).foregroundStyle(.secondary)
                        Text(e).font(.caption).multilineTextAlignment(.center).foregroundStyle(.secondary).frame(maxWidth: 360)
                        Button("Abrir Ajustes de Privacidade") {
                            NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles")!)
                        }
                    }.frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    HSplitView {
                        TreeView(m: m).frame(minWidth: 190, idealWidth: 290)
                        PreviewPane(m: m).frame(minWidth: 180)
                    }
                }
                Divider()
                HStack(spacing: 8) {
                    Text("\(m.filter.isEmpty ? m.rows.count : m.results.count) itens")
                    if !m.selection.isEmpty { Text("· \(m.selection.count) sel.") }
                    if m.inTrash { Text("· Lixeira: apagar é definitivo").foregroundStyle(.orange) }
                    Spacer()
                    Text(m.status).lineLimit(1)
                }
                .font(.caption2).foregroundStyle(.secondary)
                .padding(.horizontal, 12).padding(.vertical, 4)
            }
        }
    }
}
