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
            Host(Game.last == .deltarune && Pictures.image("talk_spr_face_flowery_0") != nil ? "wardrobe.deltarune" : "wardrobe", choice: [icon, soul, backdrop, song, darkSong, sounds].joined(separator: " "))
            PixelBox(footer: "Achievements unlock more. The soul's colour shows in the menus and in the Battle Dojo. In a fight, souls that change the rules keep their own colours.") {
                Text("\(have) of \(Cosmetic.all.count)").font(Theme.font(.title2)).foregroundStyle(Color(Theme.yellow))
                PixelBar(part: Double(have) / Double(Cosmetic.all.count))
            }
            ForEach(Cosmetic.Kind.allCases, id: \.self) { kind in
                // They are cut from the player's own game.
                if kind != .icon || Art.fromGame {
                    PixelBox(header: kind.title, footer: kind == .icon ? iconNote : nil) {
                        if kind == .icon, AppIcon.someMissing {
                            PixelButton(title: updater.isChecking ? "Getting the app…" : "Put my icons in") { updater.putIconsIn() }.disabled(updater.isChecking)
                        }
                        let locked = Cosmetic.of(kind).filter { !$0.isUnlocked(by: center.unlocked) }
                        ForEach(Cosmetic.of(kind).filter { $0.isUnlocked(by: center.unlocked) } + locked.prefix(Workshop.isOpen ? .max : 2), id: \.id) { row($0, chosen: choice(kind)) }
                        if locked.count > 2, !Workshop.isOpen {
                            Text("and \(locked.count - 2) more to earn").font(Theme.font(.footnote)).foregroundStyle(Color(Theme.grey)).padding(.leading, 34)
                        }
                    }
                }
            }
        }
        .onDisappear { News.look(at: "wardrobe") }
    }

    private var iconNote: String {
        AppIcon.inside.isEmpty
            ? "iOS only takes icons that came with an installation, and this one had none. “Put my icons in” gets the app again with them. Choose AltStore or SideStore in the list and install it over this one: saves and games stay. After that you change the icon here at once."
            : AppIcon.someMissing
            ? "Some icons are newer than your installation, and iOS only takes icons that came with one. “Put my icons in” gets the app again with all of them. Choose AltStore or SideStore in the list and install it over this one: saves and games stay."
            : "The icon on your home screen changes at once. When the app updates, take “Update, keep my icon”: iOS only takes icons that came with an installation."
    }

    /// Of a backdrop its picture, of a song or sound the achievement it came from.
    private func picture(_ item: Cosmetic) -> UIImage? {
        switch item.kind {
        case .icon: return item.value.isEmpty ? Art.image(Art.heart) : Pictures.image("icon_" + item.id)
        case .soul: return item.value == "rainbow" ? nil : Art.heart(in: Cosmetic.soulColour(item.value))
        case .backdrop: return item.value.isEmpty || item.value == "black" ? nil : Art.image(item.value.hasPrefix("wall") ? "wall" : "scene_" + item.value, area: Int(item.value.dropFirst(4)) ?? 0)
        case .song, .darkSong, .sounds: return item.awards.lazy.compactMap(Pictures.image).first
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
        let worn = Cosmetic.chosen(item.kind).id == item.id, new = unlocked && item.awards.contains { News.isNew($0, on: "wardrobe") }
        return PixelButton(title: unlocked ? item.name : "???", detail: unlocked ? nil : hint(item),
                           icon: unlocked ? fallback(item.kind) : "icon_lock", picture: unlocked ? picture(item) : nil, mark: worn ? "*" : new ? "NEW" : nil, boxed: false, selected: worn,
                           spoken: [unlocked ? item.name : "Locked", unlocked ? nil : hint(item), worn ? "chosen" : nil, new ? "new" : nil].compactMap { $0 }.joined(separator: ", ")) {
            guard unlocked else { return }
            chosen.wrappedValue = item.id
            if AppIcon.isMissing(item) { updater.offeringIcons = true } else if item.kind == .icon { AppIcon.apply() }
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
        if Workshop.isOpen { return "\(item.name): call \(item.code)" }
        guard let award = center.all.first(where: { item.awards.contains($0.id) }), award.hidden != true else { return "For a secret achievement." }
        return "For \u{201C}\(award.title)\u{201D}: \(award.text)"
    }
}
