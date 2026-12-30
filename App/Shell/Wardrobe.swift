import CryptoKit
import Foundation

// Foundation only: the unit tests compile this file without the app or the engine.

/// Looks and sounds for the menus, unlocked by achievements. All songs, sounds and pictures come from the player's own games.
struct Cosmetic: Equatable {
    enum Kind: String, CaseIterable {
        case icon, soul, backdrop, song, darkSong, sounds

        var title: String {
            switch self {
            case .icon: return "App icon"
            case .soul: return "Soul colour"
            case .backdrop: return "Backdrop"
            case .song: return "Menu song"
            case .darkSong: return "Song in DELTARUNE's menus"
            case .sounds: return "Menu sounds"
            }
        }
        var key: String { "wardrobe." + rawValue }
    }

    let kind: Kind
    /// Saved in the settings: never change it.
    let id: String
    let name: String
    /// The achievement that unlocks it, or "a|b": either of them; nil = from the beginning.
    let award: String?
    var awards: [String] { award?.components(separatedBy: "|") ?? [] }
    /// icon: where its picture is, as `Award.icon`. soul: RRGGBB or "rainbow". backdrop: a MenuScene, "wall5" or "black". Songs: a file. sounds: two sounds of UNDERTALE's. "" = as ever.
    let value: String

    init(_ kind: Kind, _ id: String, _ name: String, _ value: String, _ award: String? = nil) {
        (self.kind, self.id, self.name, self.value, self.award) = (kind, id, name, value, award)
    }

