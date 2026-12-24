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

    // Explicit: the memberwise initializer would be private because of the properties above.
    init(back: @escaping () -> Void) { self.back = back }

    var body: some View {
        PixelScreen(title: "GARDEN", back: back, scene: .garden) {
            GardenStage(flower: flower, met: met, visit: visit).overlay(Rectangle().strokeBorder(.white, lineWidth: 4).allowsHitTesting(false))
            Host("garden." + flower).id(flower)
            Text("\(met.count) of \(Garden.flowers.count) visited").font(Theme.font(.footnote)).foregroundStyle(Color(Theme.grey))
        }
        .onAppear { visit(flower) }
        .onDisappear { MenuMusic.shared.hangUp() }
    }

    private func visit(_ name: String) {
        flower = name
        MenuMusic.shared.call(PhoneCall(text: "", songs: [Host.all["garden." + name]?.song].compactMap { $0 }))
        if Garden.meet(name) { AwardCenter.shared.findSecret("dr_bouquet") }
        met = Garden.met
    }
}

/// Flowery's tree and a field of blossoms, with everybody standing in it. Measured in the game's pixels, 320 wide.
private struct GardenStage: View {
    let flower: String
    let met: Set<String>
    let visit: (String) -> Void
    @Environment(\.displayScale) private var scale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage(AppSettings.calm) private var calm = false

    // Explicit: the memberwise initializer would be private because of the properties above.
    init(flower: String, met: Set<String>, visit: @escaping (String) -> Void) {
        self.flower = flower
        self.met = met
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
                LinearGradient(colors: [Color(red: 0.05, green: 0.03, blue: 0.11), Color(red: 0.23, green: 0.10, blue: 0.29)], startPoint: .top, endPoint: .center)
                let scenery = Garden.scenery
                if let tree = scenery.first { sprite(tree, unit, x: left + 160 * unit, feet: 172 * unit) }
                if let field = scenery.last {
                    ForEach(-1..<2, id: \.self) { sprite(field, unit, x: left + (160 + CGFloat($0) * 320) * unit, feet: 318 * unit) }
                }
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
                if !calm, !reduceMotion { Weather(season: .blossom) }
            }
        }
        .aspectRatio(Self.size, contentMode: .fit)
        .clipped()
    }

    private func sprite(_ picture: UIImage, _ unit: CGFloat, x: CGFloat, feet: CGFloat) -> some View {
        let side = picture.size.width * unit
        return Image(uiImage: picture).interpolation(.none).resizable().frame(width: side, height: side).position(x: x, y: feet - side / 2).accessibilityHidden(true)
    }

    private func figure(_ name: String, _ unit: CGFloat) -> some View {
        TimelineView(.periodic(from: .now, by: 0.5)) { context in
            let pictures = Garden.pictures(name), beat = Int(context.date.timeIntervalSinceReferenceDate * 2)
            if !pictures.isEmpty {
                let picture = pictures[beat % pictures.count], side = picture.size.width * unit
                Image(uiImage: picture).interpolation(.none).resizable().frame(width: side, height: side)
                    .offset(y: name == flower && beat % 2 == 0 && !reduceMotion ? -3 * unit : 0) // whoever is visited hops
            }
        }
    }

    private func tap(_ name: String) {
        MenuMusic.shared.blip(BS_MENU_SELECT)
        visit(name)
    }
}
