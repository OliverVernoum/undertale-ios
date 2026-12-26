import SwiftUI

/// The flowers of DELTARUNE's chapter 5, who are in hosts.json as "garden.aqua" and so on.
enum Garden {
    static let flowers = ["aqua", "seth", "blue", "yellow", "orange", "green", "pink", "flowery"]
    private static let metKey = "garden.met"

    /// As soon as there are pictures of them, so with chapter 5.
    @MainActor static var isOpen: Bool { !pictures("aqua").isEmpty }

    /// The one or two pictures of how they stand.
    @MainActor static func pictures(_ flower: String) -> [UIImage] {
        (Host.all["garden." + flower]?.stand ?? []).flatMap(Host.frames).compactMap { Pictures.image($0.name) }
    }

    @MainActor static var scenery: [UIImage] {
        (Host.all["garden.flowery"]?.scenery ?? []).flatMap(Host.frames).compactMap { Pictures.image($0.name) }
    }

    static var met: Set<String> { Set(UserDefaults.standard.stringArray(forKey: metKey) ?? []) }

    /// True with the last one.
    static func meet(_ flower: String) -> Bool {
        let now = met.union([flower])
        UserDefaults.standard.set(now.sorted(), forKey: metKey)
        return now.isSuperset(of: flowers)
    }
}

/// Somebody to visit, each with their own song. The Android app has the same (Menus.java, garden).
struct GardenView: View {
    let back: () -> Void
    @State private var flower = Garden.flowers.randomElement() ?? "aqua"
    @State private var met = Garden.met
    @State private var speaker = ""
    @AppStorage("garden.watered") private var last = 0
    @AppStorage("garden.row") private var row = 0

    // Explicit: the memberwise initializer would be private because of the properties above.
    init(back: @escaping () -> Void) { self.back = back }

    var body: some View {
        PixelScreen(title: "GARDEN", back: back, scene: .garden) {
            GardenStage(flower: flower, speaker: speaker, met: met, days: last >= today - 1 ? min(7, row) : 0, visit: visit).overlay(Rectangle().strokeBorder(.white, lineWidth: 4).allowsHitTesting(false))
            Host("garden." + flower) { speaker = $0 }.id(flower)
            Text("\(met.count) of \(Garden.flowers.count) visited").font(Theme.font(.footnote)).foregroundStyle(Color(Theme.grey))
            if last == today || last == today + 1 {
                Text(row == 1 ? "Watered today." : "Watered \(row) days in a row.").font(Theme.font(.footnote)).foregroundStyle(Color(Theme.grey))
            } else {
                PixelButton(title: "Water the flowers", action: water)
            }
        }
        .onAppear { visit(flower) }
        .onDisappear { MenuMusic.shared.hangUp() }
    }

    private var today: Int { Surprises.dayNumber() }

    private func water() {
        row = Surprises.watered(last: last, row: row, today: today)
        last = today
        speaker = GardenStage.everybody
        if row >= 7 { AwardCenter.shared.findSecret("dr_water") }
    }

    private func visit(_ name: String) {
        flower = name
        speaker = name
        MenuMusic.shared.call(PhoneCall(text: "", songs: [Host.all["garden." + name]?.song].compactMap { $0 }))
        if Garden.meet(name) { AwardCenter.shared.findSecret("dr_bouquet") }
        met = Garden.met
    }
}

/// Flowery's tree and a field of blossoms, with everybody standing in it. Measured in the game's pixels, 320 wide.
private struct GardenStage: View {
    /// As `speaker`, when they were watered.
    static let everybody = "all"

    let flower: String
    /// Who hops.
    let speaker: String
    let met: Set<String>
    /// Watered in a row: so many blossoms at the front.
    let days: Int
    let visit: (String) -> Void
    @Environment(\.displayScale) private var scale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage(AppSettings.calm) private var calm = false

    // Explicit: the memberwise initializer would be private because of the properties above.
    init(flower: String, speaker: String, met: Set<String>, days: Int, visit: @escaping (String) -> Void) {
        self.flower = flower
        self.speaker = speaker
        self.met = met
        self.days = days
        self.visit = visit
    }

    private static let size = CGSize(width: 320, height: 276)
    /// Their feet. The Android app has the same (Garden.java).
    private struct Place {
        let name: String
        let x, y: CGFloat
    }
    private static let places = [
        Place(name: "green", x: 58, y: 176), Place(name: "yellow", x: 126, y: 176), Place(name: "flowery", x: 194, y: 176), Place(name: "blue", x: 262, y: 176),
        Place(name: "aqua", x: 42, y: 252), Place(name: "orange", x: 121, y: 252), Place(name: "seth", x: 199, y: 252), Place(name: "pink", x: 278, y: 252),
    ]

