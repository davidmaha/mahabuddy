import Foundation
import SwiftUI

/// The pet's "tamagotchi" side: fullness (fed by real usage), energy (sleep), affection (petting) and a level
/// derived from lifetime output tokens. Everything is local and persisted in UserDefaults.
final class Tama: ObservableObject {
    static let shared = Tama()
    @Published var fullness: Double
    @Published var energy: Double
    @Published var love: Double
    @Published var sleeping: Bool
    @Published var heartsUntil = Date.distantPast
    @Published var action: String? = nil
    @Published var actionAt = Date.distantPast
    @Published var reply = ""
    @Published var fallback = ""          // unanswered question (offer to ask Claude)
    @Published var coins: Int
    @Published var charges: Double        // interaction charges (0...maxCharges), regenerate over time
    @Published var xp: Double
    @Published var ownedPets: Set<String>
    @Published var ownedAcc: Set<String>
    @Published var ownedColors: Set<Double>

    static let maxCharges = 5.0
    static let chargeSeconds = 1200.0     // one charge every 20 minutes
    static let dailyUsageXP = 800.0
    /// Level that unlocks each bundled pet / accessory (imported pets are always free).
    static let petLevels: [String: Int] = ["robot": 1, "slime": 3, "mochi": 5, "ghosty": 8, "cacto": 12, "pixel-bot": 16]
    static let accLevels: [String: Int] = ["glasses": 2, "headphones": 4, "bow": 6, "crown": 10]
    static let colorPrices: [Double: Int] = [195: 5, 105: 5, 40: 5, 255: 8, 315: 8]
    struct Food { let icon: String; let name: String; let cost: Int; let full: Double; let love: Double; let energy: Double }
    static let foods: [Food] = [
        Food(icon: "🍙", name: "Onigiri", cost: 1, full: 25, love: 2, energy: 0),
        Food(icon: "🍰", name: "Bolo", cost: 3, full: 55, love: 10, energy: 0),
        Food(icon: "⚡", name: "Energético", cost: 2, full: 10, love: 0, energy: 40),
    ]

    private var last: Date
    private var lastOut: Int
    private var lastFeed = Date.distantPast
    private var lastPat = Date.distantPast
    private var lastHungryNote: Date
    private var chargeAt: Date
    private var coinFrac: Double
    private var xpDay: String
    private var xpToday: Double
    private var sleepStart: Date?
    private var saveTick = 0
    private let d = UserDefaults.standard

    init() {
        fullness = d.object(forKey: "tama.full") as? Double ?? 80
        energy = d.object(forKey: "tama.energy") as? Double ?? 90
        love = d.object(forKey: "tama.love") as? Double ?? 70
        sleeping = d.bool(forKey: "tama.sleep")
        last = Date(timeIntervalSince1970: d.object(forKey: "tama.last") as? Double ?? Date().timeIntervalSince1970)
        lastOut = d.integer(forKey: "tama.out")
        lastHungryNote = Date(timeIntervalSince1970: d.object(forKey: "tama.note") as? Double ?? 0)
        coins = d.object(forKey: "tama.coins") as? Int ?? 5
        charges = d.object(forKey: "tama.charges") as? Double ?? Tama.maxCharges
        chargeAt = Date(timeIntervalSince1970: d.object(forKey: "tama.chargeAt") as? Double ?? Date().timeIntervalSince1970)
        coinFrac = d.double(forKey: "tama.coinFrac")
        xp = d.double(forKey: "tama.xp")
        xpDay = d.string(forKey: "tama.xpDay") ?? ""
        xpToday = d.double(forKey: "tama.xpToday")
        ownedPets = Set(d.stringArray(forKey: "tama.ownPets") ?? [])
        ownedAcc = Set(d.stringArray(forKey: "tama.ownAcc") ?? [])
        ownedColors = Set((d.array(forKey: "tama.ownColors") as? [Double]) ?? [])
        if d.object(forKey: "tama.v2") == nil {                 // existing choices are kept (grandfathered)
            ownedPets.insert("robot")
            if let id = d.string(forKey: "pet"), id != "none" { ownedPets.insert(id) }
            let accs = (d.dictionary(forKey: "petAcc") as? [String: [String]]) ?? [:]
            for l in accs.values { for a in l { ownedAcc.insert(a) } }
            let hues = (d.dictionary(forKey: "petHues") as? [String: Double]) ?? [:]
            for h in hues.values where h != 0 { ownedColors.insert(h) }
            d.set(true, forKey: "tama.v2")
        }
        advance(to: Date(), working: false, cap: 12 * 3600)
    }