    /// The first of each kind is what the app has without a choice.
    static let all: [Cosmetic] = [
        .init(.icon, "heart", "Heart", ""),
        .init(.icon, "save", "Save point", "0 spr_savepoint 0"),
        .init(.icon, "darksave", "Dark save point", "1 spr_savepoint 0"),
        .init(.icon, "frisk", "The human", "0 spr_maincharad 0"),
        .init(.icon, "kris", "Kris", "1 spr_krisd_dark 0"),
        .init(.icon, "flowey", "Flowey", "0 spr_flowey 0", "ut_ruins"),
        .init(.icon, "toriel", "Toriel", "0 spr_toriel_d 0", "ut_home"),
        .init(.icon, "sans", "Sans", "0 spr_sansb_face 0", "ut_snowdin"),
        .init(.icon, "papyrus", "Papyrus", "0 spr_papyrushead_normal 0", "ut_pap_date"),
        .init(.icon, "undyne", "Undyne", "0 spr_undyne_d 0", "ut_undyne_friend"),
        .init(.icon, "alphys", "Alphys", "0 spr_alphys_d 0", "ut_alphys_date"),
        .init(.icon, "mettaton", "Mettaton", "0 spr_mettface1 0", "ut_core"),
        .init(.icon, "temmie", "Temmie", "0 spr_temmie_rt 0", "ut_temmie"),
        .init(.icon, "dog", "Annoying dog", "0 spr_tobdogl 0", "ut_dog"),
        .init(.icon, "ralsei", "Ralsei", "1 spr_ralseid 0", "dr_ch1"),
        .init(.icon, "susie", "Susie", "1 spr_susied 0", "dr_ch1"),
        .init(.icon, "lancer", "Lancer", "1 spr_lancer_dt 0", "dr_dojo_mini"),
        .init(.icon, "flowery", "Flowery", "5 spr_flowery_equipchar 0", "dr_garden"),
        .init(.icon, "aqua", "Aqua's knife", "5 spr_miniface_aqua 0", "dr_bouquet"),
        .init(.icon, "seth", "Seth's book", "5 spr_miniface_seth 0", "dr_bouquet"),
        .init(.icon, "blue", "Blue's shoes", "5 spr_miniface_blue 0", "dr_bouquet"),
        .init(.icon, "yellow", "Yellow's hat", "5 spr_miniface_yellow 0", "dr_bouquet"),
        .init(.icon, "orange", "Orange's glove", "5 spr_miniface_orange 0", "dr_bouquet"),
        .init(.icon, "green", "Green's pan", "5 spr_miniface_green 0", "dr_bouquet"),
        .init(.icon, "pink", "Pink", "5 spr_pink_front 0", "dr_pink"),
        .init(.icon, "queen", "Queen", "2 spr_face_queen 0", "dr_queen"),
        .init(.icon, "spamton", "Spamton", "2 spr_shop_spamton0 0", "dr_neo"),
        .init(.icon, "friend", "FRIEND", "2 IMAGE_FRIEND 0", "dr_friend"),

        .init(.soul, "red", "Red", ""),
        .init(.soul, "orange", "Orange", "FF9A2E", "ut_hotland"),
        .init(.soul, "yellow", "Yellow", "FFE03A", "ut_dojo_main"),
        .init(.soul, "green", "Green", "35D94A", "ut_undyne_friend"),
        .init(.soul, "aqua", "Light blue", "5CF0FF", "ut_peace_ruins"),
        .init(.soul, "blue", "Blue", "3C6CFF", "ut_snowdin"),
        .init(.soul, "purple", "Purple", "C65CFF", "ut_waterfall"),
        .init(.soul, "pink", "Pink", "FF7AC8", "dr_ch2"),
        .init(.soul, "white", "White", "FFFFFF", "dr_ch1"),
        .init(.soul, "mint", "Mint", "7CFFC4", "ut_daily"),
        .init(.soul, "rose", "Rose", "FF5C8A", "dr_daily"),
        .init(.soul, "rainbow", "Rainbow", "rainbow", "ut_tapper"),

        .init(.backdrop, "auto", "A new one on every page", ""),
        .init(.backdrop, "black", "Plain black", "black"),
        .init(.backdrop, "cave", "Cave", "cave"),
        .init(.backdrop, "ruins", "Ruins", "ruins", "ut_ruins"),
        .init(.backdrop, "snow", "Snow", "snow", "ut_snowdin"),
        .init(.backdrop, "marsh", "Marsh", "marsh", "ut_waterfall"),
        .init(.backdrop, "forge", "Heat", "forge", "ut_hotland"),
        .init(.backdrop, "core", "CORE wall", "wall5", "ut_core"),
        .init(.backdrop, "newhome", "New Home wall", "wall6", "ut_newhome"),
        .init(.backdrop, "truelab", "Hidden lab wall", "wall7", "ut_truelab"),

        .init(.song, "shop", "Shop", ""),
        .init(.song, "ruins", "Ruins", "mus_ruins.ogg", "ut_ruins"),
        .init(.song, "home", "Home", "mus_house1.ogg", "ut_home"),
        .init(.song, "snowdin", "Snowdin", "mus_town.ogg", "ut_snowdin"),
        .init(.song, "waterfall", "Waterfall", "mus_waterfall.ogg", "ut_waterfall"),
        .init(.song, "temmie", "Tem shop", "mus_temshop.ogg", "ut_temmie"),
        .init(.song, "lab", "Lab", "mus_lab.ogg", "ut_hotland"),
        .init(.song, "core", "CORE", "mus_core.ogg", "ut_core"),
        .init(.song, "dog", "Dog", "mus_dogsong.ogg", "ut_rich"),
        .init(.song, "spider", "Spiders", "mus_spider.ogg", "ut_nohit_muffet"),
        .init(.song, "show", "Showtime", "mus_mettaton_ex.ogg", "ut_nohit_mettaton"),
        .init(.song, "king", "The king", "mus_vsasgore.ogg", "ut_asgore"),
        .init(.song, "box", "Music box", "mus_musicbox.ogg", "ut_pacifist"),
        .init(.song, "spear", "The heroine", "mus_x_undyne.ogg", "ut_week"),
        .init(.song, "badtime", "Bad time", "mus_zz_megalovania.ogg", "ut_dojo_sans"),
        .init(.song, "him", "Gaster's Theme", "mus_st_him.ogg", "ut_mystery|dr_friend"),

        .init(.darkSong, "none", "Quiet", ""),
        .init(.darkSong, "castletown", "Castle Town", "castletown.ogg", "dr_castletown"),
        .init(.darkSong, "hipshop", "Seam's shop", "hip_shop.ogg", "dr_ch1"),
        .init(.darkSong, "cybershop", "Cyber shop", "cyber_shop.ogg", "dr_cyber"),
        .init(.darkSong, "city", "Cyber City", "cybercity.ogg", "dr_city"),
        .init(.darkSong, "tv", "TV time", "ch3_tvtime.ogg", "dr_tenna"),
        .init(.darkSong, "church", "Church", "quiet_church.ogg", "dr_church"),
        .init(.darkSong, "cafe", "Flower cafe", "flower_cafe.ogg", "dr_garden"),
        .init(.darkSong, "castle", "Flower Castle", "flower_castle.ogg", "dr_fcastle"),
        .init(.darkSong, "flowery", "Flowery", "flowery.ogg", "dr_bouquet"),
        .init(.darkSong, "legend", "The legend", "legend.ogg", "dr_week"),
        .init(.darkSong, "joker", "The prisoner", "joker.ogg", "dr_jevil"),
        .init(.darkSong, "him", "Another him", "AUDIO_ANOTHERHIM.ogg", "ut_mystery|dr_friend"),

        .init(.sounds, "classic", "Classic", ""),
        .init(.sounds, "dog", "Dog", "snd_squeak snd_pombark", "ut_snowdin"),
        .init(.sounds, "temmie", "Temmie", "snd_tem snd_tem2", "ut_temmie"),
        .init(.sounds, "bones", "Skeletons", "snd_txtsans snd_txtpap", "ut_pap_date"),
        .init(.sounds, "bell", "Bell", "snd_bell snd_item", "ut_peace_snowdin"),
        .init(.sounds, "robot", "Robot", "snd_mtt1 snd_mtt2", "ut_dojo_every"),
        .init(.sounds, "flower", "Flower", "snd_floweytalk1 snd_floweylaugh", "ut_neutral"),
    ]

