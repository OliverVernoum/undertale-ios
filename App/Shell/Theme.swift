import CoreText
import SwiftUI
import UIKit

/// Colours, font and art shared by the menus and touch controls.
enum Theme {
    // As in the art.
    static let orange = UIColor(red: 1, green: 0.55, blue: 0.13, alpha: 1)
    static let yellow = UIColor(red: 1, green: 0.84, blue: 0.25, alpha: 1)
    static let red = UIColor(red: 0.94, green: 0.1, blue: 0.22, alpha: 1)
    static let grey = UIColor(white: 0.75, alpha: 1) // secondary text, readable on black

    /// The game's own dialogue font and the logo-style lettering, made from the user's files by tools/game_fonts.py or LookMaker.
    private static var gameFont = register("GameMain", "game_main.ttf")
    private static let titleFont = register("GameTitle", "game_title.ttf")
    private static let ownFont = "PixelType"
    /// Of those who have one to themselves (hosts.json), from the same places.
    private static var speech = speechFonts()
    private static func speechFonts() -> [String: String] {
        ["papyrus": register("GamePapyrus", "game_papyrus.ttf"), "sans": register("GameSans", "game_sans.ttf")].compactMapValues { $0 }
    }

    /// Papyrus writes large: two thirds of the size, still in whole device pixels.
    static func font(of speaker: String?) -> Font {
        guard let speaker, let name = speech[speaker] else { return font(.body) }
        return .custom(name, size: speaker == "papyrus" ? 16 : UITraitCollection.current.displayScale >= 3 ? 64.0 / 3 : 24, relativeTo: .body)
    }

    private static func register(_ name: String, _ file: String) -> String? {
        guard let url = Art.file(file) else { return nil }
        CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
        return UIFont(name: name, size: 12) == nil ? nil : name
    }

    /// After LookMaker.
    static func reload() {
        gameFont = register("GameMain", "game_main.ttf")
        speech = speechFonts()
    }

    static func font(_ style: Font.TextStyle) -> Font {
        // Whole device pixels per font pixel: the game's font has 16 to the em, the other two 12.
        let dense = UITraitCollection.current.displayScale >= 3
        if style == .largeTitle, let titleFont {
            return .custom(titleFont, size: dense ? 32 : 36, relativeTo: style)
        }
        let game = gameFont != nil
        let size: CGFloat
        switch style {
        case .largeTitle: size = game ? 48 : (dense ? 40 : 42)
        case .title, .title2: size = game ? 32 : (dense ? 28 : 30)
        case .footnote, .caption, .caption2: size = game ? 16 : (dense ? 16 : 18)
        default: size = game ? (dense ? 64.0 / 3 : 24) : (dense ? 20 : 24)
        }
        return .custom(gameFont ?? ownFont, size: size, relativeTo: style)
    }

    static func uiFont(_ size: CGFloat) -> UIFont {
        UIFont(name: gameFont ?? ownFont, size: size) ?? .monospacedSystemFont(ofSize: size, weight: .bold)
    }

    /// 1 = a heart pixel.
    static let heartRows = ["0110110", "1111111", "1111111", "1111111", "0111110", "0011100", "0001000"]

    static func heartPath(in rect: CGRect) -> CGPath {
        let path = CGMutablePath()
        let pixel = min(rect.width, rect.height) / CGFloat(heartRows.count)
        let origin = CGPoint(x: rect.midX - pixel * 3.5, y: rect.midY - pixel * 3.5)
        for (y, row) in heartRows.enumerated() {
            for (x, cell) in row.enumerated() where cell == "1" {
                path.addRect(CGRect(x: origin.x + CGFloat(x) * pixel, y: origin.y + CGFloat(y) * pixel,
                                    width: pixel, height: pixel))
            }
        }
        return path
    }
}

/// Pictures made from the user's game (by tools/game_art.py in Bundled/, by LookMaker on the device), else our own in the asset catalog
/// (App/Assets). An update file's come first. Everything is drawn in code when an image is missing.
enum Art {
    static var fromGame: Bool { file("game_dpad.png") != nil }
    static let isBundled = FileManager.default.fileExists(atPath: GameLibrary.bundledFolder.appendingPathComponent("game_dpad.png").path)
    private static var cache: [String: UIImage?] = [:]

