import SwiftUI

/// One practice battle and the LV to fight it at.
struct DojoRun: Equatable {
    /// Not an index into the engine's list: this fight has its own start call.
    static let mewMew: Int32 = -1

    let battle: Int32
    let level: Int32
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
        NavigationStack {
            List {
                if accepted {
                    Section {
                        Stepper("LV \(level)", value: $level, in: 1...20)
                    }
                    if Mod.mewMew.isInstalled {
                        Section("Mod") {
                            row(Battle(id: Int(DojoRun.mewMew), name: "Mad Mew Mew", area: "Mod", boss: true))
                        }
                    }
                    ForEach(areas) { area in
                        Section(area.id) {
                            ForEach(area.battles) { row($0) }
                        }
                    }
                }
            }
            .navigationTitle("Battle Dojo")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Home", action: close)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Start") { start(DojoRun(battle: Int32(selected), level: Int32(level))) }
                        .disabled(!accepted || !canStart)
                }
            }
        }
        .onAppear {
            load()
            warning = !accepted
        }
        .alert("Spoilers ahead", isPresented: $warning) {
            Button("Show battles") { accepted = true }
            Button("Go back", role: .cancel, action: close)
        } message: {
            Text("The battle list names bosses from the whole game.")
        }
    }

    private var canStart: Bool {
        if selected == Int(DojoRun.mewMew) { return Mod.mewMew.isInstalled }
        return areas.contains { $0.battles.contains { $0.id == selected } }
    }

    private func row(_ battle: Battle) -> some View {
        Button {
            selected = battle.id
        } label: {
            HStack {
                Text(battle.name)
                if battle.boss {
                    Text("BOSS").font(.caption.bold()).foregroundStyle(.red)
                }
                Spacer()
                if selected == battle.id { Image(systemName: "checkmark") }
            }
        }
        .foregroundStyle(.primary)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(battle.boss ? "\(battle.name), boss" : battle.name)
        .accessibilityAddTraits(selected == battle.id ? [.isButton, .isSelected] : .isButton)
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
