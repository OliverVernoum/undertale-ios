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

    var body: some View {
        PixelButton(title: "Play", icon: "icon_play") { model.begin(.playing) }
        PixelButton(title: "Battle Dojo", icon: "icon_dojo") { model.screen = .dojo }
        PixelButton(title: "Achievements", icon: "icon_awards") { model.screen = .awards }
        PixelButton(title: "Wardrobe", icon: "icon_wardrobe") { model.screen = .wardrobe }
        if model.game.hasUndertaleFeatures {
            PixelButton(title: "Mods and extras", icon: "icon_extras") { model.screen = .page(.extras) }
        }
        if model.game == .deltarune, Garden.isOpen {
            PixelButton(title: "Garden", icon: "icon_flower") { model.screen = .garden }
        }
        PixelButton(title: "Settings", icon: "icon_settings") { model.showSettings = true }
        PixelButton(title: "Saves", icon: "icon_saves", action: saves)
    }
}

/// Under the buttons: a line, which very seldom hides a phone, and very seldom a dog.
struct HomeCorner: View {
    @ObservedObject var model: AppModel
    @State private var line = Surprises.line(on: Date(), luck: Int.random(in: 1...100), dark: Game.last == .deltarune)
    @State private var hasDog = Int.random(in: 1...30) == 1 || UserDefaults.standard.bool(forKey: "dog")

    var body: some View {
        MenuItem(activate: tapped) { _ in
            PixelBox { Typewriter(line: line) }.contentShape(Rectangle()).onTapGesture(perform: tapped)
        }
        .onAppear {
            Pictures.shared.makeIfNeeded()
            AppIcon.apply()
            AppIcon.offerOnce()
        }
        if hasDog, Art.image("dog1") != nil { SleepingDog { hasDog = false } }
    }

    private func tapped() {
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
            guard number.count == 4 else { return line = "* (It wants four digits.)" }
            let answer = Phone.call(number)
            line = answer.call.text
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
            Text("* (It is very quiet here.)\n\n* (The quiet notices you, and is polite about it.)")
                .font(Theme.font(.body)).foregroundStyle(Color(Theme.grey))
        }
        .onAppear { AwardCenter.shared.findSecret("ut_door") }
    }
}

/// The heart of the menus is broken for a minute after walking out of a battle.
@MainActor
enum BrokenHeart {
    static var until = Date.distantPast
    static var isNow: Bool { Date() < until }
}
