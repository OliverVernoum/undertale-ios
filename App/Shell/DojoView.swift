import SwiftUI

/// Practice battles in a row.
struct DojoRun: Equatable {
    /// Not an index into the engine's list: this fight has its own start call, and is always alone.
    static let mewMew: Int32 = -1

    /// The engine's numbers, in order.
    var battles: [Int32]
    /// UNDERTALE only.
    var level: Int32 = 1
    var heal = true
    var practice = BS_PRACTICE_OFF
    var slow = false
    var rules = DojoRules()
    /// The day it is the challenge of.
    var challenge: Int?
    /// What a record is kept under; nil for a mix picked by hand.
    var title: String?
    /// Until you fall: what its record is kept under.
    var endless: String?
    /// Fights in another order than that of the record: the times after each cannot be compared.
    var shuffled = false
    var isPractice: Bool { practice != BS_PRACTICE_OFF || slow }
}

/// Throwaway save folders for practice battles, so real saves are never touched.
enum DojoScratch {
    private static let prefix = "Dojo-"

    static func make() throws -> URL {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent(prefix + UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        return folder
    }

    /// Folders left behind if the app was killed during a battle.
    static func removeLeftovers() {
        let fm = FileManager.default
        let items = (try? fm.contentsOfDirectory(at: fm.temporaryDirectory, includingPropertiesForKeys: nil)) ?? []
        for item in items where item.lastPathComponent.hasPrefix(prefix) {
            try? fm.removeItem(at: item)
        }
    }
}

/// Picks one or more fights, by hand or as a ready-made rush. They are fought back to back.
struct DojoView: View {
    let game: Game
    let start: (DojoRun) -> Void
    let close: () -> Void
    @Binding var result: String?

    private enum Kind { case regular, mini, main, secret, genocide }

    private struct Battle: Identifiable {
        let id: Int32
        let name: String
        /// The area or chapter it is listed under.
        let group: String
        let kind: Kind

        var mark: String? {
            switch kind {
            case .main: return "BOSS"
            case .mini: return "MINI"
            case .secret: return "SECRET"
            case .genocide: return "GENOCIDE"
            case .regular: return nil
            }
        }
    }

    private struct Rush: Identifiable {
        let id: String
        let battles: [Int32]
        /// Five at random out of them.
        var isLucky = false
    }

    @AppStorage private var accepted: Bool
    @AppStorage private var heal: Bool
    @AppStorage private var shuffle: Bool
    @AppStorage(DojoRecords.showSplits) private var showSplits = true
    @AppStorage("dojo.level") private var level = 1
    @AppStorage("dojo.practice") private var practice = 0
    @AppStorage("dojo.slow") private var slow = false
    @AppStorage("dojo.hits") private var hits = 0
    @AppStorage("dojo.noItems") private var noItems = false
    @AppStorage("dojo.fast") private var fast = false
    /// Survives a fight, which replaces this screen. Not saved: the engine's numbers may change with an update.
    @MainActor private static var lastPicked: [Game: Set<Int32>] = [:]
    @State private var picked: Set<Int32>
    @State private var battles: [Battle] = []
    @State private var records: [String: DojoRecord] = [:]
    @State private var warning = false
    @State private var open = false

    init(game: Game, result: Binding<String?>, start: @escaping (DojoRun) -> Void, close: @escaping () -> Void) {
        self.game = game
        _result = result
        self.start = start
        self.close = close
        let prefix = game == .undertale ? "dojo." : "deltarune.dojo."
        _accepted = AppStorage(wrappedValue: false, prefix + "spoilersAccepted")
        _heal = AppStorage(wrappedValue: true, prefix + "heal")
        _shuffle = AppStorage(wrappedValue: false, prefix + "shuffle")
        _picked = State(initialValue: Self.lastPicked[game] ?? [])
    }

    var body: some View {
        PixelScreen(title: "BATTLE DOJO", backTitle: "Home", back: close, scene: .forge) {
            if accepted {
                Host(game == .undertale ? "dojo" : "dojo.deltarune")
                challengeBox
                startBox
                endlessBox
                rushBox
                ForEach(groups, id: \.self) { group in
                    PixelBox(header: group, footer: group == groups.last ? "Tap fights to add or remove them." : nil) {
                        ForEach(battles.filter { $0.group == group }) { row($0) }
                    }
                }
            }
        }
        .pixelDialog(isPresented: $warning, message: "Spoilers ahead: the battle list names bosses from the whole game.",
                     choices: [DialogChoice("Show battles") { accepted = true }, DialogChoice("Go back", action: close)])
        .pixelDialog(isPresented: Binding(get: { result != nil && !warning }, set: { if !$0 { result = nil } }),
                     message: result ?? "", choices: [DialogChoice("OK")])
        .onAppear {
            load()
            records = DojoRecords.all()
            warning = !accepted
        }
        .onChange(of: picked) { _, now in Self.lastPicked[game] = now }
    }

