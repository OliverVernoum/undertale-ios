import SwiftUI
import UIKit
import UIKit.UIGestureRecognizerSubclass

// What moves in the menus: the start of a battle, who walks by, and the seasons. "Reduce flashing" and the phone's
// Reduce Motion turn all of it off. The Android app has the same in Lively.java.

/// The heart blinks where it was, then falls into its place, as the games start a battle.
struct BattleStart: View {
    let dark: Bool
    /// Where the heart of the game will be, or nil for a place near the lower edge. Asked for again when the screen turns.
    let target: () -> CGRect?
    let done: () -> Void
    @State private var began = Date()
    #if DEBUG
    /// `-battlestart YES`, for a photograph
    static let stands = UserDefaults.standard.bool(forKey: "battlestart")
    #endif

    init(dark: Bool, target: @escaping () -> CGRect?, done: @escaping () -> Void) {
        self.dark = dark
        self.target = target
        self.done = done
    }

    var body: some View {
        GeometryReader { area in
            TimelineView(.animation) { context in
                #if DEBUG
                let time = Self.stands ? 0.7 : context.date.timeIntervalSince(began)
                #else
                let time = context.date.timeIntervalSince(began)
                #endif
                let fall = min(1, max(0, (time - 0.5) / 0.4))
                let frame = area.frame(in: .global), from = MenuFocus.heart ?? CGPoint(x: frame.midX, y: frame.midY)
                let there = target(), size = there.map { $0.width / 16 } ?? 1
                let to = there.map { CGPoint(x: $0.midX, y: $0.midY) } ?? CGPoint(x: frame.midX, y: frame.minY + frame.height * 0.8)
                Heart()
                    .scaleEffect(1 + (size - 1) * fall)
                    .opacity(time >= 0.5 || Int(max(0, time) * 10) % 2 == 0 ? 1 : 0)
                    .position(x: between(from.x, to.x, fall) - frame.minX, y: between(from.y, to.y, fall) - frame.minY)
            }
        }
        .background(Color.black)
        .ignoresSafeArea()
        .accessibilityHidden(true)
        .task {
            MenuMusic.shared.hush()
            for _ in 1...3 {
                MenuMusic.shared.speak(dark ? "1 snd_noise" : "0 snd_noise", loud: true)
                try? await Task.sleep(for: .seconds(1.0 / 6))
            }
            MenuMusic.shared.speak(dark ? "1 snd_weaponpull_fast" : "0 snd_battlefall", loud: true)
            try? await Task.sleep(for: .seconds(0.55))
            #if DEBUG
            if Self.stands { return }
            #endif
            if !Task.isCancelled { done() }
        }
    }
}

private func between(_ a: CGFloat, _ b: CGFloat, _ part: Double) -> CGFloat { a + (b - a) * CGFloat(part) }

/// How long nobody touched anything.
@MainActor
enum Idle {
    private(set) static var since = Date()
    private static weak var window: UIWindow?

    static func touched() { since = Date() }

    /// Sees every touch and takes none.
    private final class Watcher: UIGestureRecognizer {
        override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
            Idle.touched()
            state = .failed
        }
    }

    static func watch() {
        guard window == nil, let found = UIApplication.shared.connectedScenes.compactMap({ ($0 as? UIWindowScene)?.windows.first }).first else { return }
        window = found
        let watcher = Watcher()
        watcher.cancelsTouchesInView = false
        watcher.delaysTouchesEnded = false
        found.addGestureRecognizer(watcher)
    }
}

struct Walker: Decodable {
    let game: String
    let id: String
    /// "chapter sprite", facing left.
    let sprite: String
    let frames: Int
    /// Points in a second.
    let speed: Double
    var rare: Bool?
    /// Faces right instead.
    var right: Bool?
    /// What they may call out.
    var clips: [String]?

    static let all: [Walker] = Bundle.main.url(forResource: "walkers", withExtension: "json")
        .flatMap { try? Data(contentsOf: $0) }.flatMap { try? JSONDecoder().decode([Walker].self, from: $0) } ?? []
}

/// After a while without a touch somebody from the player's game walks along the lower edge.
struct Passersby: View {
    let dark: Bool
    @AppStorage(AppSettings.calm) private var calm = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var walk: Walk?

    private struct Walk {
        let pictures: [UIImage]
        let speed: Double
        let toRight: Bool
        let facesRight: Bool
        let began = Date()
    }

    init(dark: Bool) { self.dark = dark }

