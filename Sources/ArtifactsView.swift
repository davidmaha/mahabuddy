import SwiftUI
import AppKit

/// Artifacts the Claude published from this Mac (found in the transcripts). Opens them in the browser.
struct ArtifactsView: View {
    @ObservedObject var m: Model
    @ObservedObject var store = StatsStore.shared
    @State private var query = ""

    var rows: [(String, ArtifactRec)] {
        (store.data.artifacts ?? [:]).filter { query.isEmpty || $0.value.title.localizedCaseInsensitiveContains(query) || chatTitle($0.value).localizedCaseInsensitiveContains(query) }
            .sorted { $0.value.last > $1.value.last }.map { ($0.key, $0.value) }
    }
    func chatTitle(_ a: ArtifactRec) -> String { m.chats.first { $0.id == a.sid }?.title ?? "" }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Artifacts").font(.system(size: 26, weight: .semibold))
                if store.scanning { ProgressView().controlSize(.small) }
                Spacer()
                TextField(tr("Buscar"), text: $query).textFieldStyle(.roundedBorder).frame(width: 200)
                Button { store.scan() } label: { Image(systemName: "arrow.clockwise") }.help(tr("Recarregar"))
            }
            Text(tr("Páginas que o Claude publicou a partir deste Mac. O conteúdo fica no claude.ai: abrir pede o seu login."))
                .font(.system(size: 12)).foregroundStyle(.secondary)
            if rows.isEmpty {
                Text(tr("Nenhum artifact encontrado.")).foregroundStyle(.secondary).frame(maxWidth: .infinity, minHeight: 160)
            } else {
                ScrollView {
                    VStack(spacing: 8) { ForEach(rows, id: \.0) { row($0.0, $0.1) } }
                }
            }
        }
        .padding(24).frame(minWidth: 560, minHeight: 420)
        .background(T.bg).tint(T.accent)
        .environment(\.locale, Locale(identifier: m.lang)).id(m.lang)
    }

    func row(_ id: String, _ a: ArtifactRec) -> some View {
        let local = FileManager.default.fileExists(atPath: a.path)
        return HStack(spacing: 10) {
            Image(systemName: ["html", "htm"].contains((a.path as NSString).pathExtension.lowercased()) ? "safari" : "doc.richtext").foregroundStyle(T.accent).frame(width: 22)
            VStack(alignment: .leading, spacing: 2) {
                Text(a.title).font(.system(size: 13, weight: .medium)).lineLimit(1)
                Text([relative(a.last * 1000), "v\(a.versions)", chatTitle(a)].filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer()
            if local {
                Button(tr("Arquivo")) { m.files.showFile(a.path); m.tab = "files"; m.expanded = true }.help(tr("Ver o arquivo local no Explorer"))
            }
            Button { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(a.url, forType: .string) } label: { Image(systemName: "link") }.help(tr("Copiar link"))
            Button(tr("Abrir")) { if let u = URL(string: a.url) { NSWorkspace.shared.open(u) } }.buttonStyle(.borderedProminent)
        }
        .padding(12).background(T.surface.opacity(0.5), in: RoundedRectangle(cornerRadius: 12))
    }
}
