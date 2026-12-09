import SwiftUI
import Charts
import AppKit

/// "Tokens & uso": counters, daily chart, top chats and a shareable card.
struct StatsView: View {
    @ObservedObject var m: Model
    @ObservedObject var store = StatsStore.shared
    @State private var period = 7          // 1, 7, 30, 0 = total
    @State private var note = ""

    var days: Int? { period == 0 ? nil : period }
    var b: Bucket { store.total(days: days) }
    var periodLabel: String {
        switch period { case 1: return tr("Hoje"); case 7: return tr("7 dias"); case 30: return tr("30 dias"); default: return tr("Total") }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack {
                    Text(tr("Tokens & uso")).font(.system(size: 26, weight: .semibold))
                    if store.scanning { ProgressView().controlSize(.small) }
                    Spacer()
                    Picker("", selection: $period) {
                        Text(tr("Hoje")).tag(1); Text(tr("7 dias")).tag(7); Text(tr("30 dias")).tag(30); Text(tr("Total")).tag(0)
                    }.pickerStyle(.segmented).labelsHidden().frame(width: 280)
                }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 12)], spacing: 12) {
                    tile(tr("Entrada"), compact(b.inp), "arrow.down.circle")
                    tile(tr("Saída"), compact(b.out), "arrow.up.circle")
                    tile(tr("Cache (leitura)"), compact(b.cr), "memorychip")
                    tile(tr("Cache (escrita)"), compact(b.cw), "square.and.pencil")
                    tile(tr("Total"), compact(b.total), "sum")
                    tile(tr("Mensagens"), "\(b.msgs)", "bubble.left.and.bubble.right")
                    tile(tr("Tempo ativo"), hoursText(b.secs), "clock")
                    tile(tr("Contexto atual"), m.ctxTokens > 0 ? "\(compact(m.ctxTokens)) / \(compact(m.ctxLimit))" : "—", "gauge.with.dots.needle.50percent")
                }
                chart
                topChats
                HStack {
                    Button(tr("Compartilhar cartão…")) { shareCard() }.buttonStyle(.borderedProminent)
                    Button(tr("Copiar imagem")) { copyCard() }
                    if !note.isEmpty { Text(note).font(.system(size: 11)).foregroundStyle(.secondary) }
                    Spacer()
                }
                Text(tr("Os números vêm dos transcritos do Claude Code neste Mac e ficam só aqui. Cache = contexto reaproveitado; o tempo ativo soma os intervalos de até 2 min entre mensagens."))
                    .font(.system(size: 11)).foregroundStyle(.tertiary)
            }
            .padding(24)
        }
        .frame(minWidth: 560, minHeight: 520)
        .background(T.bg)
        .tint(T.accent)
        .environment(\.locale, Locale(identifier: m.lang))
        .id(m.lang)
    }

    func tile(_ title: String, _ value: String, _ icon: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) { Image(systemName: icon).foregroundStyle(T.accent); Text(title).foregroundStyle(.secondary) }.font(.system(size: 12))
            Text(value).font(.system(size: 22, weight: .semibold, design: .rounded)).minimumScaleFactor(0.6).lineLimit(1)
        }
        .padding(14).frame(maxWidth: .infinity, alignment: .leading)
        .background(T.surface.opacity(0.5), in: RoundedRectangle(cornerRadius: 12))
    }

    var chart: some View {
        let n = period == 1 ? 7 : (period == 7 ? 7 : 30)
        let data = store.series(days: n)
        return VStack(alignment: .leading, spacing: 8) {
            Text(tr("Entrada e saída por dia")).font(.system(size: 15, weight: .semibold))
            Chart {
                ForEach(Array(data.enumerated()), id: \.offset) { _, e in
                    BarMark(x: .value("Dia", e.0, unit: .day), y: .value("Tokens", e.1.inp + e.1.cw)).foregroundStyle(by: .value("Tipo", tr("Entrada")))
                    BarMark(x: .value("Dia", e.0, unit: .day), y: .value("Tokens", e.1.out)).foregroundStyle(by: .value("Tipo", tr("Saída")))
                }
            }
            .chartForegroundStyleScale([tr("Entrada"): T.accent, tr("Saída"): Color(red: 0.35, green: 0.85, blue: 0.95)])
            .chartYAxis { AxisMarks { v in AxisGridLine(); AxisValueLabel { if let i = v.as(Int.self) { Text(compact(i)) } } } }
            .frame(height: 190)
            Text(tr("Entrada = tokens novos + cache escrito. O cache lido (reuso) aparece nos cartões.")).font(.system(size: 11)).foregroundStyle(.tertiary)
        }
        .padding(16).background(T.surface.opacity(0.5), in: RoundedRectangle(cornerRadius: 14))
    }

    var topChats: some View {
        let cutoff = period == 0 ? 0 : Date().addingTimeInterval(-Double(period) * 86400).timeIntervalSince1970
        let rows = store.data.sess.filter { $0.value.last >= cutoff && $0.value.b.msgs > 0 }.sorted { $0.value.b.total > $1.value.b.total }.prefix(6)
        return VStack(alignment: .leading, spacing: 8) {
            Text(tr("Chats que mais usaram")).font(.system(size: 15, weight: .semibold))
            ForEach(Array(rows), id: \.key) { r in
                HStack {
                    Text(m.chats.first { $0.id == r.key }.map { shorten($0.title, 48) } ?? "Chat " + String(r.key.prefix(6))).lineLimit(1)
                    Spacer()
                    Text(compact(r.value.b.total) + " · " + hoursText(r.value.b.secs)).foregroundStyle(.secondary).font(.system(size: 12))
                }.font(.system(size: 13))
            }
            if rows.isEmpty { Text(tr("Sem dados no período.")).foregroundStyle(.secondary).font(.system(size: 12)) }
        }
        .padding(16).frame(maxWidth: .infinity, alignment: .leading)
        .background(T.surface.opacity(0.5), in: RoundedRectangle(cornerRadius: 14))
    }

    // MARK: share card

    @MainActor func renderCard() -> NSImage? {
        let r = ImageRenderer(content: ShareCard(period: periodLabel, b: b, pet: m.pet ?? .robot).environment(\.colorScheme, .dark))
        r.scale = 2
        return r.nsImage
    }

    @MainActor func shareCard() {
        guard let img = renderCard(), let tiff = img.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff), let png = rep.representation(using: .png, properties: [:]) else { return }
        let p = NSSavePanel(); p.allowedContentTypes = [.png]; p.nameFieldStringValue = "MahaBuddy-" + StatsStore.dayKey(Date()) + ".png"
        if p.runModal() == .OK, let u = p.url { try? png.write(to: u); note = "✓ " + tr("Cartão salvo."); NSWorkspace.shared.activateFileViewerSelecting([u]) }
    }

    @MainActor func copyCard() {
        guard let img = renderCard() else { return }
        NSPasteboard.general.clearContents(); NSPasteboard.general.writeObjects([img]); note = "✓ " + tr("Imagem copiada.")
    }
}

