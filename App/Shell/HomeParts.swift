import SwiftUI

/// The start screens of both games, in one order. The Android app has the same (Menus.java, home).
struct HomeButtons: View {
    @ObservedObject var model: AppModel
    let saves: () -> Void
    @ObservedObject private var pictures = Pictures.shared

    // Explicit: the memberwise initializer would be private because of the property above.
    init(model: AppModel, saves: @escaping () -> Void) {
        self.model = model
        self.saves = saves
    }

    /// As the games' own save box has it.
    private static func words(_ save: SaveSummary) -> String {
        let first = "\(save.name)   LV \(save.level)   \(save.clock)"
        return save.whereabouts.isEmpty ? first : first + "\n" + save.whereabouts
    }

    var body: some View {
        PixelButton(title: "Play", detail: model.save(of: model.game).map(Self.words), icon: "icon_play", roomy: true) { model.begin(.playing) }
        HStack(spacing: 4) {
            PixelTile(title: "Battle Dojo", icon: "icon_dojo") { model.screen = .dojo }
            PixelTile(title: "Saves", icon: "icon_saves", action: saves)
        }
        HStack(spacing: 4) {
            PixelTile(title: "Achievements", icon: "icon_awards", mark: News.mark(News.awards(of: model.game))) { model.screen = .awards }
            PixelTile(title: "Wardrobe", icon: "icon_wardrobe", mark: News.mark(News.clothes)) { model.screen = .wardrobe }
        }
        HStack(spacing: 4) {
            if model.game.hasUndertaleFeatures {
                PixelTile(title: "Extras", icon: "icon_extras") { model.screen = .page(.extras) }
            } else if Garden.isOpen {
                PixelTile(title: "Garden", icon: "icon_flower") { model.screen = .garden }
            }
            PixelTile(title: "Settings", icon: "icon_settings") { model.showSettings = true }
        }
        PixelButton(title: "Fan Fights", icon: "icon_dojo") { model.screen = .fanFights }
    }
}

/// Under the buttons: a line, which very seldom hides a phone, and very seldom a dog.
struct HomeCorner: View {
    @ObservedObject var model: AppModel
    @State private var talk = Talk()
    @State private var line = Surprises.line(on: Date(), luck: Int.random(in: 1...100), dark: Game.last == .deltarune)
    @State private var hasDog = Int.random(in: 1...30) == 1 || UserDefaults.standard.bool(forKey: "dog")

    var body: some View {
        MenuItem(activate: tapped) { _ in
            PixelBox { Typewriter(line: line, talk: talk) }.contentShape(Rectangle()).onTapGesture(perform: tapped)
        }
        .onAppear {
            // Not instead of the phone, which is seldom enough
            if line != Surprises.ring, let mood = Life.say("home", game: model.game) { line = mood }
            Pictures.shared.makeIfNeeded()
            AppIcon.apply()
            AppIcon.offerOnce()
        }
        if hasDog, Art.image("dog1") != nil { SleepingDog { hasDog = false } }
    }

    private func tapped() {
        if talk.hurry() { return }
        if line == Surprises.ring { return model.screen = .phone }
        let other = Surprises.line(on: Date(), luck: Int.random(in: 1...100), dark: model.game == .deltarune)
        line = other != line ? other : Surprises.lines.filter { $0 != line }.randomElement() ?? line
    }
}

private struct SleepingDog: View {
    let gone: () -> Void
    @State private var awake = false

    var body: some View {
        MenuItem(activate: wake) { _ in
            TimelineView(.periodic(from: .now, by: 0.7)) { context in
                let frame = awake ? 3 : Int(context.date.timeIntervalSinceReferenceDate / 0.7) % 2 + 1
                if let dog = Art.image("dog\(frame)") {
                    Image(uiImage: dog).interpolation(.none).resizable().frame(width: 87, height: 45)
                }
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
            .onTapGesture(perform: wake)
            .accessibilityElement()
            .accessibilityLabel("A sleeping dog")
            .accessibilityAddTraits(.isButton)
        }
    }

    private func wake() {
        guard !awake else { return }
        awake = true
        MenuMusic.shared.blip(BS_MENU_SELECT)
        Task {
            try? await Task.sleep(for: .seconds(1.2))
            gone()
            AwardCenter.shared.findSecret("ut_dog")
        }
    }
}

struct PhoneView: View {
    let back: () -> Void
    @State private var number = ""
    @State private var line = "* (A dialling tone.)"

    // Explicit: the memberwise initializer would be private because of the properties above.
    init(back: @escaping () -> Void) { self.back = back }

    var body: some View {
        PixelScreen(title: "PHONE", backTitle: "Hang up", back: back, scene: .cave) {
            PixelBox {
                Text(number.padding(toLength: 4, withPad: "-", startingAt: 0)).font(Theme.font(.largeTitle))
                    .foregroundStyle(Color(Theme.yellow)).frame(maxWidth: .infinity)
                    .accessibilityLabel(number.isEmpty ? "No number yet" : number)
                ForEach([["1", "2", "3"], ["4", "5", "6"], ["7", "8", "9"], ["C", "0", "Call"]], id: \.self) { row in
                    HStack(spacing: 0) { ForEach(row, id: \.self) { key in PixelButton(title: key) { press(key) } } }
                }
            }
            PixelBox { Text(line).font(Theme.font(.body)) }
        }
        .onDisappear { MenuMusic.shared.hangUp() }
    }