    var body: some View {
        GeometryReader { area in
            if let walk {
                TimelineView(.periodic(from: .now, by: 1 / 30)) { context in
                    let time = context.date.timeIntervalSince(walk.began), picture = walk.pictures[Int(max(0, time) * 6) % walk.pictures.count]
                    let side = picture.size.width * picture.scale * 2, way = time * walk.speed - side
                    Image(uiImage: picture).interpolation(.none).resizable().frame(width: side, height: side)
                        .scaleEffect(x: walk.toRight != walk.facesRight ? -1 : 1)
                        .offset(x: ((walk.toRight ? way : area.size.width - side - way) / 2).rounded() * 2, y: area.size.height - side)
                }
            }
        }
        .clipped()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .task(id: "\(dark) \(calm) \(reduceMotion)") {
            walk = nil
            guard !calm, !reduceMotion else { return }
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                #if DEBUG
                let wait: TimeInterval = UserDefaults.standard.bool(forKey: "hosts") ? 1 : 20
                #else
                let wait: TimeInterval = 20
                #endif
                guard !Task.isCancelled, Date().timeIntervalSince(Idle.since) > wait, let next = pick() else { continue }
                walk = next.walk
                if let clip = next.clip { MenuMusic.shared.speak(clip, loud: true) }
                let width = Double(UIScreen.main.bounds.width + (next.walk.pictures.first?.size.width ?? 0) * 4)
                try? await Task.sleep(for: .seconds(width / next.walk.speed))
                walk = nil
                Idle.touched()
            }
        }
    }

    private func pick() -> (walk: Walk, clip: String?)? {
        let rare = Int.random(in: 1...66) == 66
        let game = dark ? "deltarune" : "undertale"
        for walker in Walker.all.filter({ $0.game == game && ($0.rare ?? false) == rare }).shuffled() {
            let pictures = (0..<walker.frames).compactMap { frame in Pictures.image("walk_\(walker.id)_\(frame)") }
            if !pictures.isEmpty { return (Walk(pictures: pictures, speed: walker.speed, toRight: Bool.random(), facesRight: walker.right ?? false), walker.clips?.randomElement()) }
        }
        return nil
    }
}

/// Snow, petals, confetti or bats, for a few days of the year.
struct Weather: View {
    let season: Surprises.Season

    static var today: Surprises.Season? {
        #if DEBUG
        if let name = UserDefaults.standard.string(forKey: "season") { return Surprises.Season(rawValue: name) }
        #endif
        return Surprises.season(on: Date(), dark: Game.last == .deltarune)
    }

    private static let colours: [Surprises.Season: [Int]] = [
        .snow: [0xFFFFFF], .petals: [0xFFD640, 0xFFEE90], .blossom: [0xFF7898, 0xFFB4C8], .bats: [0xA070E0],
        // The seven kinds of soul
        .confetti: [0xF01838, 0xFF8C1E, 0xFFE040, 0x30D050, 0x40D8F0, 0x3C6CFF, 0xD050E0],
    ]
    private static let bat = [["#.......#", "##.#.#.##", "#########", "..#####..", "....#...."], ["...#.#...", "..#####..", ".#######.", "##.###.##", "#...#...#"]]

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1 / 15)) { context in
            Canvas { canvas, size in draw(in: canvas, size, at: context.date.timeIntervalSinceReferenceDate) }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func draw(in canvas: GraphicsContext, _ size: CGSize, at time: Double) {
        let colours: [Color] = (Self.colours[season] ?? []).map { rgb in
            let red = Double(rgb >> 16) / 255, green = Double(rgb >> 8 & 255) / 255, blue = Double(rgb & 255) / 255
            return Color(red: red, green: green, blue: blue).opacity(0.75)
        }
        // On a grid, as pixel art moves
        func square(_ x: Double, _ y: Double, _ w: Double, _ h: Double, _ i: Int) {
            let place = CGRect(x: (x / 3).rounded() * 3, y: (y / 3).rounded() * 3, width: w, height: h)
            canvas.fill(Path(place), with: .color(colours[i % colours.count]))
        }
        let width = Double(size.width), height = Double(size.height)
        if season == .bats {
            for i in 0..<8 {
                let speed = Double(30 + i * 11 % 25), level = 0.08 + Double(i * 37 % 80) / 100
                let way = time * speed + Double(i * 131)
                let x = way.truncatingRemainder(dividingBy: width + 60) - 30
                let y = height * level + sin(time * 1.5 + Double(i)) * 18
                let wings = Self.bat[Int(time * 5 + Double(i)) % 2]
                for (row, line) in wings.enumerated() {
                    for (column, mark) in line.enumerated() where mark == "#" { square(x + Double(column * 3), y + Double(row * 3), 3, 3, i) }
                }
            }
            return
        }
        for i in 0..<45 {
            let speed = Double(18 + i * 7 % 23), column = Double(i * 61 % 100) / 100
            let way = time * speed + Double(i * 97)
            let y = way.truncatingRemainder(dividingBy: height + 12) - 12
            let x = column * width + sin(time * 0.6 + Double(i)) * 12
            if season == .snow {
                let side: Double = i % 3 == 0 ? 6 : 3
                square(x, y, side, side, i)
            } else {
                let turned = Int(time * 3 + Double(i)) % 2 == 0
                square(x, y, turned ? 6 : 3, turned ? 3 : 6, i)
            }
        }
    }
}
