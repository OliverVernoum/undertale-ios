import SwiftUI

/// Optional changes to the game. Everything is off until chosen.
enum Extras {
    static let border = "extras.border"
    static let title = "extras.title"
    static let console = "extras.consoleContent"
    static let colored = "extras.coloredSprites"
    static let backgrounds = "extras.battleBackgrounds"
    static let damaged = "extras.damagedSprites"
    static let signs = "extras.attackSigns"
    static let itemInfo = "extras.itemInfo"
    static let mewSkin = "extras.mewSkin"
    static let fun = "extras.funValue"
    static let mewMew = "extras.madMewMew"
    static let lastBorder = "extras.lastBorder"

    /// On until switched off; does nothing without the file.
    static var mewMewOn: Bool { UserDefaults.standard.object(forKey: mewMew) as? Bool ?? true }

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
                        attackSigns: defaults.bool(forKey: signs),
                        itemInfo: defaults.bool(forKey: itemInfo),
                        madMewMew: mewMewOn)
    }

    static func reset() {
        for key in [border, title, console, colored, backgrounds, damaged, signs, itemInfo, fun] {
            UserDefaults.standard.removeObject(forKey: key)
        }
        UserDefaults.standard.set(false, forKey: mewMew)
        UserDefaults.standard.set(Int(BS_MEW_WHITE.rawValue), forKey: mewSkin)
    }
}

struct ExtrasView: View {
    let back: () -> Void

    @AppStorage(Extras.border) private var border = 0
    @AppStorage(Extras.lastBorder) private var lastBorder = 0
    @AppStorage(Extras.title) private var title = 0
    @AppStorage(Extras.console) private var console = false
    @AppStorage(Extras.colored) private var colored = false
    @AppStorage(Extras.backgrounds) private var backgrounds = false
    @AppStorage(Extras.damaged) private var damaged = false
    @AppStorage(Extras.signs) private var signs = false
    @AppStorage(Extras.itemInfo) private var itemInfo = false
    @AppStorage(Extras.mewMew) private var mewMew = true
    @AppStorage(Extras.mewSkin) private var mewSkin = -1 // not chosen yet
    @AppStorage(Extras.fun) private var fun = 0 // 0 = the save's own
    @State private var unlocked: UInt32 = 1
    @State private var door = false

    // Explicit: the memberwise initializer would be private because of the properties above.
    init(back: @escaping () -> Void) { self.back = back }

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

    private var bordersOn: Binding<Bool> {
        Binding(
            get: { border != Int(BS_BORDER_OFF.rawValue) },
            set: { on in
                if on {
                    border = lastBorder != 0 ? lastBorder : Int(BS_BORDER_DYNAMIC.rawValue)
                } else {
                    lastBorder = border
                    border = Int(BS_BORDER_OFF.rawValue)
                }
            })
    }

    // Split into small pieces: one large view builder is slow for the Swift type checker.
    var body: some View {
        if door { DoorView { door = false } } else { extras }
    }

    private var extras: some View {
        PixelScreen(title: "EXTRAS", back: back, scene: .marsh) {
            Host("extras")
            modsBox
            moreBox
            titleBox
            funBox
            PixelBox(footer: "Turns every extra and mod off.") {
                PixelButton(title: "Original game") { Extras.reset() }
            }
        }
        .onAppear {
            GL.makeCurrent()
            unlocked = bs_unlocked_titles(SaveStore.savesFolder.path)
        }
    }

    private var borderOptions: [(value: Int, name: String)] {
        var options: [(value: Int, name: String)] = []
        for index in 1..<Self.borders.count { options.append((value: index, name: Self.borders[index])) }
        return options
    }

    private var skinOptions: [(value: Int, name: String)] {
        // Detailed is last, and needs the picture.
        let count = Self.skins.count - (Mod.mewPicture.isInstalled ? 0 : 1)
        var options: [(value: Int, name: String)] = []
        for index in 0..<count { options.append((value: index, name: Self.skins[index])) }
        return options
    }

    /// Switching her on also turns on the console content her door is in.
    private var mewMewSwitch: Binding<Bool> {
        Binding(get: { mewMew }, set: { on in
            mewMew = on
            if on { console = true }
        })
    }

    private var skinChoice: Binding<Int> {
        Binding(get: { Extras.skin(stored: mewSkin) }, set: { mewSkin = $0 })
    }

    private var modsBox: some View {
        PixelBox(header: "Mods") {
            PixelToggle(title: "Colored sprites", note: "Uses your colour mod when present.", isOn: $colored)
            PixelToggle(title: "Borders", note: "Shown in landscape only.", isOn: bordersOn)
            if border != Int(BS_BORDER_OFF.rawValue) {
                PixelPicker(title: "Border", selection: $border, options: borderOptions)
            }
            if Mod.mewMew.isInstalled {
                PixelToggle(title: "Mad Mew Mew", note: "Her story door also needs Console content.",
                            isOn: mewMewSwitch)
                if mewMew {
                    PixelPicker(title: "Her look (from the next fight)", selection: skinChoice, options: skinOptions)
                }
            }
        }
    }

    private var moreBox: some View {
        PixelBox(header: "More") {
            PixelToggle(title: "Console content", isOn: $console)
            PixelToggle(title: "Battle backgrounds", isOn: $backgrounds)
            PixelToggle(title: "Damaged sprites", note: "Tears and cracks as an enemy weakens.", isOn: $damaged)
            PixelToggle(title: "Attack signs", note: "Blue attacks get stripes across: stand still. Orange ones get stripes along: keep moving.", isOn: $signs)
            PixelToggle(title: "Item info", note: "Battles show what the chosen item does.", isOn: $itemInfo)
        }
    }

    private var titleBox: some View {
        PixelBox(header: "Title screen") {
            ForEach(Self.titles.indices, id: \.self) { index in
                let locked = index != 0 && unlocked & (1 << UInt32(index)) == 0
                titleRow(Self.titles[index].name, value: index, hint: locked ? Self.titles[index].hint : nil)
            }
            titleRow("Shuffle", value: Int(BS_TITLE_SHUFFLE.rawValue), hint: nil)
        }
    }

    private var funSwitch: Binding<Bool> {
        Binding(get: { fun != 0 }, set: { fun = $0 ? 66 : 0 })
    }

    private var funAmount: Binding<Double> {
        Binding(get: { Double(fun) }, set: { fun = Int($0.rounded()) })
    }

    private var funBox: some View {
        PixelBox(header: "Fun value",
                 footer: "The hidden number behind rare events. Set it before you enter the place. 61, 62, 63 and 65 stay a matter of luck even then, so leave and come back. The number is saved with your game.") {
            PixelToggle(title: "Choose it", isOn: funSwitch)
            if fun != 0 {
                PixelSlider(title: "Fun value", value: funAmount, range: 1...100, step: 1, text: "\(fun)")
                Text(Self.funEvent(fun)).font(Theme.font(.footnote)).foregroundStyle(Color(Theme.grey))
                if fun == 66 { PixelButton(title: "* (A grey door.)", boxed: false) { door = true } }
            }
        }
    }

    /// A hint means the title is still locked.
    private func titleRow(_ name: String, value: Int, hint: String?) -> some View {
        PixelButton(title: name, detail: hint, mark: hint != nil ? "LOCKED" : (title == value ? "*" : nil),
                    boxed: false, selected: hint == nil && title == value,
                    spoken: hint.map { "\(name), locked. \($0)" } ?? name) {
            title = value
        }
        .disabled(hint != nil)
    }
}
