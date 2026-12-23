import SwiftUI

/// Picks one or more DELTARUNE fights, by hand or as a ready-made rush. They are fought back to back.
struct DeltaruneDojoView: View {
    let start: (DojoRun) -> Void
    let close: () -> Void
    @Binding var result: String?

    private struct Battle: Identifiable {
        let id: Int32
        let name: String
        let chapter: Int
        let kind: BSDrKind

        var mark: String? {
            switch kind {
            case BS_DR_MAIN: return "BOSS"
            case BS_DR_MINI: return "MINI"
            case BS_DR_SECRET: return "SECRET"
            default: return nil
            }
        }
    }

    private enum Rush: String, CaseIterable, Identifiable {
        case main = "Main boss rush", mini = "Mini-boss rush", secret = "Secret boss rush"
        case everyBoss = "Every boss", mainAndSecret = "Main + secret bosses", regular = "Regular enemies"
        case lucky = "Lucky five", everything = "Everything"
        var id: Self { self }
    }

    @AppStorage("deltarune.dojo.spoilersAccepted") private var accepted = false
    @AppStorage("deltarune.dojo.heal") private var heal = true
    @AppStorage("deltarune.dojo.shuffle") private var shuffle = false
    /// Survives a fight, which replaces this screen. Not saved: the engine's indexes may change with an update.
    @MainActor private static var lastPicked: Set<Int32> = []
    @State private var picked = DeltaruneDojoView.lastPicked
    @State private var battles: [Battle] = []
    @State private var warning = false

    init(result: Binding<String?>, start: @escaping (DojoRun) -> Void, close: @escaping () -> Void) {
        _result = result
        self.start = start
        self.close = close
    }

    var body: some View {
        PixelScreen(title: "BATTLE DOJO", backTitle: "Home", back: close, scene: .forge) {
            if accepted {
                PixelBox {
                    PixelButton(title: picked.isEmpty ? "Pick a rush or a fight" : "Start",
                                detail: picked.isEmpty ? nil : "\(picked.count) fight\(picked.count == 1 ? "" : "s")") {
                        let order = battles.map(\.id).filter(picked.contains)
                        start(DojoRun(rush: shuffle ? order.shuffled() : order, heal: heal))
                    }
                    .disabled(picked.isEmpty)
                    PixelToggle(title: "Heal between fights", isOn: $heal)
                    PixelToggle(title: "Random order", isOn: $shuffle)
                }
                PixelBox(header: "Rushes") {
                    ForEach(Rush.allCases) { rush in
                        let ids = fights(of: rush)
                        PixelButton(title: rush.rawValue, detail: rush == .lucky ? "Five random fights" : "\(ids.count) fights") {
                            picked = Set(rush == .lucky ? Array(ids.shuffled().prefix(5)) : ids)
                        }
                        .disabled(ids.isEmpty)
                    }
                    ForEach(chapters, id: \.self) { chapter in
                        PixelButton(title: "Chapter \(chapter) bosses") {
                            picked = Set(battles.filter { $0.chapter == chapter && $0.kind != BS_DR_REGULAR }.map(\.id))
                        }
                    }
                    if !picked.isEmpty { PixelButton(title: "Clear") { picked = [] } }
                }
                ForEach(chapters, id: \.self) { chapter in
                    PixelBox(header: "Chapter \(chapter)",
                             footer: chapter == chapters.last ? "Tap fights to add or remove them." : nil) {
                        ForEach(battles.filter { $0.chapter == chapter }) { row($0) }
                    }
                }
            }
        }
        .pixelDialog(isPresented: $warning, message: "Spoilers ahead: the battle list names bosses from all chapters.",
                     choices: [DialogChoice("Show battles") { accepted = true }, DialogChoice("Go back", action: close)])
        .pixelDialog(isPresented: Binding(get: { result != nil && !warning }, set: { if !$0 { result = nil } }),
                     message: result ?? "", choices: [DialogChoice("OK")])
        .onAppear {
            load()
            warning = !accepted
        }
        .onChange(of: picked) { _, now in Self.lastPicked = now }
    }

    private var chapters: [Int] { Array(Set(battles.map(\.chapter))).sorted() }

    private func fights(of rush: Rush) -> [Int32] {
        battles.filter { battle in
            switch rush {
            case .main: return battle.kind == BS_DR_MAIN
            case .mini: return battle.kind == BS_DR_MINI
            case .secret: return battle.kind == BS_DR_SECRET
            case .mainAndSecret: return battle.kind == BS_DR_MAIN || battle.kind == BS_DR_SECRET
            case .everyBoss: return battle.kind != BS_DR_REGULAR
            case .regular: return battle.kind == BS_DR_REGULAR
            case .lucky, .everything: return true
            }
        }.map(\.id)
    }

    private func row(_ battle: Battle) -> some View {
        let isPicked = picked.contains(battle.id)
        return PixelButton(title: battle.name, mark: battle.mark, boxed: false, selected: isPicked,
                           spoken: battle.name + (battle.mark.map { ", \($0)" } ?? "") + (isPicked ? ", picked" : "")) {
            if isPicked { picked.remove(battle.id) } else { picked.insert(battle.id) }
        }
    }

    /// Only chapters that are there: the demo has two.
    private func load() {
        let root = GameLibrary.dataWin(for: .deltarune).deletingLastPathComponent()
        battles = (0..<max(0, bs_dr_battle_count())).compactMap { index in
            guard let info = bs_dr_battle(index)?.pointee else { return nil }
            let file = root.appendingPathComponent("chapter\(info.chapter)_windows/data.win")
            guard FileManager.default.fileExists(atPath: file.path) else { return nil }
            return Battle(id: index, name: String(cString: info.name), chapter: Int(info.chapter), kind: info.kind)
        }
        picked.formIntersection(battles.map(\.id))
    }
}
