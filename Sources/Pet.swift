import Foundation
import SwiftUI
import AppKit

/// A pet = pixel grid + palette (+ optional eyes per mood). See docs/PETS.md for the file format.
struct Pet: Identifiable {
    let id: String
    let name: String
    let author: String
    let desc: String
    let grid: [String]                 // rows padded to the same width
    let palette: [Character: (CGFloat, CGFloat, CGFloat)]
    let eyes: [String: [(Int, Int)]]   // mood -> pixels; "working_alt" = second frame of the working blink
    let iconRows: Int                  // rows used for the menu-bar image (the face)
    let builtIn: Bool
    var accessories: [String] = []
    var source: URL? = nil             // file the pet was loaded from (nil = built-in)
    var atlas: CGImage? = nil          // Codex-format spritesheet (pet.json + spritesheet.webp); grid is empty then
    var hue: Double = 0                // hue rotation applied to atlas pets
    var isAtlas: Bool { atlas != nil }

    var cols: Int { grid.first?.count ?? 0 }
    var rows: Int { grid.count }
    /// pixel size on screen: 6pt, shrunk for big grids so it always fits the window
    var px: CGFloat { max(2, min(6, 96 / CGFloat(max(cols, 1)), 84 / CGFloat(max(rows, 1)))) }

    func color(_ ch: Character) -> Color? {
        guard let c = palette[ch] else { return nil }
        return Color(red: c.0, green: c.1, blue: c.2)
    }
    func nsColor(_ ch: Character) -> NSColor? {
        guard let c = palette[ch] else { return nil }
        return NSColor(red: c.0, green: c.1, blue: c.2, alpha: 1)
    }
    /// Closed eyes (sleeping): a short dash at the bottom of each idle eye.
    func closedEyes() -> [(Int, Int)] {
        let idle = builtIn ? buddyEyePixels(mood: "idle", phase: 0) : (eyes["idle"] ?? [])
        var byX: [Int: Int] = [:]
        for (x, y) in idle { byX[x] = max(byX[x] ?? 0, y) }
        return byX.flatMap { [($0.key, $0.value), ($0.key + 1, $0.value)] }
    }

    func eyePixels(mood: String, phase: Int) -> [(Int, Int)] {
        if builtIn { return buddyEyePixels(mood: mood, phase: phase) }
        if mood == "working", phase % 2 == 1, let alt = eyes["working_alt"] { return alt }
        return eyes[mood] ?? eyes["idle"] ?? []
    }

    // MARK: customization (color + accessories)

    /// Rotates the hue of the palette (degrees). Eyes / status light keep the mood colour.
    func tinted(_ degrees: Double) -> Pet {
        guard degrees != 0 else { return self }
        if isAtlas { var c = self; c.hue = degrees; return c }
        var pal = palette
        for (k, v) in palette {
            let c = NSColor(red: v.0, green: v.1, blue: v.2, alpha: 1)
            var h: CGFloat = 0, sa: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
            c.usingColorSpace(.deviceRGB)?.getHue(&h, saturation: &sa, brightness: &b, alpha: &a)
            let n = NSColor(hue: (h + CGFloat(degrees / 360)).truncatingRemainder(dividingBy: 1), saturation: sa, brightness: b, alpha: 1)
            if let r = n.usingColorSpace(.deviceRGB) { pal[k] = (r.redComponent, r.greenComponent, r.blueComponent) }
        }
        return Pet(id: id, name: name, author: author, desc: desc, grid: grid, palette: pal, eyes: eyes,
                   iconRows: iconRows, builtIn: builtIn, accessories: accessories, source: source, atlas: atlas, hue: hue)
    }

    var hasAccessories: Bool { !accessories.isEmpty && !isAtlas }
    /// Extra room around the grid (in pixels) when accessories are drawn.
    static let padX = 2, padY = 3

    /// Head box (the rows at least half as wide as the widest one), so accessories fit any pet.
    private var head: (top: Int, left: Int, right: Int) {
        let counts = grid.map { $0.filter { $0 != "." }.count }
        let maxC = max(counts.max() ?? 1, 1)
        let rowsIn = counts.enumerated().filter { $0.element * 2 >= maxC }.map { $0.offset }
        let top = rowsIn.first ?? 0
        var l = cols, r = 0
        for y in rowsIn {
            let row = Array(grid[y])
            if let a = row.firstIndex(where: { $0 != "." }), let b = row.lastIndex(where: { $0 != "." }) { l = min(l, a); r = max(r, b) }
        }
        return (top, min(l, r), r)
    }