    @ViewBuilder private var challengeBox: some View {
        let bosses = battles.filter { $0.kind != .regular && $0.id != DojoRun.mewMew }, today = Challenge.day()
        if let challenge = Challenge.of(day: today, game: game, bosses: bosses.count) {
            let boss = bosses[challenge.boss]
            PixelBox(header: "Challenge of the day", footer: ChallengeLog.load(game).summary(today: today)) {
                PixelButton(title: boss.name, detail: challenge.text + (game == .undertale ? ", LV \(challenge.level)" : "")) {
                    start(DojoRun(battles: [boss.id], level: Int32(challenge.level), rules: challenge.rules, challenge: today))
                }
            }
        }
    }

    private var startBox: some View {
        PixelBox(footer: practice != 0 || slow ? "Practice is not recorded." : nil) {
            PixelButton(title: picked.isEmpty ? "Pick a rush or a fight" : "Start",
                        detail: picked.isEmpty ? nil : "\(picked.count) fight\(picked.count == 1 ? "" : "s")") {
                let order = rushes.first { !$0.isLucky && Set($0.battles) == picked }?.battles ?? battles.map(\.id).filter(picked.contains)
                start(run(shuffle ? order.shuffled() : order, title: title, shuffled: shuffle))
            }
            .disabled(picked.isEmpty)
            PixelButton(title: "Rules", detail: rules.joined(separator: ", "), mark: open ? "[-]" : "[+]", boxed: false, spoken: "Rules, " + rules.joined(separator: ", ")) { open.toggle() }
            if open {
                if game == .undertale {
                    PixelPicker(title: "Your LV", selection: $level, options: (1...20).map { (value: $0, name: "LV \($0)") })
                }
                PixelToggle(title: "Heal between fights", isOn: $heal)
                PixelToggle(title: "Random order", isOn: $shuffle)
                PixelToggle(title: "Show times in a rush", note: "After each fight, beside your best run.", isOn: $showSplits)
                PixelPicker(title: "Practice", selection: $practice,
                            options: [(value: 0, name: "Off"), (value: 1, name: "No damage"), (value: 2, name: "Endless HP")])
                PixelToggle(title: "Slow motion", isOn: $slow)
                PixelPicker(title: "Hits until it is over", selection: $hits, options: [(value: 0, name: "As many as you can take"), (value: 3, name: "Three"), (value: 1, name: "One")])
                PixelToggle(title: "No items", isOn: $noItems)
                PixelToggle(title: "1.5x speed", isOn: $fast)
            }
        }
    }

    /// With what was chosen under "Rules".
    private func run(_ order: [Int32], title: String? = nil, endless: String? = nil, shuffled: Bool) -> DojoRun {
        DojoRun(battles: order, level: Int32(level), heal: heal, practice: BSPractice(UInt32(practice)), slow: slow,
                rules: DojoRules(hits: hits, noItems: noItems, fast: fast), title: title, endless: endless, shuffled: shuffled)
    }

    @ViewBuilder private var endlessBox: some View {
        let bosses = battles.filter { $0.kind != .regular && $0.id != DojoRun.mewMew }.map(\.id)
        if bosses.count > 1 {
            let kept = "dojo.endless." + key("bosses", isRush: true), best = UserDefaults.standard.integer(forKey: kept)
            PixelBox(header: "Endless") {
                PixelButton(title: "Until you fall", detail: "Random bosses, one after the other" + (best > 0 ? "\nBest: \(best) won" : "")) {
                    start(run(DojoRecords.endlessOrder(bosses, count: Int(BS_DOJO_MAX)), endless: kept, shuffled: true))
                }
            }
        }
    }

    /// The rules in short, for the page with the list closed. The Android app has the same words.
    private var rules: [String] {
        let all = [game == .undertale ? "LV \(level)" : nil, heal ? "healing between fights" : "no healing", shuffle ? "random order" : nil,
                   practice == 1 ? "no damage" : practice == 2 ? "endless HP" : nil, slow ? "slow motion" : nil,
                   hits == 1 ? "one hit" : hits == 3 ? "three hits" : nil, noItems ? "no items" : nil, fast ? "1.5x speed" : nil]
        return all.compactMap { $0 }
    }

    private var rushBox: some View {
        PixelBox(header: "Rushes") {
            ForEach(rushes) { rush in
                let best = rush.isLucky ? nil : records[key(rush.id, isRush: true)]?.summary
                PixelButton(title: rush.id, detail: rush.isLucky ? "Five random fights" : "\(rush.battles.count) fights" + (best.map { ": \($0)" } ?? "")) {
                    picked = Set(rush.isLucky ? Array(rush.battles.shuffled().prefix(5)) : rush.battles)
                }
                .disabled(rush.battles.isEmpty)
            }
            if !picked.isEmpty { PixelButton(title: "Clear") { picked = [] } }
        }
    }

    private var groups: [String] { battles.reduce(into: []) { if !$0.contains($1.group) { $0.append($1.group) } } }

