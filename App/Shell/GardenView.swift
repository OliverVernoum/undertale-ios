import SwiftUI

/// The flowers of DELTARUNE's chapter 5, who are in hosts.json as "garden.aqua" and so on.
enum Garden {
    static let flowers = ["aqua", "seth", "blue", "yellow", "orange", "green", "pink", "flowery"]
    private static let metKey = "garden.met"

    /// As soon as there are pictures of them, so with chapter 5.
    @MainActor static var isOpen: Bool { picture("aqua") != nil }

    @MainActor static func picture(_ flower: String) -> UIImage? {
        Host.all["garden." + flower]?.faces.first.flatMap { Host.frames($0).first }.flatMap { Pictures.image($0.name) }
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
            Host("garden." + flower).id(flower)
            PixelBox(footer: "\(met.count) of \(Garden.flowers.count) visited") {
                ForEach(Garden.flowers, id: \.self) { name in
                    PixelButton(title: name.capitalized, picture: Garden.picture(name), mark: met.contains(name) ? "*" : nil, boxed: false, selected: name == flower) { visit(name) }
                }
            }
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