    static func file(_ name: String) -> URL? {
        let url = (wallNames.contains(name) ? wallFolder
                   : isBundled ? GameLibrary.bundledFolder : LookMaker.folder).appendingPathComponent(name)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    static func reload() {
        cache = [:]
        drawn = [:]
    }

    private static func game(_ name: String) -> UIImage? {
        if let known = cache[name] { return known }
        let image = (PackStore.shared.file("\(name).png") ?? file("game_\(name).png")).flatMap { UIImage(contentsOfFile: $0.path) }
        cache[name] = image
        return image
    }

    /// `area`: a BSTitle, for the version in that area's colours. 0 = the ordinary one.
    static func image(_ name: String, area: Int = 0) -> UIImage? {
        (area > 0 ? game("\(name)_area\(area)") ?? tinted(name, area) : nil) ?? game(name) ?? UIImage(named: name)
    }

    // MARK: DELTARUNE's areas

    static let lookAreas = Int(BS_LOOK_HOMETOWN.rawValue)...Int(BS_LOOK_OPENING.rawValue)

    private static let wallFolder = URL.applicationSupportDirectory.appendingPathComponent("AreaWalls", isDirectory: true)
    private static let wallNames = Set(lookAreas.map { "game_wall_area\($0).png" })

    /// From the chapter that runs, once for each area. Without it the frame's colour is behind the controls.
    static func makeWall(area: Int) {
        let url = wallFolder.appendingPathComponent("game_wall_area\(area).png")
        guard !FileManager.default.fileExists(atPath: url.path) else { return }
        try? FileManager.default.createDirectory(at: wallFolder, withIntermediateDirectories: true)
        if bs_save_wall(Int32(area), url.path) { cache["wall_area\(area)"] = nil }
    }

    /// The grey version (New Home's) in an area's colours.
    private static func tinted(_ name: String, _ area: Int) -> UIImage? {
        guard area > 7, name != "wall" else { return nil }
        let key = "\(name)_area\(area)"
        if let known = drawn[key] { return known }
        let line = HandheldView.line(area), grey = HandheldView.line(6)
        let image = game("\(name)_area6").flatMap { edit($0) { pixels, _, _ in
            for i in stride(from: 0, to: pixels.count, by: 4) where pixels[i + 3] > 0 {
                if pixels[i + 3] == 255 {
                    guard abs(CGFloat(pixels[i]) - grey.0) < 8, abs(CGFloat(pixels[i + 1]) - grey.1) < 8 else { continue } // the heart
                    (pixels[i], pixels[i + 1], pixels[i + 2]) = (UInt8(line.0), UInt8(line.1), UInt8(line.2))
                } else { // the see-through inside
                    (pixels[i], pixels[i + 1], pixels[i + 2]) = (UInt8(line.0 / 14), UInt8(line.1 / 14), UInt8(line.2 / 14))
                }
            }
        } }
        drawn[key] = image
        return image
    }

    /// The heart with a crack through it.
    static func brokenHeart() -> UIImage? {
        if let known = drawn["broken"] { return known }
        let made = image(heart).flatMap { edit($0) { pixels, width, height in
            let unit = max(1, width / 8)
            for y in 0..<height {
                let left = width / 2 + (y / unit % 2 == 0 ? 0 : -unit)
                for x in left..<left + unit where x < width { for c in 0..<4 { pixels[(y * width + x) * 4 + c] = 0 } }
            }
        } }
        drawn["broken"] = made
        return made
    }

    /// The heart in a colour of the wardrobe; 0 = as it is.
    static func heart(in colour: Int32) -> UIImage? {
        guard colour > 0 else { return image(heart) }
        if let known = drawn["heart\(colour)"] { return known }
        let made = image(heart).flatMap { edit($0) { pixels, _, _ in
            for i in stride(from: 0, to: pixels.count, by: 4) where pixels[i + 3] > 128 {
                (pixels[i], pixels[i + 1], pixels[i + 2]) = (UInt8(colour >> 16 & 255), UInt8(colour >> 8 & 255), UInt8(colour & 255))
            }
        } }
        drawn["heart\(colour)"] = made
        return made
    }

    /// The pause button with two arrows instead of its bars.
    static func fast(area: Int) -> UIImage? {
        let key = "fast_area\(area)"
        if let known = drawn[key] { return known }
        let made = image(button("pause", pressed: false), area: area).flatMap { edit($0) { pixels, width, height in
            func at(_ x: Int, _ y: Int) -> Int { (y * width + x) * 4 }
            let middle = at(width / 2, height / 2), inside = Array(pixels[middle..<middle + 4])
            // The nearest bar gives the colour.
            guard let x = (0..<width / 2).reversed().first(where: { Array(pixels[at($0, height / 2)..<at($0, height / 2) + 4]) != inside }) else { return }
            let mark = Array(pixels[at(x, height / 2)..<at(x, height / 2) + 4])
            for y in height / 5..<height - height / 5 {
                for x in width / 5..<width - width / 5 { pixels.replaceSubrange(at(x, y)..<at(x, y) + 4, with: inside) }
            }
            let unit = max(1, width / 24), reach = 5 // art pixels stay chunky
            for arrow in 0..<2 {
                for row in -reach...reach {
                    for column in 0...(reach - abs(row)) {
                        let left = width / 2 + (arrow * (reach + 1) - reach - 1 + column) * unit, top = height / 2 + row * unit - unit / 2
                        for y in top..<top + unit { for x in left..<left + unit where x >= 0 && x < width && y >= 0 && y < height {
                            pixels.replaceSubrange(at(x, y)..<at(x, y) + 4, with: mark)
                        } }
                    }
                }
            }
        } } ?? UIImage(systemName: "forward.fill")
        drawn[key] = made
        return made
    }

    private static var drawn: [String: UIImage] = [:]

    /// RGBA, 8 bits each, colours multiplied by alpha.
    private static func edit(_ image: UIImage, _ change: (inout [UInt8], Int, Int) -> Void) -> UIImage? {
        guard let source = image.cgImage else { return nil }
        let (width, height) = (source.width, source.height)
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        func context(_ data: UnsafeMutableRawPointer?) -> CGContext? {
            CGContext(data: data, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        }
        pixels.withUnsafeMutableBytes { context($0.baseAddress)?.draw(source, in: CGRect(x: 0, y: 0, width: width, height: height)) }
        change(&pixels, width, height)
        let result = pixels.withUnsafeMutableBytes { context($0.baseAddress)?.makeImage() }
        return result.map { UIImage(cgImage: $0, scale: image.scale, orientation: .up) }
    }

    /// The largest square with whole device pixels for each of the art's, centred in `rect`.
    static func sharp(_ image: UIImage, in rect: CGRect) -> CGRect {
        let scale = UITraitCollection.current.displayScale, pixels = image.size.width * image.scale
        let side = max(1, floor(rect.width * scale / pixels)) * pixels / scale
        guard side <= rect.width else { return rect }
        return CGRect(x: ((rect.midX - side / 2) * scale).rounded() / scale,
                      y: ((rect.midY - side / 2) * scale).rounded() / scale, width: side, height: side)
    }

    static let heart = "cursor_heart"
    static let dpad = "dpad"
    static let stickRing = "stick_ring"
    static func stickKnob(pressed: Bool) -> String { "stick_knob" + (pressed ? "_pressed" : "") }
    /// Drawn over the d-pad, same size.
    static func dpadLit(_ direction: String) -> String { "dpad_lit_" + direction }
    /// "confirm", "cancel", "menu" or "pause".
    static func button(_ name: String, pressed: Bool) -> String { "button_" + name + (pressed ? "_pressed" : "") }
}

private struct HeartShape: Shape {
    func path(in rect: CGRect) -> Path { Path(Theme.heartPath(in: rect)) }
}

struct Heart: View {
    @AppStorage(Cosmetic.Kind.soul.key) private var soul = ""
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let value = Cosmetic.chosen(.soul).value, colour = Cosmetic.soulColour(value)
        Group {
            if value.isEmpty {
                picture(nil)
            } else if colour >= 0 {
                picture(Color(red: Double(colour >> 16 & 255) / 255, green: Double(colour >> 8 & 255) / 255, blue: Double(colour & 255) / 255))
            } else {
                TimelineView(.periodic(from: .now, by: reduceMotion ? 1 : 0.1)) { context in
                    picture(Color(hue: context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 3) / 3, saturation: 0.8, brightness: 1))
                }
            }
        }
        .frame(width: 16, height: 16)
        .accessibilityHidden(true)
    }