    /// Accessory pixels in grid coordinates (may be negative: that is what the padding is for).
    func accessoryPixels() -> [(Int, Int, Color)] {
        var out: [(Int, Int, Color)] = []
        let h = head
        let cx = (h.left + h.right) / 2
        func put(_ x: Int, _ y: Int, _ c: String) { if let v = Pet.hex(c) { out.append((x, y, Color(red: v.0, green: v.1, blue: v.2))) } }
        func stamp(_ x0: Int, _ y0: Int, _ rows: [String], _ pal: [Character: String]) {
            for (dy, row) in rows.enumerated() { for (dx, ch) in row.enumerated() { if let c = pal[ch] { put(x0 + dx, y0 + dy, c) } } }
        }
        let idleEyes = builtIn ? buddyEyePixels(mood: "idle", phase: 0) : (eyes["idle"] ?? [])
        for a in accessories {
            switch a {
            case "crown":
                stamp(cx - 3, h.top - 3, ["y.y.y.y", "yyyryyy", "yyyyyyy"], ["y": "#ffcc33", "r": "#e8453c"])
            case "bow":
                stamp(cx + 1, h.top - 3, ["pp.pp", "ppcpp", "pp.pp"], ["p": "#ff6fa8", "c": "#c23d78"])
            case "glasses":
                guard !idleEyes.isEmpty else { break }
                let left = idleEyes.filter { $0.0 <= cx }, right = idleEyes.filter { $0.0 > cx }
                func lens(_ g: [(Int, Int)]) -> (Int, Int, Int, Int)? {
                    guard let x0 = g.map({ $0.0 }).min(), let x1 = g.map({ $0.0 }).max(), let y0 = g.map({ $0.1 }).min(), let y1 = g.map({ $0.1 }).max() else { return nil }
                    return (x0 - 1, y0 - 1, x1 + 1, y1 + 1)
                }
                for g in [left, right] {
                    guard let (x0, y0, x1, y1) = lens(g) else { continue }
                    for x in x0...x1 { put(x, y0, "#f2f2f7"); put(x, y1, "#f2f2f7") }
                    for y in y0...y1 { put(x0, y, "#f2f2f7"); put(x1, y, "#f2f2f7") }
                }
                if let l = lens(left), let r = lens(right), r.0 - l.2 > 1 { for x in (l.2 + 1)..<r.0 { put(x, l.1, "#f2f2f7") } }
            case "headphones":
                let cy = (idleEyes.map { $0.1 }.min() ?? (h.top + 3)) - 1
                for x in (h.left - 1)...(h.right + 1) { put(x, h.top - 1, "#8a8a96") }
                for y in h.top..<cy { put(h.left - 1, y, "#8a8a96"); put(h.right + 1, y, "#8a8a96") }
                for dy in 0..<4 {
                    put(h.left - 2, cy + dy, "#3a3a46"); put(h.left - 1, cy + dy, "#55556a")
                    put(h.right + 1, cy + dy, "#55556a"); put(h.right + 2, cy + dy, "#3a3a46")
                }
            default: break
            }
        }
        return out
    }

    // MARK: Codex-format atlas pets (192x208 cells, 8 columns)

    static let cellW = 192, cellH = 208
    /// (row, frames, fps) for each animation. Rows follow the Codex pet atlas layout.
    static func atlasClip(mood: String, sleeping: Bool, action: String?) -> (Int, Int, Double) {
        if action == "pet" { return (3, 4, 6) }          // waving
        if action == "feed" { return (4, 5, 7) }         // jumping
        if sleeping { return (0, 6, 2) }                 // idle, slowed down
        switch mood {
        case "working": return (7, 6, 9)                 // running
        case "attention": return (3, 4, 6)               // waving
        case "done": return (4, 5, 7)                    // jumping
        case "error": return (5, 8, 8)                   // failed
        default: return (0, 6, 5)                        // idle
        }
    }
    func atlasFrame(row: Int, frame: Int) -> CGImage? {
        atlas?.cropping(to: CGRect(x: frame * Pet.cellW, y: row * Pet.cellH, width: Pet.cellW, height: Pet.cellH))
    }