    // MARK: derived

    var lifetimeOut: Int { StatsStore.shared.total(days: nil).out }
    static func need(_ level: Int) -> Double { level <= 1 ? 0 : 120 * pow(Double(level - 1), 1.5) }
    var level: Int { var n = 1; while Tama.need(n + 1) <= xp { n += 1 }; return n }
    var levelProgress: Double {
        let cur = Tama.need(level), next = Tama.need(level + 1)
        return min(max((xp - cur) / (next - cur), 0), 1)
    }
    func petUnlockLevel(_ id: String) -> Int { Tama.petLevels[id] ?? 1 }
    func canUsePet(_ id: String) -> Bool { id == "none" || level >= petUnlockLevel(id) || ownedPets.contains(id) }
    func canUseAcc(_ a: String) -> Bool { level >= (Tama.accLevels[a] ?? 1) || ownedAcc.contains(a) }
    func canUseColor(_ h: Double) -> Bool { h == 0 || ownedColors.contains(h) }
    /// Buys a color preset with coins. Returns true when owned afterwards.
    @discardableResult func buyColor(_ h: Double) -> Bool {
        if canUseColor(h) { return true }
        let price = Tama.colorPrices[h] ?? 5
        guard coins >= price else { say(trf("Faltam %d moedas para esta cor.", price - coins)); return false }
        coins -= price; ownedColors.insert(h); say(tr("Cor desbloqueada!")); save(); return true
    }
    var chargesWhole: Int { Int(charges) }
    /// Time until the next charge (nil when full).
    var nextChargeIn: TimeInterval? { charges >= Tama.maxCharges ? nil : max(0, Tama.chargeSeconds - Date().timeIntervalSince(chargeAt)) }

    func addXP(_ v: Double) {
        let before = level
        xp += v
        if level > before {
            coins += 10 * (level - before)
            var unlocked: [String] = []
            for (id, l) in Tama.petLevels where l > before && l <= level { unlocked.append(StatsStore.shared.petName(id)) }
            for (a, l) in Tama.accLevels where l > before && l <= level { unlocked.append(tr(accName(a))) }
            say(trf("Nível %d! +%d moedas.", level, 10 * (level - before)) + (unlocked.isEmpty ? "" : " " + tr("Liberou:") + " " + unlocked.joined(separator: ", ")))
            notifyUser(trf("Nível %d!", level), unlocked.isEmpty ? tr("Seu pet evoluiu.") : tr("Liberou:") + " " + unlocked.joined(separator: ", "), force: true)
        }
    }
    /// A finished focus session (Pomodoro).
    func focusDone() {
        coins += 3; love = min(100, love + 5)
        play("pet", 2.4)
        addXP(15)
        say(tr("Foco concluído! +15 XP, +3 moedas."))
        notifyUser(tr("Foco concluído"), tr("+15 XP e +3 moedas. Hora de uma pausa de 5 min."), force: true)
        save()
    }
    func accName(_ a: String) -> String { ["crown": "Coroa", "glasses": "Óculos", "headphones": "Fones", "bow": "Laço"][a] ?? a }
    var title: String {
        switch level {
        case ..<5: return tr("Filhote")
        case ..<12: return tr("Aprendiz")
        case ..<25: return tr("Explorador")
        case ..<40: return tr("Veterano")
        default: return tr("Lenda")
        }
    }
    var hungry: Bool { fullness < 20 }
    var badge: String? {
        if sleeping { return "💤" }
        if hungry { return "🍙" }
        if love < 20 { return "💔" }
        return nil
    }
    var hearts: Bool { heartsUntil > Date() }

    // MARK: time

    /// Called from the app's poll (every 0.4 s).
    func tick(working: Bool) {
        let now = Date()
        if now.timeIntervalSince(last) >= 5 { advance(to: now, working: working, cap: 3600) }
        saveTick += 1
        if saveTick % 75 == 0 { feedFromUsage(); save() }
    }