    @ViewBuilder private func picture(_ colour: Color?) -> some View {
        if let heart = BrokenHeart.isNow ? Art.brokenHeart() : Art.image(Art.heart) {
            Image(uiImage: heart).renderingMode(colour == nil ? .original : .template).interpolation(.none).resizable().scaledToFit().foregroundStyle(colour ?? .white)
        } else {
            HeartShape().fill(colour ?? Color(Theme.red))
        }
    }
}

// MARK: Focus (the heart), driven by touch, controller or keyboard

/// One per screen. The screen on top of the stack receives controller input; with none, the game does.
@MainActor
final class MenuFocus: ObservableObject {
    struct Item {
        var enabled: Bool
        var activate: () -> Void
        var adjust: ((Int) -> Void)?
    }

    @Published var current: UUID?
    /// Where the heart was seen last, on the whole screen.
    private(set) static var heart: CGPoint?
    var items: [UUID: Item] = [:]
    var frames: [UUID: CGRect] = [:]
    var back: (() -> Void)?
    var backFrame: CGRect?
    /// The heart is on the way back only because nothing else was there yet.
    private var waits = false

    private static var stack: [MenuFocus] = []

    func push() {
        Self.stack.removeAll { $0 === self }
        Self.stack.append(self)
        ControllerManager.shared.menuHandler = { command in
            MainActor.assumeIsolated { Self.stack.last?.handle(command) }
        }
    }

    func pop() {
        Self.stack.removeAll { $0 === self }
        if Self.stack.isEmpty { ControllerManager.shared.menuHandler = nil }
    }

    /// The game is running: no menu may be holding the controller.
    static func clearAll() {
        stack.removeAll()
        ControllerManager.shared.menuHandler = nil
    }

    func rememberHeart() {
        if let current, let frame = frames[current] { Self.heart = CGPoint(x: frame.minX + 8, y: frame.midY) }
    }

    /// Top to bottom, then left to right.
    private var order: [UUID] {
        frames.keys.filter { items[$0]?.enabled == true }.sorted {
            let a = frames[$0] ?? .zero, b = frames[$1] ?? .zero
            return abs(a.midY - b.midY) > 4 ? a.midY < b.midY : a.minX < b.minX
        }
    }

    /// Puts the heart on the first item if it is not on one.
    func settle() {
        let order = self.order
        if let current, order.contains(current), !waits { return }
        // Not on the way back, which is above everything else
        let first = order.first { frames[$0]?.minY ?? 0 > (backFrame?.midY ?? -.infinity) } ?? order.first
        guard current != first else { return }
        waits = back != nil && first == order.first // there may be more in a moment
        current = first
    }

    /// The nearest one in the next row; `order` is from there on.
    private func beside(_ id: UUID, in order: [UUID]) -> UUID? {
        guard let from = frames[id], let at = order.firstIndex(of: id) else { return nil }
        let after = order[(at + 1)...].filter { abs((frames[$0] ?? .zero).midY - from.midY) > 4 }
        guard let row = after.first.flatMap({ frames[$0]?.midY }) else { return nil }
        return after.filter { abs((frames[$0] ?? .zero).midY - row) <= 4 }.min { abs((frames[$0] ?? .zero).midX - from.midX) < abs((frames[$1] ?? .zero).midX - from.midX) }
    }

