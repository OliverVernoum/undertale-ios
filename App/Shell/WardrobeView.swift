import SwiftUI

struct WardrobeView: View {
    let back: () -> Void
    @ObservedObject private var center = AwardCenter.shared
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
            PixelBox(footer: "Achievements unlock more. The soul's colour shows in the menus and in the Battle Dojo. In a fight, souls that change the rules keep their own colours.") {
                Text("\(have) of \(Cosmetic.all.count)").font(Theme.font(.title2)).foregroundStyle(Color(Theme.yellow))
            }
            ForEach(Cosmetic.Kind.allCases, id: \.self) { kind in
                PixelBox(header: kind.title) {
                    ForEach(Cosmetic.of(kind), id: \.id) { row($0, chosen: choice(kind)) }
                }
            }
        }
    }

    private func choice(_ kind: Cosmetic.Kind) -> Binding<String> {
        switch kind {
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
        return PixelButton(title: unlocked ? item.name : "???", detail: unlocked ? nil : hint(item), mark: worn ? "*" : nil, boxed: false, selected: worn,
                           spoken: [unlocked ? item.name : "Locked", unlocked ? nil : hint(item), worn ? "chosen" : nil].compactMap { $0 }.joined(separator: ", ")) {
            if unlocked { chosen.wrappedValue = item.id }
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