    private func advance(to now: Date, working: Bool, cap: Double) {
        let dt = min(max(now.timeIntervalSince(last), 0), cap)
        last = now
        if working && sleeping { sleeping = false; say(tr("Bom dia! Vamos trabalhar.")) }
        if sleeping {
            energy = min(100, energy + dt * (100 / 7200))
            fullness = max(0, fullness - dt * (100 / 90000))
            if energy >= 99 { sleeping = false }
        } else {
            energy = max(0, energy - dt * (working ? 2 : 1) * (100 / 28800))
            fullness = max(0, fullness - dt * (100 / 36000))
            if energy < 8, !working { sleeping = true; say(tr("Estou sem energia… vou tirar um cochilo.")) }
        }
        love = max(0, love - dt * (100 / 86400))
        if Music.shared.playing && !sleeping { love = min(100, love + dt * (12.0 / 3600)) }   // it likes the music
        if charges < Tama.maxCharges {
            let gained = now.timeIntervalSince(chargeAt) / Tama.chargeSeconds
            if gained >= 1 { charges = min(Tama.maxCharges, charges + gained.rounded(.down)); chargeAt = chargeAt.addingTimeInterval(gained.rounded(.down) * Tama.chargeSeconds) }
            if charges >= Tama.maxCharges { chargeAt = now }
        } else { chargeAt = now }
        if hungry, !sleeping, now.timeIntervalSince(lastHungryNote) > 6 * 3600 {
            lastHungryNote = now
            notifyUser(tr("Estou com fome"), tr("Seu pet precisa de comida: abra o cartão de cuidados."), force: true)
        }
    }

    private func feedFromUsage() {
        let out = lifetimeOut
        guard out > 0 else { return }
        if lastOut == 0 { lastOut = out; return }
        let delta = out - lastOut
        if delta > 0 {
            fullness = min(100, fullness + min(Double(delta) / 1000, 40)); lastOut = out
            let day = StatsStore.dayKey(Date())
            if xpDay != day { xpDay = day; xpToday = 0 }
            let gain = min(Double(delta) / 1000, max(0, Tama.dailyUsageXP - xpToday))
            xpToday += gain
            coinFrac += Double(delta) / 5000
            if coinFrac >= 1 { coins += Int(coinFrac); coinFrac -= coinFrac.rounded(.down) }
            addXP(gain)
        }
    }

    func save() {
        d.set(fullness, forKey: "tama.full"); d.set(energy, forKey: "tama.energy"); d.set(love, forKey: "tama.love")
        d.set(sleeping, forKey: "tama.sleep"); d.set(last.timeIntervalSince1970, forKey: "tama.last")
        d.set(lastOut, forKey: "tama.out"); d.set(lastHungryNote.timeIntervalSince1970, forKey: "tama.note")
        d.set(coins, forKey: "tama.coins"); d.set(charges, forKey: "tama.charges"); d.set(chargeAt.timeIntervalSince1970, forKey: "tama.chargeAt")
        d.set(coinFrac, forKey: "tama.coinFrac"); d.set(xp, forKey: "tama.xp"); d.set(xpDay, forKey: "tama.xpDay"); d.set(xpToday, forKey: "tama.xpToday")
        d.set(Array(ownedPets), forKey: "tama.ownPets"); d.set(Array(ownedAcc), forKey: "tama.ownAcc"); d.set(Array(ownedColors), forKey: "tama.ownColors")
    }

    func say(_ t: String) { reply = t; fallback = "" }

    private func play(_ a: String, _ seconds: Double) {
        action = a; actionAt = Date()
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { [weak self] in if self?.action == a { self?.action = nil } }
    }

    // MARK: actions

    private func spend(charge: Bool = true, coins cost: Int = 0) -> Bool {
        if charge && charges < 1 {
            let m = Int((nextChargeIn ?? 0) / 60) + 1
            say(trf("Sem cargas de cuidado agora. Próxima em ~%d min.", m)); return false
        }
        if cost > coins { say(trf("Faltam %d moedas.", cost - coins)); return false }
        if charge { if charges >= Tama.maxCharges { chargeAt = Date() }; charges -= 1 }
        coins -= cost
        return true
    }