    /// Reads a folder with pet.json (+ spritesheet.webp/png) as written by the Codex pet gallery.
    static func parseAtlas(dir: URL) -> Pet? {
        guard let data = try? Data(contentsOf: dir.appendingPathComponent("pet.json")),
              let o = try? JSONSerialization.jsonObject(with: data) as? [String: Any], let sheet = o["spritesheetPath"] as? String,
              !sheet.contains(".."), let ns = NSImage(contentsOf: dir.appendingPathComponent(sheet)),
              let cg = ns.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
        let ver = (o["spriteVersionNumber"] as? Int) ?? 1
        guard cg.width == 1536, cg.height == (ver == 2 ? 2288 : 1872) else { return nil }
        let id = dir.lastPathComponent.lowercased()
        return Pet(id: id, name: (o["displayName"] as? String) ?? (o["name"] as? String) ?? id, author: "", desc: (o["description"] as? String) ?? "",
                   grid: [], palette: [:], eyes: [:], iconRows: 0, builtIn: false, accessories: [], source: dir, atlas: cg, hue: 0)
    }

    // MARK: built-in robot

    static let robot = Pet(
        id: "robot", name: "Maha", author: "MahaBuddy", desc: "The original orange robot.",
        grid: robotGrid,
        palette: ["o": hex("#1f1714")!, "h": hex("#d97857")!, "s": hex("#1a1a29")!, "b": hex("#bf6647")!],
        eyes: [:], iconRows: 10, builtIn: true)

    // MARK: loading

    static func hex(_ s: String) -> (CGFloat, CGFloat, CGFloat)? {
        var t = s.trimmingCharacters(in: .whitespaces)
        if t.hasPrefix("#") { t.removeFirst() }
        guard t.count == 6, let v = UInt32(t, radix: 16) else { return nil }
        return (CGFloat((v >> 16) & 255) / 255, CGFloat((v >> 8) & 255) / 255, CGFloat(v & 255) / 255)
    }

    static func parse(_ data: Data, id: String) -> Pet? {
        guard let o = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let rowsIn = o["grid"] as? [String], !rowsIn.isEmpty, rowsIn.count <= 40 else { return nil }
        let width = rowsIn.map { $0.count }.max() ?? 0
        guard width > 0, width <= 40 else { return nil }
        let rows = rowsIn.map { $0.padding(toLength: width, withPad: ".", startingAt: 0) }
        var pal: [Character: (CGFloat, CGFloat, CGFloat)] = [:]
        for (k, v) in (o["palette"] as? [String: String]) ?? [:] {
            if let ch = k.first, k.count == 1, ch != ".", ch != "L", let c = hex(v) { pal[ch] = c }
        }
        var eyes: [String: [(Int, Int)]] = [:]
        for (mood, v) in (o["eyes"] as? [String: Any]) ?? [:] {
            guard let list = v as? [[Int]] else { continue }
            eyes[mood] = list.compactMap { $0.count == 2 && $0[0] >= 0 && $0[0] < width && $0[1] >= 0 && $0[1] < rows.count ? ($0[0], $0[1]) : nil }
        }
        let name = (o["name"] as? String) ?? id
        return Pet(id: id, name: name, author: (o["author"] as? String) ?? "", desc: (o["description"] as? String) ?? "",
                   grid: rows, palette: pal, eyes: eyes,
                   iconRows: min(max((o["iconRows"] as? Int) ?? rows.count, 1), rows.count), builtIn: false)
    }

    static var userDir: URL { URL(fileURLWithPath: NSHomeDirectory() + "/.claude/buddy/pets") }