    private func handle(_ command: MenuCommand) {
        if command == .cancel {
            if back != nil { MenuMusic.shared.blip(BS_MENU_SELECT) }
            back?()
            return
        }
        settle()
        waits = false
        let order = self.order
        guard let current, let index = order.firstIndex(of: current), let item = items[current] else { return }
        defer {
            // Only the heart moving: activating and stepping make their own sound.
            if command != .confirm, self.current != current { MenuMusic.shared.blip(BS_MENU_MOVE) }
        }
        switch command {
        case .confirm: item.activate()
        case .up: self.current = beside(current, in: order.reversed()) ?? order[max(0, index - 1)]
        case .down: self.current = beside(current, in: order) ?? order[min(order.count - 1, index + 1)]
        case .left, .right:
            let step = command == .left ? -1 : 1
            if let adjust = item.adjust {
                adjust(step)
            } else {
                self.current = order[min(order.count - 1, max(0, index + step))]
            }
        case .cancel: break
        }
    }
}

/// Gives its content a place in the focus order and the heart when chosen.
struct MenuItem<Content: View>: View {
    @EnvironmentObject private var focus: MenuFocus
    @Environment(\.isEnabled) private var enabled
    @State private var id = UUID()
    private let above: Bool
    private let activate: () -> Void
    private let adjust: ((Int) -> Void)?
    private let content: (Bool) -> Content

    /// `above`: the heart is over it instead of beside it.
    init(above: Bool = false, activate: @escaping () -> Void, adjust: ((Int) -> Void)? = nil,
         @ViewBuilder content: @escaping (Bool) -> Content) {
        self.above = above
        self.activate = activate
        self.adjust = adjust
        self.content = content
    }

    var body: some View {
        let chosen = focus.current == id
        register()
        let layout = above ? AnyLayout(VStackLayout(spacing: 2)) : AnyLayout(HStackLayout(spacing: 8))
        return layout {
            Heart().opacity(chosen ? 1 : 0)
            content(chosen)
        }
        .id(id)
        .background(GeometryReader { proxy in
            Color.clear
                .onAppear {
                    register()
                    focus.frames[id] = proxy.frame(in: .global)
                    DispatchQueue.main.async { focus.settle() }
                }
                .onChange(of: proxy.frame(in: .global)) { _, frame in
                    focus.frames[id] = frame
                    if focus.current == id { focus.rememberHeart() }
                }
        })
        .simultaneousGesture(TapGesture().onEnded { focus.current = id })
        .onChange(of: focus.current) { focus.rememberHeart() }
        .onDisappear {
            focus.items[id] = nil
            focus.frames[id] = nil
        }
    }

    /// Not published, so safe to call while the body is evaluated; keeps the closures current.
    private func register() {
        focus.items[id] = MenuFocus.Item(enabled: enabled, activate: activate, adjust: adjust)
    }
}

// MARK: Components

/// A thick white frame on black.
struct PixelBox<Content: View>: View {
    var header: String? = nil
    var footer: String? = nil
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let header {
                Text(header).font(Theme.font(.headline)).accessibilityAddTraits(.isHeader)
                    .padding(.horizontal, 6).background(Color.black.opacity(0.6)) // over a scene
            }
            VStack(alignment: .leading, spacing: 8) { content }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(12)
                .background(Color.black)
                .overlay(Rectangle().strokeBorder(Color.white, lineWidth: 4))
            if let footer {
                Text(footer).font(Theme.font(.footnote)).foregroundStyle(Color(Theme.grey))
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(6).background(Color.black.opacity(0.6))
            }
        }
    }
}

/// A place behind a menu, darkened so that text stays readable.
enum MenuScene: String {
    case cave, snow, marsh, forge, ruins
    /// The marsh's picture, with petals the whole year.
    case garden

    /// Where a save is, among the pictures there are.
    static func of(_ place: String?) -> MenuScene? {
        switch place {
        case "Ruins", "New Home": return .ruins
        case "Snowdin", "Cold Place": return .snow
        case "Waterfall": return .marsh
        case "Hotland", "CORE", "True Lab": return .forge
        case "Garden", "Flower Castle": return .garden
        default: return nil
        }
    }

    /// The part of the game's picture that a tall phone puts in the middle, as a fraction of its width.
    var focus: CGFloat {
        guard Art.fromGame else { return 0.5 }
        switch self {
        case .cave: return 0.47
        case .snow: return 0.31
        case .marsh, .garden: return 0.49
        case .forge: return 0.44
        case .ruins: return 0.5
        }
    }
}

private struct SceneBackground: View {
    let page: MenuScene
    @AppStorage(Cosmetic.Kind.backdrop.key) private var backdrop = ""
    @AppStorage(AppSettings.calm) private var calm = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(scene: MenuScene) { page = scene }

    var body: some View {
        let chosen = Cosmetic.chosen(.backdrop).value
        ZStack {
            if chosen.hasPrefix("wall"), let area = Int(chosen.dropFirst(4)), let wall = Art.image("wall", area: area) {
                Image(uiImage: wall).interpolation(.none).resizable(resizingMode: .tile).overlay(Color.black.opacity(0.4)).accessibilityHidden(true)
            } else if chosen != "black" {
                picture(MenuScene(rawValue: chosen) ?? page)
            }
            if !reduceMotion, !calm, let season = page == .garden ? .blossom : Weather.today { Weather(season: season) }
        }
    }

