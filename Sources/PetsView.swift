import SwiftUI
import AppKit
import UniformTypeIdentifiers

/// "Pets" tab (next to Chats and Files): gallery, level/coins, customization, import and Create pet.
struct PetsView: View {
    @ObservedObject var m: Model
    @ObservedObject var t = Tama.shared
    @State private var dragging = false
    @State private var message = ""
    @State private var hoverPet: String?
    @State private var hoverHue: Double?
    @State private var hoverAcc: String?

    private let hues: [(String, Double)] = [("Original", 0), ("Azul", 195), ("Verde", 105), ("Roxo", 255), ("Rosa", 315), ("Amarelo", 40)]
    private let accessories = [("glasses", "Óculos"), ("headphones", "Fones"), ("bow", "Laço"), ("crown", "Coroa")]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                header
                preview
                customize
                gallery
            }
            .padding(.vertical, 4).padding(.trailing, 6)
        }
        .overlay {
            if dragging {
                RoundedRectangle(cornerRadius: 14).stroke(T.accent, style: StrokeStyle(lineWidth: 2, dash: [8]))
                    .background(T.accent.opacity(0.08)).allowsHitTesting(false)
            }
        }
        .onDrop(of: [.fileURL], isTargeted: $dragging) { providers in handleDrop(providers); return true }
    }

    /// What the big preview shows: the current pet, or whatever the pointer is over (even if still locked).
    var previewPet: Pet? {
        let id = hoverPet ?? m.petID
        if id == "none" { return nil }
        guard let base = m.pets.first(where: { $0.id == id }) else { return m.pet }
        var p = base.tinted(hoverHue ?? (m.petHues[id] ?? 0))
        var acc = m.petAcc[id] ?? []
        if let a = hoverAcc, !acc.contains(a) { acc.append(a) }
        p.accessories = p.isAtlas ? [] : acc
        return p
    }
    var previewing: Bool { hoverPet != nil || hoverHue != nil || hoverAcc != nil }
    var sortedPets: [Pet] {
        m.pets.sorted {
            let a = (t.petUnlockLevel($0.id), $0.builtIn ? 0 : 1, $0.name.lowercased()), b = (t.petUnlockLevel($1.id), $1.builtIn ? 0 : 1, $1.name.lowercased())
            return a < b
        }
    }
    var sortedHues: [(String, Double)] { hues.sorted { (Tama.colorPrices[$0.1] ?? 0, $0.1) < (Tama.colorPrices[$1.1] ?? 0, $1.1) } }
    var sortedAcc: [(String, String)] { accessories.sorted { (Tama.accLevels[$0.0] ?? 1) < (Tama.accLevels[$1.0] ?? 1) } }

    // MARK: header (level, coins, charges)

    var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text("Pets").font(.system(size: 20, weight: .semibold))
                Text(trf("Nv. %d", t.level) + " · " + t.title).font(.system(size: 12, weight: .medium)).foregroundStyle(T.accent)
                Spacer()
                chip("🪙 \(t.coins)", help: tr("Moedas: ganhas com o uso do Claude e ao subir de nível. Servem para comida e cores."))
                chip("⚡ \(t.chargesWhole)/5", help: nextChargeHelp)
                Button(m.showMini ? tr("Ocultar mini") : tr("Mostrar mini")) { m.setShowMini(!m.showMini) }.controlSize(.small)
            }
            HStack(spacing: 8) {
                GeometryReader { g in
                    ZStack(alignment: .leading) {
                        Capsule().fill(T.line)
                        Capsule().fill(T.accent).frame(width: max(6, g.size.width * t.levelProgress))
                    }
                }.frame(height: 6)
                Text(trf("%d XP · próximo nível em %d", Int(t.xp), max(0, Int(Tama.need(t.level + 1) - t.xp)))).font(.system(size: 10)).foregroundStyle(.secondary)
            }
            Text(tr("XP vem do uso do Claude (até 800/dia) e de cuidar do pet: alimentar, acariciar e dormir bem.")).font(.system(size: 10)).foregroundStyle(.tertiary)
        }
    }
    var nextChargeHelp: String {
        guard let s = t.nextChargeIn else { return tr("Cargas de cuidado cheias. Alimentar e acariciar gastam 1 carga; ela volta a cada 20 min.") }
        return trf("Cargas de cuidado: alimentar e acariciar gastam 1. Próxima em ~%d min.", Int(s / 60) + 1)
    }
    func chip(_ s: String, help: String) -> some View {
        Text(s).font(.system(size: 12, weight: .semibold)).padding(.horizontal, 9).padding(.vertical, 3)
            .background(T.surface, in: Capsule()).overlay(Capsule().stroke(T.line)).help(help)
    }

    // MARK: preview

    var preview: some View {
        VStack(spacing: 8) {
            if let p = previewPet {
                Sprite(mood: "idle", pet: p, scale: m.petScale, sleeping: t.sleeping && !previewing, action: previewing ? nil : t.action, actionAt: t.actionAt, badge: previewing ? nil : t.badge)
                    .frame(maxWidth: .infinity, minHeight: 150)
                if previewing { Text(tr("Pré-visualização")).font(.system(size: 10)).foregroundStyle(.tertiary) }
            } else {
                Text(tr("Sem personagem: só a barra mini.")).foregroundStyle(.secondary).frame(maxWidth: .infinity, minHeight: 150)
            }
            if m.showMini || m.pet == nil { MiniBar(m: m).allowsHitTesting(false) }
        }
        .padding(.vertical, 10)
        .background(T.surface.opacity(0.5), in: RoundedRectangle(cornerRadius: 14))
    }

    // MARK: customize

    var customize: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(tr("Personalizar")).font(.system(size: 14, weight: .semibold))
            HStack(spacing: 10) {
                Text(tr("Tamanho do pet")).font(.system(size: 12, weight: .medium)).frame(width: 110, alignment: .leading)
                Slider(value: Binding(get: { m.petScale }, set: { m.setScale($0) }), in: 0.6...1.6)
                Button(tr("Redefinir")) { m.setScale(1) }.disabled(m.petScale == 1).controlSize(.small)
            }
            if let p = m.pet {
                HStack(alignment: .top, spacing: 10) {
                    Text(tr("Cor")).font(.system(size: 12, weight: .medium)).frame(width: 110, alignment: .leading)
                    FlowRow(spacing: 6) {
                        ForEach(sortedHues, id: \.1) { h in
                            let owned = t.canUseColor(h.1), on = (m.petHues[m.petID] ?? 0) == h.1
                            Button { m.setHue(h.1) } label: {
                                Text(owned ? tr(h.0) : "🔒 \(tr(h.0)) · \(Tama.colorPrices[h.1] ?? 5)🪙").font(.system(size: 11)).lineLimit(1)
                                    .padding(.horizontal, 9).padding(.vertical, 4)
                                    .background(on ? T.accent.opacity(0.25) : T.surface, in: Capsule())
                                    .overlay(Capsule().stroke(on ? T.accent : T.line))
                            }.buttonStyle(.plain).onHover { hoverHue = $0 ? h.1 : nil }
                        }
                    }
                }
                if !p.isAtlas {
                    HStack(alignment: .top, spacing: 10) {
                        Text(tr("Acessórios")).font(.system(size: 12, weight: .medium)).frame(width: 110, alignment: .leading)
                        FlowRow(spacing: 6) {
                            ForEach(sortedAcc, id: \.0) { a in
                                let ok = t.canUseAcc(a.0), on = (m.petAcc[m.petID] ?? []).contains(a.0)
                                Button { m.toggleAcc(a.0) } label: {
                                    Text(ok ? tr(a.1) : "🔒 \(tr(a.1)) · " + trf("Nv. %d", Tama.accLevels[a.0] ?? 1)).font(.system(size: 11)).lineLimit(1)
                                        .padding(.horizontal, 9).padding(.vertical, 4)
                                        .background(on ? T.accent.opacity(0.25) : T.surface, in: Capsule())
                                        .overlay(Capsule().stroke(on ? T.accent : T.line))
                                }.buttonStyle(.plain).onHover { hoverAcc = $0 ? a.0 : nil }
                            }
                        }
                    }
                }
            }
            if !t.reply.isEmpty { Text(t.reply).font(.system(size: 11)).foregroundStyle(.secondary) }
        }
        .padding(12)
        .background(T.surface.opacity(0.5), in: RoundedRectangle(cornerRadius: 14))
    }

    // MARK: gallery

    var gallery: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(tr("Meus pets")).font(.system(size: 14, weight: .semibold))
                Spacer()
                Button { m.reloadPets() } label: { Image(systemName: "arrow.clockwise") }.help(tr("Recarregar")).controlSize(.small)
                Button(tr("Abrir pasta")) {
                    try? FileManager.default.createDirectory(at: Pet.userDir, withIntermediateDirectories: true)
                    NSWorkspace.shared.open(Pet.userDir)
                }.controlSize(.small)
                Button(tr("Buscar mais pets")) { if let u = URL(string: "https://codex-pets.net") { NSWorkspace.shared.open(u) } }
                    .controlSize(.small).help(tr("Abre a galeria da comunidade no navegador. Baixe o .zip e arraste para cá."))
                Button(tr("Criar pet")) { (NSApp.delegate as? AppDelegate)?.createPet() }.buttonStyle(.borderedProminent).controlSize(.small)
            }
            Divider()
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 140), spacing: 10)], spacing: 10) {
                card(id: "none", name: tr("Nenhum"), desc: tr("Só a barra mini, sem personagem.")) {
                    MiniBar(m: m).scaleEffect(0.8).allowsHitTesting(false)
                }
                ForEach(sortedPets) { p in
                    card(id: p.id, name: p.name, desc: p.desc.isEmpty ? (p.builtIn ? tr("O pet original.") : "") : p.desc) {
                        Sprite(mood: "idle", pet: m.petID == p.id ? (m.pet ?? p) : p, scale: 0.6)
                    }
                    .contextMenu {
                        if let src = p.source, src.path.hasPrefix(Pet.userDir.path) {
                            Button(tr("Remover"), role: .destructive) { try? FileManager.default.removeItem(at: src); m.reloadPets() }
                        }
                        if let src = p.source { Button(tr("Mostrar no Finder")) { NSWorkspace.shared.activateFileViewerSelecting([src]) } }
                    }
                }
            }
            VStack(spacing: 3) {
                Image(systemName: "square.and.arrow.down").font(.system(size: 16))
                Text(tr("Arraste aqui um .zip ou pasta (pet.json + spritesheet.webp, formato do Codex) ou um .json / .mahapet do MahaBuddy")).font(.system(size: 11)).multilineTextAlignment(.center)
                if !message.isEmpty { Text(message).font(.system(size: 11)).foregroundStyle(message.hasPrefix("✓") ? Color.green : Color.red) }
            }
            .foregroundStyle(.secondary).frame(maxWidth: .infinity).padding(.vertical, 14).padding(.horizontal, 8)
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(T.line, style: StrokeStyle(lineWidth: 1, dash: [6])))
        }
    }

    func card<V: View>(id: String, name: String, desc: String, @ViewBuilder _ art: () -> V) -> some View {
        let on = m.petID == id
        let lvl = t.petUnlockLevel(id)
        let locked = !t.canUsePet(id)
        return Button { m.setPet(id) } label: {
            VStack(spacing: 5) {
                art().frame(maxWidth: .infinity, minHeight: 90, maxHeight: 90).opacity(locked ? 0.8 : 1)
                    .overlay(alignment: .topTrailing) {
                        if locked {
                            Label(trf("Nv. %d", lvl), systemImage: "lock.fill").font(.system(size: 10, weight: .semibold))
                                .padding(.horizontal, 7).padding(.vertical, 3).background(T.bg.opacity(0.9), in: Capsule())
                                .overlay(Capsule().stroke(T.line)).foregroundStyle(.secondary)
                        }
                    }
                Text(name).font(.system(size: 12, weight: .semibold)).lineLimit(1)
                Text(locked ? trf("Libera no nível %d", lvl) : desc).font(.system(size: 10)).foregroundStyle(.secondary).lineLimit(2).multilineTextAlignment(.center)
                    .frame(minHeight: 26, alignment: .top)
            }
            .padding(10).frame(maxWidth: .infinity)
            .background(on ? T.accent.opacity(0.10) : T.surface.opacity(0.4), in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(on ? T.accent : T.line, lineWidth: on ? 2 : 1))
            .contentShape(Rectangle())
        }.buttonStyle(.plain).onHover { hoverPet = $0 ? id : nil }
    }

    func handleDrop(_ providers: [NSItemProvider]) {
        var urls: [URL] = []
        let group = DispatchGroup()
        for p in providers {
            group.enter()
            _ = p.loadObject(ofClass: URL.self) { u, _ in if let u { urls.append(u) }; group.leave() }
        }
        group.notify(queue: .main) {
            let r = Pet.install(urls)
            m.reloadPets()
            if let first = r.ids.first { m.setPet(first); message = "✓ " + trf("Instalado: %@", r.ids.joined(separator: ", ")) }
            else { message = r.error ?? "" }
        }
    }
}

/// Wraps its children onto several lines.
struct FlowRow: Layout {
    var spacing: CGFloat = 6
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let w = proposal.width ?? 400
        var x: CGFloat = 0, y: CGFloat = 0, rowH: CGFloat = 0
        for v in subviews {
            let s = v.sizeThatFits(.unspecified)
            if x + s.width > w, x > 0 { x = 0; y += rowH + spacing; rowH = 0 }
            x += s.width + spacing; rowH = max(rowH, s.height)
        }
        return CGSize(width: w, height: y + rowH)
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, rowH: CGFloat = 0
        for v in subviews {
            let s = v.sizeThatFits(.unspecified)
            if x + s.width > bounds.maxX, x > bounds.minX { x = bounds.minX; y += rowH + spacing; rowH = 0 }
            v.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(s))
            x += s.width + spacing; rowH = max(rowH, s.height)
        }
    }
}