    static func of(_ kind: Kind) -> [Cosmetic] { all.filter { $0.kind == kind } }

    func isUnlocked(by awards: [String: Date]) -> Bool { award == nil || self.awards.contains { awards[$0] != nil } || Workshop.given.contains(code) }

    /// What the phone gives it for in the workshop; tools/check_awards.py and shared.py count the same.
    var code: String { String(8001 + (Kind.allCases.firstIndex(of: kind)! + 1) * 100 + Cosmetic.of(kind).firstIndex(of: self)!) }

    /// What the player wears.
    static func chosen(_ kind: Kind, in defaults: UserDefaults = .standard) -> Cosmetic {
        let list = of(kind), id = defaults.string(forKey: kind.key)
        return list.first { $0.id == id } ?? list[0]
    }

    /// For bs_set_soul_colour.
    static func soulColour(_ value: String) -> Int32 { value == "rainbow" ? -1 : Int32(value, radix: 16) ?? 0 }
}

/// For the one who makes this app: three calls in a row, twelve digits that are nowhere in here, make the phone give things of the wardrobe by their number.
/// They are no achievements, and 8999 takes them back.
enum Workshop {
    static let secret = "a96ab74306ed63fd1121517e382adf0e1f8f5db7ea1ce82996c5cf1a762de331"
    private static let openKey = "workshop", givenKey = "wardrobe.given"
    private static var trail = ""
    static var isOpen: Bool { UserDefaults.standard.bool(forKey: openKey) }
    static var given: Set<String> { Set(UserDefaults.standard.stringArray(forKey: givenKey) ?? []) }