/// The shareable card: totals only (no chat names or paths).
struct ShareCard: View {
    let period: String
    let b: Bucket
    let pet: Pet
    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(red: 0.11, green: 0.11, blue: 0.14), Color(red: 0.16, green: 0.12, blue: 0.11)], startPoint: .topLeading, endPoint: .bottomTrailing)
            HStack(spacing: 28) {
                VStack(spacing: 10) {
                    PetStill(pet: pet, px: 7)
                    Text(pet.name).font(.system(size: 18, weight: .semibold)).foregroundStyle(.white)
                    Text(trf("Nv. %d", Tama.shared.level) + " · " + Tama.shared.title).font(.system(size: 12)).foregroundStyle(.white.opacity(0.6))
                }.frame(width: 190)
                VStack(alignment: .leading, spacing: 14) {
                    Text("MahaBuddy · " + period).font(.system(size: 14, weight: .medium)).foregroundStyle(.white.opacity(0.6))
                    Text(compact(b.total) + " tokens").font(.system(size: 44, weight: .bold, design: .rounded)).foregroundStyle(.white)
                    HStack(spacing: 22) {
                        stat(tr("Entrada"), compact(b.inp + b.cw)); stat(tr("Saída"), compact(b.out))
                        stat(tr("Mensagens"), "\(b.msgs)"); stat(tr("Tempo ativo"), hoursText(b.secs))
                    }
                    Text("github.com/davidmaha/mahabuddy").font(.system(size: 11)).foregroundStyle(.white.opacity(0.4))
                }
            }.padding(34)
        }
        .frame(width: 640, height: 300)
    }
    func stat(_ t: String, _ v: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(v).font(.system(size: 20, weight: .semibold, design: .rounded)).foregroundStyle(.white)
            Text(t).font(.system(size: 11)).foregroundStyle(.white.opacity(0.55))
        }
    }
}