    func feed(_ food: Food = Tama.foods[0]) {
        if Date().timeIntervalSince(lastFeed) < 1.2 { say(tr("Calma, ainda estou mastigando!")); return }
        if food.energy == 0, fullness > 95 { say(tr("Estou cheio, obrigado!")); return }
        guard spend(coins: food.cost) else { return }
        lastFeed = Date()
        fullness = min(100, fullness + food.full); love = min(100, love + food.love); energy = min(100, energy + food.energy)
        if sleeping { sleeping = false }
        play("feed", 2.2)
        say(tr("Nham! Delícia."))
        addXP(6)
        save()
    }
    func pet() {
        if Date().timeIntervalSince(lastPat) < 1.5 { return }
        guard spend() else { return }
        lastPat = Date(); love = min(100, love + 8); heartsUntil = Date().addingTimeInterval(1.6)
        if !sleeping { play("pet", 2.4) }
        say(sleeping ? tr("Zzz… hehe.") : tr("Que gostoso!"))
        addXP(4)
        save()
    }
    func toggleSleep() {
        sleeping.toggle()
        if sleeping { sleepStart = Date() }
        else if let st = sleepStart, Date().timeIntervalSince(st) >= 1800 { addXP(10); sleepStart = nil }
        say(sleeping ? tr("Boa noite! Zzz…") : tr("Bom dia!"))
        save()
    }

    // MARK: talking (local, no model calls)

    func talk(_ raw: String) {
        let q = raw.lowercased().folding(options: .diacriticInsensitive, locale: nil)
        func has(_ w: [String]) -> Bool { w.contains { q.contains($0) } }
        let s = StatsStore.shared
        fallback = ""
        if has(["token", "gast", "consum", "uso"]) {
            let t = s.total(days: 1), w = s.total(days: 7), all = s.total(days: nil)
            reply = trf("Hoje: %@ tokens (entrada %@, saída %@). Semana: %@. Total: %@.", compact(t.total), compact(t.inp + t.cw), compact(t.out), compact(w.total), compact(all.total))
        } else if has(["tempo", "hora", "quanto trabalh"]) {
            let t = s.total(days: 1), all = s.total(days: nil)
            reply = trf("Tempo ativo hoje: %@. No total: %@.", hoursText(t.secs), hoursText(all.secs))
        } else if has(["moeda", "coin", "dinheiro", "carga", "quantas vezes"]) {
            reply = trf("Tenho %d moedas e %d/5 cargas de cuidado.", coins, chargesWhole)
        } else if has(["musica", "music", "spotify", "lofi", "lo-fi", "jazz", "tocar", "toca ", "pausa", "proxima", "next", "som "]) {
            let mu = Music.shared
            if has(["pausa", "pause", "para a", "stop"]) { if mu.playing { mu.toggle() }; reply = tr("Música pausada.") }
            else if has(["proxima", "next", "pula"]) { mu.next(); reply = tr("Próxima!") }
            else if let p = musicPresets.first(where: { q.contains($0.id) || q.contains(String($0.name.lowercased().folding(options: .diacriticInsensitive, locale: nil))) }) { mu.play(p); reply = trf("Tocando %@ %@", p.icon, tr(p.name)) }
            else if has(["tocar", "toca ", "play"]) { if let p = musicPresets.first(where: { $0.id == "lofi" }) { mu.play(p); reply = trf("Tocando %@ %@", p.icon, tr(p.name)) } }
            else { reply = mu.playing && !mu.title.isEmpty ? trf("Tocando agora: %@ — %@", mu.title, mu.artist) : tr("Nada tocando. Peça \"toca lofi\" ou abra a aba Música.") }
        } else if has(["nivel", "level", "xp", "evolu"]) {
            reply = trf("Nível %d (%@). Faltam %d%% para o próximo.", level, title, Int((1 - levelProgress) * 100))
        } else if has(["dormir", "sono", "boa noite", "cochil"]) {
            if !sleeping { toggleSleep() } else { reply = tr("Zzz…") }
        } else if has(["acorda", "bom dia", "desperta"]) {
            if sleeping { toggleSleep() } else { reply = tr("Já estou acordado!") }
        } else if has(["comer", "comida", "fome", "alimenta"]) {
            if q.contains("alimenta") || q.contains("comer") { feed() } else { reply = hungry ? tr("Sim, estou com fome!") : trf("Saciedade em %d%%. Tudo certo!", Int(fullness)) }
        } else if has(["carinho", "bom garoto", "fofo", "lindo", "obrigad", "amo", "gosto de voce"]) {
            pet()
        } else if has(["como voce esta", "tudo bem", "status", "como vai", "como esta"]) {
            reply = trf("Saciedade %d%%, energia %d%%, carinho %d%%. Nível %d.", Int(fullness), Int(energy), Int(love), level)
        } else if has(["oi", "ola", "hello", "hey", "e ai"]) {
            reply = tr("Oi! Posso contar seus tokens, seu tempo e como estou. 😊")
        } else if has(["quem", "nome", "voce e"]) {
            reply = trf("Sou o seu pet de nível %d (%@). Vivo do que você usa do Claude.", level, title)
        } else {
            reply = tr("Não entendi. Quer que eu pergunte ao Claude?")
            fallback = raw
        }
    }
}

