import SwiftUI

/// Optional changes to the game. Everything is off until chosen.
enum Extras {
    static let border = "extras.border"
    static let title = "extras.title"
    static let console = "extras.consoleContent"
    static let colored = "extras.coloredSprites"
    static let backgrounds = "extras.battleBackgrounds"
    static let damaged = "extras.damagedSprites"
    static let mewSkin = "extras.mewSkin"
    static let fun = "extras.funValue"
    static let mewMew = "extras.madMewMew"

    /// Until one is chosen: Detailed if the user's picture is there, otherwise Random.
    static func skin(stored: Int?) -> Int {
        let hasPicture = Mod.mewPicture.isInstalled
        let skin = stored.flatMap { $0 < 0 ? nil : $0 }
            ?? Int(hasPicture ? BS_MEW_DETAILED.rawValue : BS_MEW_RANDOM.rawValue)
        // Without the picture the engine draws the coloured set for Detailed.
        return skin == Int(BS_MEW_DETAILED.rawValue) && !hasPicture ? Int(BS_MEW_COLOUR_1.rawValue) : skin
    }

    static var currentSkin: Int32 { Int32(skin(stored: UserDefaults.standard.object(forKey: mewSkin) as? Int)) }

    static var hasBorder: Bool { UserDefaults.standard.integer(forKey: border) != Int(BS_BORDER_OFF.rawValue) }

    /// There is no room for a border in portrait, so it is left off there.
    static func current(portrait: Bool) -> BSExtras {
        let defaults = UserDefaults.standard
        return BSExtras(border: portrait ? Int32(BS_BORDER_OFF.rawValue) : Int32(defaults.integer(forKey: border)),
                        title: Int32(defaults.integer(forKey: title)),
                        consoleContent: defaults.bool(forKey: console),
                        coloredSprites: defaults.bool(forKey: colored),
                        battleBackgrounds: defaults.bool(forKey: backgrounds),
                        damagedSprites: defaults.bool(forKey: damaged),
                        madMewMew: defaults.object(forKey: mewMew) as? Bool ?? true)
    }

    static func reset() {
        for key in [border, title, console, colored, backgrounds, damaged, fun] {
            UserDefaults.standard.removeObject(forKey: key)
        }
        UserDefaults.standard.set(Int(BS_MEW_WHITE.rawValue), forKey: mewSkin)
    }
}

struct ExtrasView: View {
    @AppStorage(Extras.border) private var border = 0
    @AppStorage(Extras.title) private var title = 0
    @AppStorage(Extras.console) private var console = false
    @AppStorage(Extras.colored) private var colored = false
    @AppStorage(Extras.backgrounds) private var backgrounds = false
    @AppStorage(Extras.damaged) private var damaged = false
    @AppStorage(Extras.mewSkin) private var mewSkin = -1 // not chosen yet
    @AppStorage(Extras.fun) private var fun = 0 // 0 = the save's own
    @State private var unlocked: UInt32 = 1

    /// In BSBorder order.
    private static let borders = ["Off", "Simple", "Sepia", "Dynamic (area)", "True Lab", "Castle", "Fire",
                                  "Water", "Tundra", "Ruins", "Rad"]
    /// In BSMewSkin order.
    private static let skins = ["Random", "Original (white)", "Coloured", "Detailed"]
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

    private static func funEvent(_ fun: Int) -> String {
        switch fun {
        case 1...39: return "Wrong number song (Snowdin)"
        case 40...45: return "A phone call from Sans (Snowdin)"
        case 46...50: return "A phone call from Alphys (Snowdin)"
        case 56...57: return "Nightmare word search (Snowdin)"
        case 61...63: return "A Gaster follower (Hotland)"
        case 65: return "Sound test room (Snowdin fishing rod, later in the game)"
        case 66: return "Mystery hallway (Waterfall)"
        case 80...89: return "Clam girl (Waterfall)"
        case 90...100: return "Goner Kid (Waterfall)"
        default: return "No known event"
        }
    }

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
            if Mod.mewMew.isInstalled {
                Section {
                    Picker("Mad Mew Mew look", selection: Binding(
                        get: { Extras.skin(stored: mewSkin) },
                        set: { mewSkin = $0 }
                    )) {
                        // Detailed is last, and needs the picture.
                        ForEach(0..<(Self.skins.count - (Mod.mewPicture.isInstalled ? 0 : 1)), id: \.self) {
                            Text(Self.skins[$0]).tag($0)
                        }
                    }
                } footer: {
                    Text("Takes effect at the next fight.")
                }
            }
            Section {
                Toggle("Choose the fun value", isOn: Binding(get: { fun != 0 }, set: { fun = $0 ? 66 : 0 }))
                if fun != 0 {
                    LabeledContent("Fun value", value: "\(fun)")
                    Slider(value: Binding(get: { Double(fun) }, set: { fun = Int($0.rounded()) }), in: 1...100, step: 1) {
                        Text("Fun value")
                    } minimumValueLabel: { Text("1") } maximumValueLabel: { Text("100") }
                    Text(Self.funEvent(fun)).foregroundStyle(.secondary)
                }
            } header: {
                Text("Fun value")
            } footer: {
                Text("The hidden number behind rare events. Set it before you enter the place. 61, 62, 63 and 65 stay a matter of luck even then, so leave and come back. The number is saved with your game.")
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