    private func press(_ key: String) {
        switch key {
        case "C": number = ""
        case "Call":
            guard number.count == 4 else { return line = "* (A phone number here has four digits.)" }
            let answer = Phone.call(number)
            line = Workshop.call(number) ?? answer.call.text
            MenuMusic.shared.call(answer.call)
            if number == "5276" { AwardCenter.shared.findSecret("dr_jarona") }
            number = ""
            if answer.three { AwardCenter.shared.findSecret("ut_phone") }
        default: if number.count < 4 { number += key }
        }
    }
}

/// Behind the fun value 66.
struct DoorView: View {
    let back: () -> Void

    var body: some View {
        PixelScreen(title: "", backTitle: "Leave", back: back) {
            Text("* (It's very quiet in here.)\n\n* (You feel like somebody was here a moment ago.)")
                .font(Theme.font(.body)).foregroundStyle(Color(Theme.grey))
        }
        .onAppear { AwardCenter.shared.findSecret("ut_door") }
    }
}

/// What the player did, for the lines in moods.json. The Android app has the same (Menus.java, life).
@MainActor
enum Life {
    /// The last fight since the app started: 1 won, 2 won without a hit, 3 lost, 4 left.
    private static var fight = 0, tries = 0, fell = 0
    /// Minutes of the last game since the app started.
    static var sitting = 0
    static var restored = false, imported = false

    static func fought(_ result: DojoResult?, tries before: Int) {
        guard let result else { (fight, tries, fell) = (4, 0, 0); return }
        fight = result.complete ? result.hits == 0 ? 2 : 1 : 3
        tries = result.complete ? 0 : before + 1
        fell = result.complete && before > 0 ? before + 1 : 0
        if !result.complete { BrokenHeart.until = Date().addingTimeInterval(60) }
    }

    static func started() {
        let defaults = UserDefaults.standard, today = Surprises.dayNumber()
        defaults.set(defaults.integer(forKey: "visits.day") == today ? defaults.integer(forKey: "visits") + 1 : 1, forKey: "visits")
        defaults.set(today, forKey: "visits.day")
        News.start()
    }

    static func say(_ page: String, game: Game) -> String? { Mood.say(page, state(game), today: Surprises.dayNumber()) }

    private static func state(_ game: Game) -> [String: Int] {
        let defaults = UserDefaults.standard, today = Surprises.dayNumber()
        var state: [String: Int] = ["fight": fight, "tries": tries, "fell": fell, "sat": sitting, "restored": restored ? 1 : 0, "imported": imported ? 1 : 0,
                     "hour": Calendar.current.component(.hour, from: Date()), "visits": defaults.integer(forKey: "visits"),
                     "newAwards": News.awards(of: game), "newClothes": News.clothes, "met": Garden.met.count, "backups": SaveStore.backups(game).count]
        let save = SaveSummary.newest(of: game, in: game.savesFolder)
        state["save"] = save == nil ? 0 : 1
        if let save {
            state["minutes"] = save.seconds / 60
            if game == .undertale, save.route == "No kills" { state["kills"] = 0 }
            if let place = save.place { state["in." + place] = 1 }
        }
        let played = defaults.integer(forKey: "stats.day." + game.rawValue)
        if played > 0 {
            state["away"] = max(0, today - played)
            if played >= today - 1 { state["row"] = defaults.integer(forKey: "stats.row." + game.rawValue) }
        }
        let all = AwardCenter.shared.all.filter { $0.game == game }, have = all.filter { AwardCenter.shared.unlocked[$0.id] != nil }.count
        state["awards"] = have
        state["percent"] = have * 100 / max(1, all.count)
        let log = ChallengeLog.load(game)
        state["daily"] = log.last == Challenge.day() ? 1 : 0
        state["dailyRow"] = log.streak
        let watered = defaults.integer(forKey: "garden.watered"), row = defaults.integer(forKey: "garden.row")
        state["water"] = watered >= today ? row : 0
        state["dry"] = watered > 0 && watered < today - 1 ? 1 : 0
        state["thirsty"] = game == .deltarune && row > 1 && watered == today - 1 ? 1 : 0
        state["assist"] = defaults.object(forKey: AppSettings.assistDamage) as? Int ?? 100 < 100 || defaults.bool(forKey: AppSettings.assistMercy) ? 1 : 0
        return state
    }
}

/// Achievements and clothes that came since the player last looked at them.
@MainActor
enum News {
    private static func seen(_ page: String) -> Date { UserDefaults.standard.object(forKey: "seen." + page) as? Date ?? .distantFuture }
    static func look(at page: String) { UserDefaults.standard.set(Date(), forKey: "seen." + page) }
    /// What is there before the first look is not new.
    static func start() { for page in ["awards", "wardrobe"] where UserDefaults.standard.object(forKey: "seen." + page) == nil { look(at: page) } }

    static func isNew(_ award: String, on page: String) -> Bool { AwardCenter.shared.unlocked[award].map { $0 > seen(page) } ?? false }
    static func awards(of game: Game) -> Int { AwardCenter.shared.all.filter { $0.game == game && isNew($0.id, on: "awards") }.count }
    static var clothes: Int { Cosmetic.all.filter { ($0.kind != .icon || Art.fromGame) && $0.awards.contains { isNew($0, on: "wardrobe") } }.count }
    static func mark(_ count: Int) -> String? { count > 0 ? "\(count) new" : nil }
}

/// The heart of the menus is broken for a minute after a lost battle, or walking out of one.
@MainActor
enum BrokenHeart {
    static var until = Date.distantPast
    static var isNow: Bool { Date() < until }
}