struct CareCard: View {
    @ObservedObject var m: Model
    @ObservedObject var t = Tama.shared
    @ObservedObject var store = StatsStore.shared
    @State private var text = ""

    func meter(_ name: String, _ v: Double, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(name).font(.system(size: 9)).foregroundStyle(.secondary)
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(T.line)
                    Capsule().fill(color).frame(width: max(4, g.size.width * v / 100))
                }
            }.frame(height: 6)
        }
    }
    func action(_ icon: String, _ label: String, _ f: @escaping () -> Void) -> some View {
        Button(action: f) {
            Label(label, systemImage: icon).font(.system(size: 11, weight: .medium)).lineLimit(1)
                .padding(.horizontal, 8).padding(.vertical, 4).frame(maxWidth: .infinity)
                .background(T.surface, in: Capsule()).overlay(Capsule().stroke(T.line))
        }.buttonStyle(.plain)
    }

    var header: String {
        let name: String = m.pet?.name ?? "Pet"
        let lv: String = trf("Nv. %d", t.level)
        return name + " · " + lv + " " + t.title
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(header).font(.system(size: 12, weight: .semibold))
                Spacer()
                Button { m.showCare = false } label: { Image(systemName: "xmark").font(.system(size: 10)) }.buttonStyle(.plain)
            }
            HStack(spacing: 10) {
                Text("🪙 \(t.coins)").font(.system(size: 11, weight: .semibold))
                Text("⚡ \(t.chargesWhole)/5").font(.system(size: 11, weight: .semibold))
                    .help(t.nextChargeIn.map { trf("Próxima carga em ~%d min.", Int($0 / 60) + 1) } ?? tr("Cargas cheias."))
                Spacer()
                Text(trf("%d XP", Int(t.xp))).font(.system(size: 10)).foregroundStyle(.secondary)
            }
            HStack(spacing: 8) {
                meter(tr("Saciedade"), t.fullness, Color(red: 0.95, green: 0.65, blue: 0.3))
                meter(tr("Energia"), t.energy, Color(red: 0.35, green: 0.85, blue: 0.95))
                meter(tr("Carinho"), t.love, Color(red: 1, green: 0.45, blue: 0.6))
            }
            HStack(spacing: 6) {
                ForEach(Tama.foods, id: \.icon) { f in
                    Button { t.feed(f) } label: {
                        Text("\(f.icon) \(f.cost)🪙").font(.system(size: 11, weight: .medium)).lineLimit(1)
                            .padding(.horizontal, 8).padding(.vertical, 4).frame(maxWidth: .infinity)
                            .background(T.surface, in: Capsule()).overlay(Capsule().stroke(T.line))
                    }.buttonStyle(.plain).help(tr(f.name))
                }
            }
            HStack(spacing: 6) {
                action(t.sleeping ? "sun.max" : "moon.zzz", t.sleeping ? tr("Acordar") : tr("Dormir")) { t.toggleSleep() }
                action("heart", tr("Acariciar")) { t.pet() }
            }
            HStack(spacing: 6) {
                TextField(tr("Fale com o pet…"), text: $text).textFieldStyle(.plain).font(.system(size: 12))
                    .onSubmit { let q = text; text = ""; if !q.trimmingCharacters(in: .whitespaces).isEmpty { t.talk(q) } }
                Image(systemName: "return").font(.system(size: 10)).foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 8).padding(.vertical, 5).background(T.surface, in: RoundedRectangle(cornerRadius: 8))
            if !t.reply.isEmpty {
                Text(t.reply).font(.system(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            if !t.fallback.isEmpty {
                Button(tr("Perguntar ao Claude")) {
                    let q = t.fallback; t.fallback = ""
                    (NSApp.delegate as? AppDelegate)?.submitQuick(q)
                }.font(.system(size: 11)).buttonStyle(.link)
            }
        }
        .padding(10).frame(width: 290)
        .background(T.bg, in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(T.line))
    }
}