    var body: some View {
        GeometryReader { area in
            // Whole pixels of the screen for each of the picture
            let unit = max(1, (area.size.width * scale / Self.size.width).rounded(.down)) / scale
            let left = ((area.size.width - Self.size.width * unit) / 2 * scale).rounded() / scale
            ZStack(alignment: .topLeading) {
                LinearGradient(colors: Self.colours(sky), startPoint: .top, endPoint: .center)
                if sky == .night { stars(unit, area.size.width) }
                let scenery = Garden.scenery
                if let tree = scenery.first { sprite(tree, unit, x: left + 160 * unit, feet: 172 * unit) }
                if let field = scenery.last {
                    ForEach(-1..<2, id: \.self) { sprite(field, unit, x: left + (160 + CGFloat($0) * 320) * unit, feet: 318 * unit) }
                }
                if sky != .day { tint.allowsHitTesting(false) }
                ForEach(Self.places, id: \.name) { place in
                    MenuItem(above: true, activate: { tap(place.name) }) { chosen in
                        VStack(spacing: 1) {
                            figure(place.name, unit)
                            Text(place.name.capitalized).font(Theme.font(.footnote))
                                .foregroundStyle(Color(chosen || flower == place.name ? Theme.yellow : met.contains(place.name) ? .white : Theme.grey))
                        }
                        .frame(width: 76 * unit)
                        .contentShape(Rectangle())
                        .onTapGesture { tap(place.name) }
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(place.name.capitalized)
                        .accessibilityAddTraits(flower == place.name ? [.isButton, .isSelected] : .isButton)
                    }
                    .frame(width: 78 * unit, height: 90 * unit, alignment: .bottom)
                    .position(x: left + place.x * unit, y: (place.y + 15 - 45) * unit)
                }
                Canvas { canvas, _ in
                    for i in 0..<days {
                        let x = left + (160 + (CGFloat(i) - CGFloat(days - 1) / 2) * 14) * unit, y = 278 * unit
                        let colour: Color = i == 6 ? .yellow : Color(red: 1, green: 0.47, blue: 0.6)
                        // A cross of petals around a white middle
                        canvas.fill(Path(CGRect(x: x - 3 * unit, y: y - unit, width: 6 * unit, height: 2 * unit)), with: .color(colour))
                        canvas.fill(Path(CGRect(x: x - unit, y: y - 3 * unit, width: 2 * unit, height: 6 * unit)), with: .color(colour))
                        canvas.fill(Path(CGRect(x: x - unit, y: y - unit, width: 2 * unit, height: 2 * unit)), with: .color(.white))
                    }
                }
                .allowsHitTesting(false).accessibilityHidden(true)
                if !calm, !reduceMotion { Weather(season: .blossom) }
            }
        }
        .aspectRatio(Self.size, contentMode: .fit)
        .clipped()
    }

    private var sky: Surprises.Sky {
        #if DEBUG
        switch UserDefaults.standard.string(forKey: "sky") {
        case "day": return .day
        case "dusk": return .dusk
        case "night": return .night
        default: break
        }
        #endif
        return Surprises.sky(hour: Calendar.current.component(.hour, from: Date()))
    }

    private static func colours(_ sky: Surprises.Sky) -> [Color] {
        switch sky {
        case .day: return [Color(red: 0.29, green: 0.56, blue: 0.85), Color(red: 0.77, green: 0.89, blue: 0.97)]
        case .dusk: return [Color(red: 0.23, green: 0.10, blue: 0.29), Color(red: 0.94, green: 0.54, blue: 0.35)]
        case .night: return [Color(red: 0.02, green: 0.02, blue: 0.06), Color(red: 0.14, green: 0.11, blue: 0.30)]
        }
    }

    /// Over the tree and the field, not over the flowers.
    private var tint: Color { sky == .dusk ? Color(red: 0.94, green: 0.54, blue: 0.35).opacity(0.14) : Color(red: 0.03, green: 0.02, blue: 0.13).opacity(0.38) }

    private func stars(_ unit: CGFloat, _ width: CGFloat) -> some View {
        TimelineView(.periodic(from: .now, by: 0.5)) { context in
            Canvas { canvas, _ in
                let beat = Int(context.date.timeIntervalSinceReferenceDate * 2)
                for i in 0..<90 { // some of them twinkle
                    let x = CGFloat((i * i * 53 + i * 71) % 320) / 320 * width, y = CGFloat((i * i * 29 + i * 17) % 150) * unit
                    let bright = i % 5 == beat % 5 && !calm && !reduceMotion ? 0.4 : 0.75
                    canvas.fill(Path(CGRect(x: x, y: y, width: unit, height: unit)), with: .color(.white.opacity(bright)))
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func sprite(_ picture: UIImage, _ unit: CGFloat, x: CGFloat, feet: CGFloat) -> some View {
        let side = picture.size.width * unit
        return Image(uiImage: picture).interpolation(.none).resizable().frame(width: side, height: side).position(x: x, y: feet - side / 2)
            .allowsHitTesting(UserDefaults.standard.bool(forKey: "oldhits")) // the tree is higher than the garden: cut off, but still over the Back button
            .accessibilityHidden(true)
    }

    private func figure(_ name: String, _ unit: CGFloat) -> some View {
        TimelineView(.periodic(from: .now, by: 0.5)) { context in
            let pictures = Garden.pictures(name), beat = Int(context.date.timeIntervalSinceReferenceDate * 2)
            if !pictures.isEmpty {
                let picture = pictures[beat % pictures.count], side = picture.size.width * unit
                Image(uiImage: picture).interpolation(.none).resizable().frame(width: side, height: side)
                    .offset(y: (name == speaker || speaker == Self.everybody) && beat % 2 == 0 && !reduceMotion ? -3 * unit : 0) // whoever is visited hops
            }
        }
    }

    private func tap(_ name: String) {
        MenuMusic.shared.blip(BS_MENU_SELECT)
        visit(name)
    }
}
