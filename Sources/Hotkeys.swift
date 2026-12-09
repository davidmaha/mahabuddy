import Foundation
import SwiftUI
import AppKit
import Carbon.HIToolbox

struct HotKeySpec: Equatable {
    var code: UInt32
    var mods: UInt32      // Carbon modifiers
    var label: String     // e.g. "⌃⌥B"
}

/// Global shortcuts: id -> action. Stored in UserDefaults ("hotkeys").
final class HotKeys: ObservableObject {
    static let shared = HotKeys()
    struct Action { let id: UInt32; let title: String; let def: HotKeySpec }
    static let actions: [Action] = [
        Action(id: 1, title: "Mostrar ou ocultar o robô", def: HotKeySpec(code: UInt32(kVK_ANSI_B), mods: UInt32(controlKey | optionKey), label: "⌃⌥B")),
        Action(id: 2, title: "Abrir o Explorer", def: HotKeySpec(code: UInt32(kVK_ANSI_E), mods: UInt32(controlKey | optionKey), label: "⌃⌥E")),
        Action(id: 3, title: "Perguntar rápido", def: HotKeySpec(code: UInt32(kVK_Space), mods: UInt32(controlKey | optionKey), label: "⌃⌥Espaço")),
        Action(id: 4, title: "Perguntar sobre o texto selecionado", def: HotKeySpec(code: UInt32(kVK_ANSI_A), mods: UInt32(controlKey | optionKey), label: "⌃⌥A")),
        Action(id: 5, title: "Nota rápida", def: HotKeySpec(code: UInt32(kVK_ANSI_N), mods: UInt32(controlKey | optionKey), label: "⌃⌥N")),
        Action(id: 6, title: "Captura de tela para o Claude", def: HotKeySpec(code: UInt32(kVK_ANSI_S), mods: UInt32(controlKey | optionKey), label: "⌃⌥S")),
    ]

    @Published private(set) var specs: [UInt32: HotKeySpec] = [:]
    @Published var error = ""

    init() {
        let saved = UserDefaults.standard.dictionary(forKey: "hotkeys") as? [String: [String: Any]] ?? [:]
        for a in Self.actions {
            if let d = saved[String(a.id)], let c = d["code"] as? Int, let m = d["mods"] as? Int, let l = d["label"] as? String {
                specs[a.id] = HotKeySpec(code: UInt32(c), mods: UInt32(m), label: l)
            } else { specs[a.id] = a.def }
        }
    }

    func label(_ id: UInt32) -> String {
        let l = specs[id]?.label ?? ""
        return Lang.current == "pt" ? l : l.replacingOccurrences(of: "Espaço", with: "Space")
    }

    /// nil = ok; otherwise an error message.
    func set(_ id: UInt32, _ spec: HotKeySpec) -> String? {
        if let other = specs.first(where: { $0.key != id && $0.value.code == spec.code && $0.value.mods == spec.mods }),
           let name = Self.actions.first(where: { $0.id == other.key })?.title {
            return trf("Já usado por “%@”.", tr(name))
        }
        let old = specs[id]
        specs[id] = spec
        if !((NSApp.delegate as? AppDelegate)?.reregisterHotKeys() ?? false) {
            specs[id] = old; _ = (NSApp.delegate as? AppDelegate)?.reregisterHotKeys()
            return tr("O macOS não permite este atalho.")
        }
        save(); return nil
    }

    func reset() { for a in Self.actions { specs[a.id] = a.def }; save(); _ = (NSApp.delegate as? AppDelegate)?.reregisterHotKeys() }

    private func save() {
        var d: [String: [String: Any]] = [:]
        for (id, s) in specs { d[String(id)] = ["code": Int(s.code), "mods": Int(s.mods), "label": s.label] }
        UserDefaults.standard.set(d, forKey: "hotkeys")
    }

    /// Builds a spec from a key event (nil if it has no usable modifier).
    static func spec(from e: NSEvent) -> HotKeySpec? {
        let f = e.modifierFlags.intersection(.deviceIndependentFlagsMask)
        var mods: UInt32 = 0; var sym = ""
        if f.contains(.control) { mods |= UInt32(controlKey); sym += "⌃" }
        if f.contains(.option) { mods |= UInt32(optionKey); sym += "⌥" }
        if f.contains(.shift) { mods |= UInt32(shiftKey); sym += "⇧" }
        if f.contains(.command) { mods |= UInt32(cmdKey); sym += "⌘" }
        guard f.contains(.control) || f.contains(.option) || f.contains(.command) else { return nil }
        let names: [Int: String] = [kVK_Space: "Espaço", kVK_Return: "↩", kVK_Tab: "⇥", kVK_Delete: "⌫", kVK_F1: "F1", kVK_F2: "F2", kVK_F3: "F3", kVK_F4: "F4", kVK_F5: "F5", kVK_F6: "F6", kVK_F7: "F7", kVK_F8: "F8", kVK_F9: "F9", kVK_F10: "F10", kVK_F11: "F11", kVK_F12: "F12"]
        let key = names[Int(e.keyCode)] ?? (e.charactersIgnoringModifiers ?? "").uppercased()
        guard !key.isEmpty else { return nil }
        return HotKeySpec(code: UInt32(e.keyCode), mods: mods, label: sym + key)
    }
}

struct ShortcutsView: View {
    @ObservedObject var hk = HotKeys.shared
    @State private var recording: UInt32?
    @State private var monitor: Any?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(tr("Atalhos")).font(.system(size: 15, weight: .semibold))
            ForEach(HotKeys.actions, id: \.id) { a in
                HStack {
                    Text(tr(a.title)).frame(maxWidth: .infinity, alignment: .leading)
                    Button(recording == a.id ? tr("Pressione o atalho…") : hk.label(a.id)) { start(a.id) }
                        .frame(minWidth: 130)
                }
            }
            if !hk.error.isEmpty { Text(hk.error).font(.system(size: 11)).foregroundStyle(.red) }
            Text(tr("Use ao menos ⌃, ⌥ ou ⌘. Esc cancela.")).font(.system(size: 11)).foregroundStyle(.secondary)
            HStack { Spacer(); Button(tr("Restaurar padrão")) { stop(); hk.error = ""; hk.reset() } }
        }
        .padding(18).frame(width: 420)
        .onDisappear { stop() }
    }

    func start(_ id: UInt32) {
        stop(); hk.error = ""; recording = id
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { e in
            if e.keyCode == UInt16(kVK_Escape) { stop(); return nil }
            guard let spec = HotKeys.spec(from: e) else { hk.error = tr("Use ao menos ⌃, ⌥ ou ⌘."); return nil }
            hk.error = hk.set(id, spec) ?? ""
            stop(); return nil
        }
    }
    func stop() { if let m = monitor { NSEvent.removeMonitor(m) }; monitor = nil; recording = nil }
}