    private func picture(_ scene: MenuScene) -> some View {
        GeometryReader { area in
            if let image = Art.image("scene_" + (scene == .garden ? .marsh : scene).rawValue) ?? Art.image("scene_cave") {
                let scale = max(area.size.width / image.size.width, area.size.height / image.size.height)
                let width = image.size.width * scale, height = image.size.height * scale
                let x = min(0, max(area.size.width - width, area.size.width / 2 - width * scene.focus))
                Image(uiImage: image).interpolation(.none).resizable()
                    .frame(width: width, height: height)
                    .offset(x: x, y: (area.size.height - height) / 2)
            }
        }
        .overlay(Color.black.opacity(Art.fromGame ? 0.5 : 0.15))
        .clipped()
        .accessibilityHidden(true)
    }
}

/// An orange-framed action, or with `boxed` false a plain list row. Yellow when chosen.
struct PixelButton: View {
    let title: String
    var detail: String? = nil
    var icon: String? = nil
    /// In its own colours, for rows of a list.
    var picture: UIImage? = nil
    var mark: String? = nil
    var boxed = true
    var selected = false
    var spoken: String? = nil
    /// A big window with the title in the logo-style lettering.
    var large = false
    /// The first one of a page.
    var roomy = false
    let action: () -> Void

    @Environment(\.isEnabled) private var enabled

    // Explicit: the memberwise initializer would be private because of the property above.
    init(title: String, detail: String? = nil, icon: String? = nil, picture: UIImage? = nil, mark: String? = nil, boxed: Bool = true, selected: Bool = false,
         spoken: String? = nil, large: Bool = false, roomy: Bool = false, action: @escaping () -> Void) {
        self.title = title
        self.detail = detail
        self.icon = icon
        self.picture = picture
        self.mark = mark
        self.boxed = boxed
        self.selected = selected
        self.spoken = spoken
        self.large = large
        self.roomy = roomy
        self.action = action
    }