    /// Installs dropped files: .json, .mahapet / .zip (containing .json) or a folder with .json files.
    /// Returns the installed ids and an error text (nil when fine).
    static func install(_ urls: [URL]) -> (ids: [String], error: String?) {
        let fm = FileManager.default
        try? fm.createDirectory(at: userDir, withIntermediateDirectories: true)
        var jsons: [URL] = []
        var atlasDirs: [URL] = []
        var temps: [URL] = []
        defer { for t in temps { try? fm.removeItem(at: t) } }
        func collect(_ u: URL) {
            var isDir: ObjCBool = false
            guard fm.fileExists(atPath: u.path, isDirectory: &isDir) else { return }
            if isDir.boolValue {
                for c in (try? fm.contentsOfDirectory(at: u, includingPropertiesForKeys: nil)) ?? [] { collect(c) }
            } else if ["mahapet", "zip"].contains(u.pathExtension.lowercased()) {
                let t = fm.temporaryDirectory.appendingPathComponent("mahapet-" + UUID().uuidString)
                let pr = Process(); pr.executableURL = URL(fileURLWithPath: "/usr/bin/ditto"); pr.arguments = ["-x", "-k", u.path, t.path]
                pr.standardError = FileHandle.nullDevice
                if (try? pr.run()) != nil { pr.waitUntilExit() }
                temps.append(t); collect(t)
            } else if u.lastPathComponent.lowercased() == "pet.json",
                      let o = (try? JSONSerialization.jsonObject(with: Data(contentsOf: u))) as? [String: Any], o["spritesheetPath"] != nil {
                atlasDirs.append(u.deletingLastPathComponent())
            } else if u.pathExtension.lowercased() == "json" { jsons.append(u) }
        }
        urls.forEach(collect)
        var ids: [String] = []
        for dir in atlasDirs {
            let info = (try? JSONSerialization.jsonObject(with: Data(contentsOf: dir.appendingPathComponent("pet.json")))) as? [String: Any]
            var id = ((info?["id"] as? String) ?? (info?["displayName"] as? String) ?? dir.lastPathComponent).lowercased()
            id = String(id.map { $0.isLetter || $0.isNumber || $0 == "-" ? $0 : "-" })
            if id.isEmpty || id == "robot" || id == "none" { id = "pet-" + String(UUID().uuidString.prefix(6)).lowercased() }
            let dest = userDir.appendingPathComponent(id)
            try? fm.removeItem(at: dest)
            guard (try? fm.copyItem(at: dir, to: dest)) != nil else { continue }
            if parseAtlas(dir: dest) != nil { ids.append(id) } else { try? fm.removeItem(at: dest) }
        }
        for j in jsons {
            var id = j.deletingPathExtension().lastPathComponent.lowercased()
            if id == "pet" || id.isEmpty {
                let nm = ((try? JSONSerialization.jsonObject(with: Data(contentsOf: j)) as? [String: Any])?["name"] as? String) ?? ""
                id = nm.lowercased().isEmpty ? "pet-" + String(UUID().uuidString.prefix(6)).lowercased() : nm.lowercased()
            }
            id = String(id.map { $0.isLetter || $0.isNumber || $0 == "-" ? $0 : "-" })
            guard id != "robot", id != "none", let data = try? Data(contentsOf: j), parse(data, id: id) != nil else { continue }
            let dest = userDir.appendingPathComponent(id + ".json")
            try? fm.removeItem(at: dest)
            if (try? fm.copyItem(at: j, to: dest)) != nil { ids.append(id) }
        }
        return (ids, ids.isEmpty ? tr("Nenhum pet válido encontrado (.json, .mahapet ou pasta).") : nil)
    }

    /// Bundled pets (app Resources/pets) + the user's (~/.claude/buddy/pets). The user's win on the same id.
    static func loadAll() -> [Pet] {
        var found: [String: Pet] = [:]
        var dirs: [URL] = []
        if let r = Bundle.main.resourceURL { dirs.append(r.appendingPathComponent("pets")) }
        dirs.append(URL(fileURLWithPath: NSHomeDirectory() + "/.codex/pets"))
        dirs.append(URL(fileURLWithPath: NSHomeDirectory() + "/.claude/buddy/pets"))
        for d in dirs {
            for f in ((try? FileManager.default.contentsOfDirectory(at: d, includingPropertiesForKeys: nil)) ?? []).sorted(by: { $0.path < $1.path }) where f.pathExtension == "json" {
                let id = f.deletingPathExtension().lastPathComponent
                if let data = try? Data(contentsOf: f), var p = parse(data, id: id) { p.source = f; found[id] = p }
                else { blog("pet ignorado (formato inválido): \(f.lastPathComponent)") }
            }
            for sub in ((try? FileManager.default.contentsOfDirectory(at: d, includingPropertiesForKeys: nil)) ?? []).sorted(by: { $0.path < $1.path }) {
                var isDir: ObjCBool = false
                guard FileManager.default.fileExists(atPath: sub.path, isDirectory: &isDir), isDir.boolValue else { continue }
                if let p = parseAtlas(dir: sub) { found[p.id] = p }
            }
        }
        return [robot] + found.values.sorted { $0.name.lowercased() < $1.name.lowercased() }
    }
}
