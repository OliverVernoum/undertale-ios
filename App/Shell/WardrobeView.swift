import SwiftUI

struct WardrobeView: View {
    let back: () -> Void
    @ObservedObject private var center = AwardCenter.shared
    @ObservedObject private var pictures = Pictures.shared
    @ObservedObject private var updater = Updater.shared
    @AppStorage(Cosmetic.Kind.icon.key) private var icon = ""
    @AppStorage(Cosmetic.Kind.soul.key) private var soul = ""
    @AppStorage(Cosmetic.Kind.backdrop.key) private var backdrop = ""
    @AppStorage(Cosmetic.Kind.song.key) private var song = ""
    @AppStorage(Cosmetic.Kind.darkSong.key) private var darkSong = ""
    @AppStorage(Cosmetic.Kind.sounds.key) private var sounds = ""

    // Explicit: the memberwise initializer would be private because of the properties above.
    init(back: @escaping () -> Void) { self.back = back }

    var body: some View {
        let have = Cosmetic.all.filter { $0.isUnlocked(by: center.unlocked) }.count
        PixelScreen(title: "WARDROBE", back: back, scene: .marsh) {
            Host("wardrobe", choice: [icon, soul, backdrop, song, darkSong, sounds].joined(separator: " "))
            PixelBox(footer: "Achievements unlock more. The soul's colour shows in the menus and in the Battle Dojo. In a fight, souls that change the rules keep their own colours.") {
                Text("\(have) of \(Cosmetic.all.count)").font(Theme.font(.title2)).foregroundStyle(Color(Theme.yellow))
            }
            ForEach(Cosmetic.Kind.allCases, id: \.self) { kind in
                // They are cut from the player's own game.
                if kind != .icon || Art.fromGame {
                    PixelBox(header: kind.title, footer: kind == .icon ? iconNote : nil) {
                        if kind == .icon, AppIcon.inside.isEmpty {
                            PixelButton(title: updater.isChecking ? "Getting the app…" : "Put my icons in") { updater.putIconsIn() }.disabled(updater.isChecking)
                        }
                        ForEach(Cosmetic.of(kind), id: \.id) { row($0, chosen: choice(kind)) }
                    }
                }
            }
        }
    }

    private var iconNote: String {
        AppIcon.inside.isEmpty
            ? "iOS only takes icons that came with an installation, and this one had none. “Put my icons in” gets the app again with them. Choose AltStore or SideStore in the list and install it over this one: saves and games stay. After that you change the icon here at once."
            : "The icon on your home screen changes at once. When the app updates, take “Update, keep my icon”: iOS only takes icons that came with an installation."
    }

    /// Of a backdrop its picture, of a song or sound the achievement it came from.
    private func picture(_ item: Cosmetic) -> UIImage? {
        switch item.kind {
        case .icon: return item.value.isEmpty ? Art.image(Art.heart) : Pictures.image("icon_" + item.id)
        case .soul: return item.value == "rainbow" ? nil : Art.heart(in: Cosmetic.soulColour(item.value))
        case .backdrop: return item.value.isEmpty || item.value == "black" ? nil : Art.image(item.value.hasPrefix("wall") ? "wall" : "scene_" + item.value, area: Int(item.value.dropFirst(4)) ?? 0)
        case .song, .darkSong, .sounds: return item.award.flatMap(Pictures.image)
        }
    }

    private func choice(_ kind: Cosmetic.Kind) -> Binding<String> {
        switch kind {
        case .icon: return $icon
        case .soul: return $soul
        case .backdrop: return $backdrop
        case .song: return $song
        case .darkSong: return $darkSong
        case .sounds: return $sounds
        }
    }

    private func row(_ item: Cosmetic, chosen: Binding<String>) -> some View {
        let unlocked = item.isUnlocked(by: center.unlocked)
        let worn = Cosmetic.chosen(item.kind).id == item.id
        return PixelButton(title: unlocked ? item.name : "???", detail: unlocked ? nil : hint(item),
                           icon: unlocked ? fallback(item.kind) : "icon_lock", picture: unlocked ? picture(item) : nil, mark: worn ? "*" : nil, boxed: false, selected: worn,
                           spoken: [unlocked ? item.name : "Locked", unlocked ? nil : hint(item), worn ? "chosen" : nil].compactMap { $0 }.joined(separator: ", ")) {
            guard unlocked else { return }
            chosen.wrappedValue = item.id
            if item.kind == .icon { AppIcon.apply() }
        }
    }

    private func fallback(_ kind: Cosmetic.Kind) -> String {
        switch kind {
        case .icon, .soul, .backdrop: return "icon_extras"
        case .song, .darkSong: return "icon_note"
        case .sounds: return "icon_sound"
        }
    }

    private func hint(_ item: Cosmetic) -> String {
        guard let award = center.all.first(where: { $0.id == item.award }), award.hidden != true else { return "For a secret achievement." }
        return "For \u{201C}\(award.title)\u{201D}: \(award.text)"
    }
}

/// Square flakes, for a few days of the year.
struct Snowfall: View {
    var body: some View {
        TimelineView(.periodic(from: .now, by: 1 / 15)) { context in
            Canvas { canvas, size in
                let time = context.date.timeIntervalSinceReferenceDate
                for i in 0..<45 {
                    let speed = 18 + Double(i * 7 % 23), side = CGFloat(i % 3 == 0 ? 6 : 3)
                    let y = (time * speed + Double(i * 97)).truncatingRemainder(dividingBy: Double(size.height) + 12) - 12
                    let x = (Double(i * 61 % 100) / 100 * Double(size.width) + sin(time * 0.6 + Double(i)) * 12)
                    // On a grid, as pixel art moves
                    canvas.fill(Path(CGRect(x: (CGFloat(x) / 3).rounded() * 3, y: (CGFloat(y) / 3).rounded() * 3, width: side, height: side)), with: .color(.white.opacity(0.7)))
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