    var body: some View {
        MenuItem(activate: press) { chosen in
            let colour = Color(chosen || selected ? Theme.yellow : (boxed ? Theme.orange : .white))
            Button(action: press) {
                HStack {
                    if let picture {
                        Image(uiImage: picture).interpolation(.none).resizable().scaledToFit().frame(width: 36, height: 36).accessibilityHidden(true)
                    } else if let icon, let image = Art.image(icon) {
                        Image(uiImage: image.withRenderingMode(.alwaysTemplate)).interpolation(.none).resizable()
                            .frame(width: iconSize(image), height: iconSize(image))
                            .frame(width: boxed ? nil : 36) // in line with pictures
                            .accessibilityHidden(true)
                    }
                    VStack(alignment: boxed ? .center : .leading, spacing: 2) {
                        Text(title)
                            .font(Theme.font(large ? .largeTitle : roomy ? .title2 : .body))
                            .lineLimit(large ? 1 : nil)
                            .minimumScaleFactor(large ? 0.5 : 1)
                        if let detail {
                            Text(detail).font(Theme.font(.footnote)).foregroundStyle(Color(roomy ? .white : Theme.grey)).multilineTextAlignment(boxed ? .center : .leading)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: boxed ? .center : .leading)
                    if let mark { Text(mark).font(Theme.font(.footnote)) }
                }
                .font(Theme.font(.body))
                .foregroundStyle(colour)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .frame(minHeight: large ? 140 : roomy ? 92 : 44)
                .overlay {
                    if boxed { Rectangle().strokeBorder(colour, lineWidth: 3) }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .opacity(enabled ? 1 : 0.45)
            .accessibilityLabel(spoken ?? [title, detail].compactMap { $0 }.joined(separator: ", "))
            .accessibilityAddTraits(selected ? .isSelected : [])
        }
    }
}

/// A small button with its picture over the words, two beside each other.
struct PixelTile: View {
    let title: String
    let icon: String
    var mark: String? = nil
    let action: () -> Void

    var body: some View {
        MenuItem(activate: press) { chosen in
            let colour = Color(chosen ? Theme.yellow : Theme.orange)
            Button(action: press) {
                VStack(spacing: 6) {
                    if let image = Art.image(icon) {
                        Image(uiImage: image.withRenderingMode(.alwaysTemplate)).interpolation(.none).resizable().frame(width: 24, height: 24).accessibilityHidden(true)
                    }
                    Text(title).font(Theme.font(.callout)).lineLimit(1).minimumScaleFactor(0.6)
                }
                .foregroundStyle(colour)
                .padding(.horizontal, 4)
                .frame(maxWidth: .infinity, minHeight: 68)
                .overlay(alignment: .topTrailing) {
                    if let mark { Text(mark).font(Theme.font(.footnote)).foregroundStyle(Color(Theme.yellow)).padding(6) }
                }
                .overlay { Rectangle().strokeBorder(colour, lineWidth: 3) }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel([title, mark].compactMap { $0 }.joined(separator: ", "))
        }
    }

    private func press() {
        MenuMusic.shared.blip(BS_MENU_SELECT)
        action()
    }
}

extension PixelButton {
    /// Two device pixels for each of the game's larger icons.
    fileprivate func iconSize(_ image: UIImage) -> CGFloat {
        image.size.width > 16 ? image.size.width * 2 / UITraitCollection.current.displayScale : 16
    }

    fileprivate func press() {
        MenuMusic.shared.blip(BS_MENU_SELECT)
        action()
    }
}

/// How far something is.
struct PixelBar: View {
    let part: Double

    var body: some View {
        GeometryReader { area in
            ZStack(alignment: .leading) {
                Rectangle().fill(Color(white: 0.25))
                Rectangle().fill(Color(Theme.yellow)).frame(width: area.size.width * min(1, max(0, part)))
            }
        }
        .frame(height: 8)
        .accessibilityHidden(true)
    }
}

struct PixelToggle: View {
    let title: String
    var note: String? = nil
    @Binding var isOn: Bool

    var body: some View {
        PixelButton(title: title, detail: note, mark: isOn ? "[ON]" : "[OFF]", boxed: false,
                    spoken: "\(title), \(isOn ? "on" : "off")" + (note.map { ". \($0)" } ?? "")) {
            isOn.toggle()
        }
    }
}

struct PixelSlider: View {
    let title: String
    @Binding var value: Double
    var range: ClosedRange<Double> = 0...1
    var step = 0.05
    /// How the value reads; a percentage unless given.
    var text: String? = nil

    private var shown: String { text ?? "\(Int((value * 100).rounded()))%" }

    private func set(_ new: Double) {
        let next = min(range.upperBound, max(range.lowerBound, (new / step).rounded() * step))
        guard abs(next - value) > step / 2 || (next != value && (next == range.lowerBound || next == range.upperBound))
        else { return }
        value = next
        MenuMusic.shared.blip(BS_MENU_MOVE)
    }

    private func set(at x: CGFloat, width: CGFloat) {
        set(range.lowerBound + Double(x / max(1, width)) * (range.upperBound - range.lowerBound))
    }

    var body: some View {
        MenuItem(activate: {}, adjust: { set(value + Double($0) * step) }) { chosen in
            VStack(alignment: .leading, spacing: 2) {
                HStack {
                    Text(title)
                    Spacer()
                    Text(shown)
                }
                .font(Theme.font(.body))
                .foregroundStyle(Color(chosen ? Theme.yellow : .white))
                GeometryReader { proxy in
                    let part = (value - range.lowerBound) / (range.upperBound - range.lowerBound)
                    ZStack(alignment: .leading) {
                        Rectangle().fill(Color(white: 0.25)).frame(height: 12)
                        Rectangle().fill(Color(chosen ? Theme.yellow : Theme.orange))
                            .frame(width: proxy.size.width * part, height: 12)
                    }
                    .frame(maxHeight: .infinity)
                    .contentShape(Rectangle())
                    // A minimum distance leaves vertical swipes to the scroll view.
                    .gesture(DragGesture(minimumDistance: 8).onChanged { drag in
                        set(at: drag.location.x, width: proxy.size.width)
                    })
                    .onTapGesture { point in set(at: point.x, width: proxy.size.width) }
                }
                .frame(height: 44)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(shown)
        .accessibilityAdjustableAction { direction in
            set(value + (direction == .increment ? step : -step))
        }
    }
}

/// One choice out of a few, stepped through with the arrows.
struct PixelPicker: View {
    let title: String
    @Binding var selection: Int
    let options: [(value: Int, name: String)]

    private func step(_ by: Int) {
        guard !options.isEmpty else { return }
        let index = options.firstIndex { $0.value == selection } ?? 0
        let next = options[(index + by + options.count) % options.count].value
        guard next != selection else { return }
        selection = next
        MenuMusic.shared.blip(BS_MENU_MOVE)
    }

    private var name: String { options.first { $0.value == selection }?.name ?? "" }

    var body: some View {
        MenuItem(activate: { step(1) }, adjust: step) { chosen in
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(Theme.font(.body))
                HStack {
                    arrow("<", -1)
                    Text(name).font(Theme.font(.body)).frame(maxWidth: .infinity)
                        .multilineTextAlignment(.center)
                    arrow(">", 1)
                }
            }
            .foregroundStyle(Color(chosen ? Theme.yellow : .white))
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(name)
        .accessibilityAdjustableAction { direction in step(direction == .increment ? 1 : -1) }
    }

    private func arrow(_ symbol: String, _ by: Int) -> some View {
        Button { step(by) } label: {
            Text(symbol).font(Theme.font(.title2)).frame(minWidth: 44, minHeight: 44)
                .overlay(Rectangle().strokeBorder(Color(Theme.orange), lineWidth: 3))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// A black screen with a title, a way back and its own heart.
struct PixelScreen<Content: View>: View {
    let title: String
    private let backTitle: String
    private let back: (() -> Void)?
    private let background: Color
    private let scene: MenuScene?
    private let content: Content

    @StateObject private var focus = MenuFocus()
    @State private var taps = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    // Explicit, as above.
    init(title: String, backTitle: String = "Back", back: (() -> Void)? = nil, background: Color = .black,
         scene: MenuScene? = nil, @ViewBuilder content: () -> Content) {
        self.title = title
        self.backTitle = backTitle
        self.back = back
        self.background = background
        self.scene = scene
        self.content = content()
    }

    var body: some View {
        ScrollViewReader { proxy in
            GeometryReader { area in
                ScrollView {
                    VStack(spacing: 16) {
                        Text(title)
                            .font(Theme.font(.largeTitle))
                            .lineLimit(1)
                            .minimumScaleFactor(0.5)
                            .shadow(color: .black, radius: 0, x: 3, y: 3)
                            .accessibilityAddTraits(.isHeader)
                            .onTapGesture {
                                taps += 1
                                MenuMusic.shared.blip(BS_MENU_MOVE)
                                if taps == 10 { AwardCenter.shared.findSecret("ut_tapper") }
                            }
                        if let back { PixelButton(title: backTitle, action: back).background(Color.black.opacity(0.6)).background(GeometryReader { place in
                            Color.clear.onAppear { focus.backFrame = place.frame(in: .global) }.onChange(of: place.frame(in: .global)) { _, now in focus.backFrame = now }
                        }) }
                        content
                    }
                    .frame(maxWidth: 420)
                    .padding(20)
                    .frame(maxWidth: .infinity, minHeight: area.size.height)
                }
            }
            .onChange(of: focus.current) { _, id in
                guard let id else { return }
                withAnimation(reduceMotion ? nil : .easeOut(duration: 0.15)) { proxy.scrollTo(id) }
            }
        }
        .foregroundStyle(.white)
        .background {
            ZStack {
                background
                if let scene { SceneBackground(scene: scene) }
            }
            .ignoresSafeArea()
        }
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
        .environmentObject(focus)
        .onAppear {
            focus.back = back
            focus.push()
        }
        .onDisappear { focus.pop() }
    }
}

// MARK: Dialog

struct DialogChoice {
    let title: String
    let action: () -> Void
    init(_ title: String, action: @escaping () -> Void = {}) {
        self.title = title
        self.action = action
    }
}

private struct PixelDialog: ViewModifier {
    @Binding var isPresented: Bool
    let message: String
    /// The last one is also what the cancel button does.
    let choices: [DialogChoice]

    func body(content: Content) -> some View {
        content
            .accessibilityHidden(isPresented)
            .overlay {
                if isPresented {
                    PixelScreen(title: "", background: Color.black.opacity(0.85)) {
                        PixelBox {
                            Text(message).font(Theme.font(.body))
                            ForEach(choices.indices, id: \.self) { index in
                                PixelButton(title: choices[index].title) { choose(choices[index]) }
                            }
                        }
                    }
                    .background(CancelHandler { if let last = choices.last { choose(last) } })
                    .accessibilityAddTraits(.isModal)
                }
            }
    }

    private func choose(_ choice: DialogChoice) {
        isPresented = false
        choice.action()
    }
}

/// Lets a dialog answer the controller's cancel button without showing a Back button.
private struct CancelHandler: View {
    let action: () -> Void
    var body: some View {
        Color.clear.onAppear { MenuFocus.overrideBack(action) }
    }
}

extension MenuFocus {
    /// For the screen on top, once it has appeared.
    static func overrideBack(_ action: @escaping () -> Void) {
        DispatchQueue.main.async { stack.last?.back = action }
    }
}

extension View {
    func pixelDialog(isPresented: Binding<Bool>, message: String, choices: [DialogChoice]) -> some View {
        modifier(PixelDialog(isPresented: isPresented, message: message, choices: choices))
    }
}

/// Our own lines, typed out one letter at a time in a dialogue box.
struct Typewriter: View {
    let line: String
    /// Whose sound, font and colour the letters have; without one they are the menus' own.
    var speaker: Host.Guest?
    /// A whole sentence of theirs, in place of the letters' sound.
    var clip: String?
    /// Whoever speaks: the pictures take turns while there are letters coming.
    var face: [UIImage] = []
    var talk: Talk?

    var body: some View { Typing(line: line, speaker: speaker, clip: clip, face: face, talk: talk).id(line) } // another line starts anew
}

/// Whether letters are still coming. The first tap shows the rest of them, the next one goes on.
@MainActor
final class Talk {
    fileprivate var isTyping = false, hurried = false

    /// False = there was nothing left to show.
    func hurry() -> Bool {
        guard isTyping else { return false }
        hurried = true
        return true
    }
}

private struct Typing: View {
    let talk: Talk?
    let line: String
    let speaker: Host.Guest?
    let clip: String?
    let face: [UIImage]
    @State private var shown = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.displayScale) private var scale

    // Explicit: the memberwise initializer would be private because of the properties above.
    init(line: String, speaker: Host.Guest?, clip: String?, face: [UIImage], talk: Talk?) {
        self.talk = talk
        self.clip = clip
        self.line = line
        self.face = face
        self.speaker = speaker
    }

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            if let first = face.first {
                // Whole pixels of the screen for each of the picture
                let unit = max(1, (72 * scale / first.size.width).rounded(.down)), side = first.size.width * unit / scale
                Image(uiImage: shown < line.count ? face[shown / 3 % face.count] : first).interpolation(.none).resizable().frame(width: side, height: side)
                    .frame(width: 72).accessibilityHidden(true)
            }
            words
        }
    }

    private var words: some View {
        // The hidden full line keeps the box from growing while it types.
        Text(line).hidden().overlay(alignment: .topLeading) { Text(String(line.prefix(shown))) }
            .font(Theme.font(of: speaker?.font))
            .foregroundStyle(speaker?.tint ?? .white)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(line)
            .task {
                if let clip { MenuMusic.shared.speak(clip, loud: true) }
                if reduceMotion { shown = line.count }
                talk?.isTyping = shown < line.count
                talk?.hurried = false
                let letters = Array(line)
                while shown < letters.count {
                    // A breath after a sentence, a short one after a comma
                    let last = shown > 0 ? letters[shown - 1] : " ", ends = [" ", "\n"].contains(letters[shown])
                    try? await Task.sleep(nanoseconds: ends && ".?!".contains(last) ? 260_000_000 : ends && last == "," ? 140_000_000 : 45_000_000)
                    if Task.isCancelled { return }
                    if talk?.hurried == true { shown = letters.count; break }
                    shown += 1
                    if clip == nil, shown % 2 == 1, letters[shown - 1].isLetter { MenuMusic.shared.speak(speaker?.voice ?? "0 SND_TXT1") }
                }
                talk?.isTyping = false
            }
    }
}

/// Somebody from the player's games at the top of a page, with a word for whoever taps them. From App/Assets/hosts.json.
struct Host: View {
    struct Guest: Decodable {
        let voice: String
        /// "papyrus" or "sans", for whom the games have a font, and "#RRGGBB" for whom they have a colour.
        var font: String?
        var colour: String?
        var tint: Color? {
            colour.flatMap { Int($0.dropFirst(), radix: 16) }.map { Color(red: Double($0 >> 16) / 255, green: Double($0 >> 8 & 255) / 255, blue: Double($0 & 255) / 255) }
        }
        /// One for each line: chapter, sprite and its one or two frames.
        let faces: [String]
        let lines: [String]
        /// After a choice on the page.
        var react: [String]?
        /// One for each of `lines` and `react`: "chapter sound", or "" for none.
        var clips: [String]?
        var reactClips: [String]?
        /// For `react`, else those of `lines`.
        var reactFaces: [String]?
        /// While they are the one that is visited in the garden.
        var song: String?
        /// How they stand in the garden, and what is behind them all.
        var stand: [String]?
        var scenery: [String]?

        var pictures: [String] { [faces, reactFaces ?? [], stand ?? [], scenery ?? []].flatMap { $0 } }

        func clip(for line: String) -> String? {
            for (lines, clips) in [(self.lines, clips), (react ?? [], reactClips)] {
                if let clips, let at = lines.firstIndex(of: line), at < clips.count, !clips[at].isEmpty { return clips[at] }
            }
            return nil
        }
    }

    static let all: [String: Guest] = Bundle.main.url(forResource: "hosts", withExtension: "json")
        .flatMap { try? Data(contentsOf: $0) }.flatMap { try? JSONDecoder().decode([String: Guest].self, from: $0) } ?? [:]

    /// The pictures they need, for Pictures.
    static var faces: [(name: String, sprite: String)] { Set(all.values.flatMap(\.pictures)).sorted().flatMap(frames) }

    static func frames(_ face: String) -> [(name: String, sprite: String)] {
        let parts = face.split(separator: " ")
        return parts.dropFirst(2).map { ("talk_\(parts[1].lowercased())_\($0)", "\(parts[0]) \(parts[1]) \($0)") }
    }

    /// A line of a conversation in the garden (duets.json).
    struct Said: Decodable {
        let who: String
        let text: String
        let face: String
    }

    static let duets: [[Said]] = Bundle.main.url(forResource: "duets", withExtension: "json")
        .flatMap { try? Data(contentsOf: $0) }.flatMap { try? JSONDecoder().decode([[Said]].self, from: $0) } ?? []

    private let guest: Guest?
    /// In the garden: who stands there. Two of them talk to each other now and then.
    private let flower: String?
    private let speaks: (String) -> Void
    @State private var duet: ArraySlice<Said> = []
    /// What the player chose: a change makes them react.
    private let choice: String
    @State private var line = ""
    @State private var talk = Talk()
    private let page: String
    @ObservedObject private var pictures = Pictures.shared

    init(_ page: String, choice: String = "", speaks: @escaping (String) -> Void = { _ in }) {
        guest = Self.all[page]
        flower = page.hasPrefix("garden.") ? String(page.dropFirst(7)) : nil
        self.speaks = speaks
        self.choice = choice
        self.page = page
    }

    var body: some View {
        if let guest, case let face = self.face(guest), !face.isEmpty {
            MenuItem(activate: { tapped(guest) }) { _ in
                PixelBox {
                    Typewriter(line: line, speaker: duet.first.flatMap { Self.all["garden." + $0.who] } ?? guest, clip: guest.clip(for: line), face: face, talk: talk)
                }
                .contentShape(Rectangle())
                .onTapGesture { tapped(guest) }
            }
            .onAppear { if line.isEmpty { line = mood ?? guest.lines.randomElement() ?? "" } }
            .onChange(of: choice) {
                if let mood { line = mood } else { next(guest.react ?? guest.lines) }
            }
        }
    }

    /// A word about what the player did, before the ordinary ones.
    private var mood: String? {
        Life.say(page, game: page.hasSuffix(".deltarune") || flower != nil ? .deltarune : ["wardrobe", "settings"].contains(page) ? Game.last : .undertale)
    }

    private func tapped(_ guest: Guest) { if !talk.hurry() { next(guest.lines) } }

    private func face(_ guest: Guest) -> [UIImage] {
        if let said = duet.first { return Self.frames(said.face).compactMap { Pictures.image($0.name) } }
        var face = guest.faces[min(guest.lines.firstIndex(of: line) ?? 0, guest.faces.count - 1)]
        if let own = guest.reactFaces, let at = guest.react?.firstIndex(of: line), at < own.count { face = own[at] }
        return Self.frames(face).compactMap { Pictures.image($0.name) }
    }

    private func next(_ lines: [String]) {
        if let flower {
            let own = duet.isEmpty ? Self.duets.filter { $0.contains { $0.who == flower } } : []
            duet = duet.isEmpty ? (Int.random(in: 0..<4) == 0 ? own.randomElement()?[...] ?? [] : []) : duet.dropFirst()
            speaks(duet.first?.who ?? flower)
            if let said = duet.first { line = said.text; return }
        }
        line = lines.filter { $0 != line }.randomElement() ?? line
    }
}
