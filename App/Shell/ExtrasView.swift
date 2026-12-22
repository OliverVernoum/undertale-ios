import SwiftUI

/// Optional changes to the game. Everything is off until chosen.
enum Extras {
    static let border = "extras.border"
    static let title = "extras.title"
    static let console = "extras.consoleContent"
    static let colored = "extras.coloredSprites"
    static let backgrounds = "extras.battleBackgrounds"
    static let damaged = "extras.damagedSprites"

    static var hasBorder: Bool { UserDefaults.standard.integer(forKey: border) != Int(BS_BORDER_OFF.rawValue) }

    /// There is no room for a border in portrait, so it is left off there.
    static func current(portrait: Bool) -> BSExtras {
        let defaults = UserDefaults.standard
        return BSExtras(border: portrait ? Int32(BS_BORDER_OFF.rawValue) : Int32(defaults.integer(forKey: border)),
                        title: Int32(defaults.integer(forKey: title)),
                        consoleContent: defaults.bool(forKey: console),
                        coloredSprites: defaults.bool(forKey: colored),
                        battleBackgrounds: defaults.bool(forKey: backgrounds),
                        damagedSprites: defaults.bool(forKey: damaged))
    }

    static func reset() {
        for key in [border, title, console, colored, backgrounds, damaged] {
            UserDefaults.standard.removeObject(forKey: key)
        }
    }
}

struct ExtrasView: View {
    @AppStorage(Extras.border) private var border = 0
    @AppStorage(Extras.title) private var title = 0
    @AppStorage(Extras.console) private var console = false
    @AppStorage(Extras.colored) private var colored = false
    @AppStorage(Extras.backgrounds) private var backgrounds = false
    @AppStorage(Extras.damaged) private var damaged = false
    @State private var unlocked: UInt32 = 1

    /// In BSBorder order.
    private static let borders = ["Off", "Simple", "Sepia", "Dynamic (area)", "True Lab", "Castle", "Fire",
                                  "Water", "Tundra", "Ruins", "Rad"]
    /// In BSTitle order.
    private static let titles: [(name: String, hint: String)] = [
        ("Original", ""),
        ("Ruins", "Save in the Ruins"),
        ("Snowdin", "Save in Snowdin"),
        ("Waterfall", "Save in Waterfall"),
        ("Hotland", "Save in Hotland"),
        ("Core", "Save in the Core"),
        ("New Home", "Reach New Home"),
        ("True Lab", "Visit the True Lab"),
    ]

    var body: some View {
        Form {
            Section {
                Picker("Border", selection: $border) {
                    ForEach(Self.borders.indices, id: \.self) { Text(Self.borders[$0]).tag($0) }
                }
            } footer: {
                Text("Shown in landscape only.")
            }
            Section("Title screen") {
                ForEach(Self.titles.indices, id: \.self) { index in
                    let locked = index != 0 && unlocked & (1 << UInt32(index)) == 0
                    titleRow(Self.titles[index].name, value: index,
                             hint: locked ? Self.titles[index].hint : nil)
                }
                titleRow("Shuffle", value: Int(BS_TITLE_SHUFFLE.rawValue), hint: nil)
            }
            Section {
                Toggle("Console content", isOn: $console)
                Toggle("Colored sprites", isOn: $colored)
                Toggle("Battle backgrounds", isOn: $backgrounds)
                Toggle("Damaged sprites", isOn: $damaged)
            }
            Section {
                Button("Original game") { Extras.reset() }
            } footer: {
                Text("Turns every extra off.")
            }
        }
        .navigationTitle("Extras")
        .onAppear {
            GL.makeCurrent()
            unlocked = bs_unlocked_titles(SaveStore.savesFolder.path)
        }
    }

    /// A hint means the title is still locked.
    private func titleRow(_ name: String, value: Int, hint: String?) -> some View {
        Button {
            title = value
        } label: {
            HStack {
                VStack(alignment: .leading) {
                    Text(name)
                    if let hint { Text(hint).font(.caption).foregroundStyle(.secondary) }
                }
                Spacer()
                if hint != nil {
                    Image(systemName: "lock.fill").accessibilityHidden(true)
                } else if title == value {
                    Image(systemName: "checkmark").accessibilityHidden(true)
                }
            }
        }
        .foregroundStyle(.primary)
        .disabled(hint != nil)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(hint.map { "\(name), locked. \($0)" } ?? name)
        .accessibilityAddTraits(title == value && hint == nil ? [.isButton, .isSelected] : .isButton)
    }
}
