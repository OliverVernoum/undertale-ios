import SwiftUI

/// One UNDERTALE practice battle and the LV to fight it at, or DELTARUNE battles in a row.
struct DojoRun: Equatable {
    /// Not an index into the engine's list: this fight has its own start call.
    static let mewMew: Int32 = -1

    var battle: Int32 = 0
    var level: Int32 = 1
    /// DELTARUNE: the fights in order.
    var rush: [Int32] = []
    var heal = true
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

struct DojoView: View {
    let start: (DojoRun) -> Void
    let close: () -> Void

    private struct Area: Identifiable {
        let id: String
        var battles: [Battle]
    }

    private struct Battle: Identifiable {
        let id: Int
        let name: String
        let area: String
        let boss: Bool
    }

    @AppStorage("dojo.spoilersAccepted") private var accepted = false
    @AppStorage("dojo.level") private var level = 1
    @AppStorage("dojo.battle") private var selected = 0
    @State private var warning = false
    @State private var areas: [Area] = []

    // Explicit: the memberwise initializer would be private because of the properties above.
    init(start: @escaping (DojoRun) -> Void, close: @escaping () -> Void) {
        self.start = start
        self.close = close
    }

    var body: some View {
        PixelScreen(title: "BATTLE DOJO", backTitle: "Home", back: close, scene: .forge) {
            if accepted {
                PixelBox {
                    PixelPicker(title: "Your LV", selection: $level,
                                options: (1...20).map { (value: $0, name: "LV \($0)") })
                    PixelButton(title: "Start") {
                        start(DojoRun(battle: Int32(selected), level: Int32(level)))
                    }
                    .disabled(!canStart)
                }
                if Mod.mewMew.isInstalled, Extras.mewMewOn {
                    PixelBox(header: "Mod") {
                        row(Battle(id: Int(DojoRun.mewMew), name: "Mad Mew Mew", area: "Mod", boss: true))
                    }
                }
                ForEach(areas) { area in
                    PixelBox(header: area.id) {
                        ForEach(area.battles) { row($0) }
                    }
                }
            }
        }
        .pixelDialog(isPresented: $warning, message: "Spoilers ahead: the battle list names bosses from the whole game.",
                     choices: [DialogChoice("Show battles") { accepted = true },
                               DialogChoice("Go back", action: close)])
        .onAppear {
            load()
            warning = !accepted
        }
    }

    private var canStart: Bool {
        if selected == Int(DojoRun.mewMew) { return Mod.mewMew.isInstalled && Extras.mewMewOn }
        return areas.contains { $0.battles.contains { $0.id == selected } }
    }

    private func row(_ battle: Battle) -> some View {
        PixelButton(title: battle.name, mark: battle.boss ? "BOSS" : nil, boxed: false,
                    selected: selected == battle.id,
                    spoken: battle.boss ? "\(battle.name), boss" : battle.name) {
            selected = battle.id
        }
    }

    /// Grouped by area, in the engine's order.
    private func load() {
        GL.makeCurrent()
        var grouped: [Area] = []
        for index in 0..<max(0, bs_dojo_count()) {
            let info = bs_dojo_battle(index)
            let battle = Battle(id: Int(index), name: String(cString: info.name),
                                area: String(cString: info.area), boss: info.boss)
            if let group = grouped.firstIndex(where: { $0.id == battle.area }) {
                grouped[group].battles.append(battle)
            } else {
                grouped.append(Area(id: battle.area, battles: [battle]))
            }
        }
        areas = grouped
    }
}