    /// nil = a call like any other.
    static func call(_ number: String, secret: String = secret, in defaults: UserDefaults = .standard) -> String? {
        trail = String((trail + number).suffix(12))
        guard defaults.bool(forKey: openKey) else {
            guard trail.count == 12, scrambled(trail) == secret else { return nil }
            defaults.set(true, forKey: openKey)
            return "* (Click.)\n* The workshop is open. What is locked in the wardrobe shows its number there: call it.\n* 8000 gives everything. 8999 takes it all back and closes the workshop."
        }
        switch number {
        case "8000":
            defaults.set(Cosmetic.all.map(\.code), forKey: givenKey)
            return "* (Click.)\n* Everything in the wardrobe is yours."
        case "8999":
            defaults.removeObject(forKey: givenKey)
            defaults.removeObject(forKey: openKey)
            return "* (Click.)\n* The workshop is closed."
        default:
            guard let item = Cosmetic.all.first(where: { $0.code == number }) else { return nil }
            defaults.set(Set(defaults.stringArray(forKey: givenKey) ?? []).union([number]).sorted(), forKey: givenKey)
            return "* (Click.)\n* \(item.kind.title): \(item.name) is yours."
        }
    }

    static func scrambled(_ digits: String) -> String {
        var data = Data(digits.utf8)
        for _ in 0..<5000 { data = Data(SHA256.hash(data: data)) } // slow to guess
        return data.map { String(format: "%02x", $0) }.joined()
    }
}

/// Small surprises of the start screens.
enum Surprises {
    static let lines = [
        "* The game is ready when you are.",
        "* Your heart glows softly in the dark.",
        "* A small red heart is ready for an adventure.",
        "* Somewhere, somebody is putting the kettle on.",
        "* It's a good day to make a new friend.",
        "* (Somebody scratched a phone number here: 0364.)",
        "* (Sometimes, you can hear a phone behind this box.)",
    ]

    /// Behind this line, twice in a hundred, is the phone.
    static let ring = "* (Ring, ring...)\n* (A phone is ringing behind this box.)"

    /// What the box on the start screen says. `luck` is 1...100, as the games' own hidden number.
    static func line(on date: Date, luck: Int, dark: Bool = false, in calendar: Calendar = .current) -> String {
        let now = calendar.dateComponents([.month, .day, .hour], from: date)
        if luck == 33 || luck == 34 { return ring }
        if luck == 66 { return "* ..." }
        if luck == 61 { return "* (Someone was just here.)" }
        switch (now.month, now.day) {
        case (12, 24), (12, 25): return "* It's snowing on the menu.\n* Happy holidays."
        case (1, 1): return "* Happy New Year!\n* May it fill you with determination."
        case (9, 15): return "* On this day, long ago, a child fell into the Underground."
        case (10, 31): return dark ? "* On this night, long ago, a new story began." : "* Happy Halloween.\n* Some bats came to visit. They'd like some candy."
        case (12, 31): return "* It's the last day of the year.\n* You made it all the way here."
        case (4, 1): return "* (A dog ate the text that was here.)"
        default: break
        }
        if (0..<5).contains(now.hour ?? 12) { return "* It's late.\n* Your heart is still awake, too." }
        return lines[luck % lines.count]
    }

    /// Days in a row that the garden was watered, with today. `last` is tomorrow after a flight to the west. Days are counted from any one day on.
    static func watered(last: Int, row: Int, today: Int) -> Int { last == today || last == today + 1 ? row : last == today - 1 ? row + 1 : 1 }

    /// The number of a day in this time zone.
    static func dayNumber(_ date: Date = Date(), in zone: TimeZone = .current) -> Int {
        Int(((date.timeIntervalSince1970 + Double(zone.secondsFromGMT(for: date))) / 86400).rounded(.down))
    }

    enum Sky { case day, dusk, night }

    /// The garden's, by the hour.
    static func sky(hour: Int) -> Sky { 7..<17 ~= hour ? .day : 5..<21 ~= hour ? .dusk : .night }

    enum Season: String { case snow, petals, blossom, bats, confetti }

    /// What moves behind the menus. `dark`: in DELTARUNE's, whose birthday is Halloween.
    static func season(on date: Date, dark: Bool, in calendar: Calendar = .current) -> Season? {
        let now = calendar.dateComponents([.month, .day], from: date)
        switch (now.month ?? 0) * 100 + (now.day ?? 0) {
        case 1224...1226: return .snow
        case 1231, 101: return .confetti
        case 915: return .petals
        case 1031 where dark: return .confetti
        case 1025...1031: return .bats
        default: return nil
        }
    }
}