    private var rushes: [Rush] {
        let all = battles.filter { $0.id != DojoRun.mewMew }
        func only(_ kinds: Kind...) -> [Int32] { all.filter { kinds.contains($0.kind) }.map(\.id) }
        var list = [Rush(id: "Main boss rush", battles: only(.main)), Rush(id: "Mini-boss rush", battles: only(.mini)),
                    Rush(id: "Secret boss rush", battles: only(.secret))]
        if game == .undertale { list.append(Rush(id: "Genocide boss rush", battles: only(.genocide))) }
        list += [Rush(id: "Every boss", battles: only(.main, .mini, .secret, .genocide)),
                 Rush(id: "Main + secret bosses", battles: only(.main, .secret)), Rush(id: "Regular enemies", battles: only(.regular)),
                 Rush(id: "Lucky five", battles: all.map(\.id), isLucky: true), Rush(id: "Everything", battles: all.map(\.id))]
        // In the order of the story. Not with a fight missing: its record would be for less.
        let flowers = ["Aqua", "Seth & Aqua", "Blue & Yellow", "Orange & Green", "Pink", "Flowery"].compactMap { name in all.first { $0.name == name }?.id }
        if game == .deltarune, flowers.count == 6 { list.append(Rush(id: "Flower rush", battles: flowers)) }
        for rush in PackStore.lists?.rushes?[game.rawValue] ?? [] where !list.contains(where: { $0.id == rush.name }) {
            let fights = rush.fights.compactMap { name in all.first { name == $0.name || name == "\($0.group): \($0.name)" }?.id }
            // Not with a chapter missing: its record would be for less.
            if !fights.isEmpty, fights.count == rush.fights.count { list.append(Rush(id: rush.name, battles: fights)) }
        }
        for group in groups {
            let bosses = all.filter { $0.group == group && $0.kind != .regular }.map(\.id)
            if !bosses.isEmpty { list.append(Rush(id: "\(group) bosses", battles: bosses)) }
        }
        return list
    }

    // MARK: Records

    private func key(_ name: String, isRush: Bool) -> String {
        "\(game.rawValue)|\(name)" + (game == .undertale ? "|LV \(level)" : "") + (isRush ? (heal ? "|heal" : "|no heal") : "")
    }

    private func key(_ battle: Battle) -> String { key("\(battle.group): \(battle.name)", isRush: false) }

    private var title: String? {
        if picked.count == 1 { return battles.first { picked.contains($0.id) }.map(key) }
        return rushes.first { !$0.isLucky && Set($0.battles) == picked }.map { key($0.id, isRush: true) }
    }

    private func row(_ battle: Battle) -> some View {
        let isPicked = picked.contains(battle.id), best = records[key(battle)]?.summary
        return PixelButton(title: battle.name, detail: best, mark: battle.mark, boxed: false, selected: isPicked,
                           spoken: [battle.name, battle.mark, best, isPicked ? "picked" : nil].compactMap { $0 }.joined(separator: ", ")) {
            if isPicked {
                picked.remove(battle.id)
            } else if battle.id == DojoRun.mewMew {
                picked = [battle.id]
            } else {
                picked.remove(DojoRun.mewMew)
                picked.insert(battle.id)
            }
        }
    }

    // MARK: The engine's lists

    private func load() {
        battles = game == .undertale ? Self.undertale() : Self.deltarune()
        picked.formIntersection(battles.map(\.id))
    }

    private static func undertale() -> [Battle] {
        var list = (0..<max(0, bs_dojo_count())).map { index in
            let info = bs_dojo_battle(index)
            let kind: Kind
            switch info.kind {
            case BS_DOJO_MAIN: kind = .main
            case BS_DOJO_MINI: kind = .mini
            case BS_DOJO_SECRET: kind = .secret
            case BS_DOJO_GENOCIDE: kind = .genocide
            default: kind = .regular
            }
            return Battle(id: index, name: String(cString: info.name), group: String(cString: info.area), kind: kind)
        }
        if Mod.mewMew.isInstalled, Extras.mewMewOn {
            list.insert(Battle(id: DojoRun.mewMew, name: "Mad Mew Mew", group: "Mod", kind: .secret), at: 0)
        }
        return list
    }

    /// Only chapters that are there: the demo has two.
    private static func deltarune() -> [Battle] {
        let root = GameLibrary.dataWin(for: .deltarune).deletingLastPathComponent()
        return (0..<max(0, bs_dr_battle_count())).compactMap { index in
            guard let info = bs_dr_battle(index)?.pointee else { return nil }
            let file = root.appendingPathComponent("chapter\(info.chapter)_windows/data.win")
            guard FileManager.default.fileExists(atPath: file.path) else { return nil }
            let kind: Kind
            switch info.kind {
            case BS_DR_MAIN: kind = .main
            case BS_DR_MINI: kind = .mini
            case BS_DR_SECRET: kind = .secret
            default: kind = .regular
            }
            return Battle(id: index, name: String(cString: info.name), group: "Chapter \(info.chapter)", kind: kind)
        }
    }
}
