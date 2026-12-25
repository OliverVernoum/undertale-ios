import Foundation
import CoreGraphics

struct ControlsSettings: Codable, Equatable {
    var touchEnabled = true
    var opacity = 0.5
    var size = 1.0
    var hideWithController = true
    var haptics = true
    /// Hits given and taken in the game.
    var hitHaptics = true
    var fastButton = true
    var fastSpeed = 3
    var fastMusic = true
    /// Taps and swipes on the game's picture.
    var touchMenus = true
    var style = Style.joystick
    /// The handheld look in portrait: 0 follows the area, 1... = that area (a BSTitle), -1 = off.
    var portraitLook = 0
    static let portraitLooks: [(value: Int, name: String)] = [
        (0, "Follow the area"), (1, "Ruins"), (2, "Snowdin"), (3, "Waterfall"), (4, "Hotland"), (5, "CORE"),
        (6, "New Home"), (7, "True Lab"), (-1, "Off"),
    ]

    enum Style: Int, Codable { case dpad, joystick, floatingJoystick }

    static let opacityRange: ClosedRange<Double> = 0.1...1.0
    static let sizeRange: ClosedRange<Double> = 0.6...1.5
    static let scaleRange: ClosedRange<Double> = 0.5...2.0
    static let didChange = Notification.Name("ControlsSettings.didChange")

    private static let settingsKey = "controls.settings"
    private static let layoutsKey = "controls.layouts"

    init() {}

    // Field by field, so one bad or missing value does not discard the rest.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        touchEnabled = (try? c.decode(Bool.self, forKey: .touchEnabled)) ?? true
        opacity = ((try? c.decode(Double.self, forKey: .opacity)) ?? 0.5).clamped(to: Self.opacityRange)
        size = ((try? c.decode(Double.self, forKey: .size)) ?? 1.0).clamped(to: Self.sizeRange)
        hideWithController = (try? c.decode(Bool.self, forKey: .hideWithController)) ?? true
        haptics = (try? c.decode(Bool.self, forKey: .haptics)) ?? true
        hitHaptics = (try? c.decode(Bool.self, forKey: .hitHaptics)) ?? true
        fastButton = (try? c.decode(Bool.self, forKey: .fastButton)) ?? true
        fastSpeed = ((try? c.decode(Int.self, forKey: .fastSpeed)) ?? 3).clamped(to: 2...4)
        fastMusic = (try? c.decode(Bool.self, forKey: .fastMusic)) ?? true
        touchMenus = (try? c.decode(Bool.self, forKey: .touchMenus)) ?? true
        style = (try? c.decode(Style.self, forKey: .style)) ?? .joystick
        portraitLook = ((try? c.decode(Int.self, forKey: .portraitLook)) ?? 0).clamped(to: -1...7)
    }

    static func load(from defaults: UserDefaults = .standard) -> ControlsSettings {
        guard let data = defaults.data(forKey: settingsKey),
              let value = try? JSONDecoder().decode(ControlsSettings.self, from: data) else {
            return ControlsSettings()
        }
        return value
    }

    func save(to defaults: UserDefaults = .standard) {
        guard let data = try? JSONEncoder().encode(self) else { return }
        defaults.set(data, forKey: Self.settingsKey)
        NotificationCenter.default.post(name: Self.didChange, object: nil)
    }

    // MARK: Layouts (stored apart so the settings screen can never overwrite them with a stale copy)

    /// Center as a fraction of the safe area, plus a per-control size factor.
    struct Placement: Codable, Equatable {
        var x: Double
        var y: Double
        var scale: Double
    }

    /// [orientation-idiom: [control: placement]]
    typealias Layouts = [String: [String: Placement]]

    static func loadLayouts(from defaults: UserDefaults = .standard) -> Layouts {
        guard let data = defaults.data(forKey: layoutsKey),
              let value = try? JSONDecoder().decode(Layouts.self, from: data) else { return [:] }
        return value.mapValues { controls in
            controls.mapValues { p in
                Placement(x: p.x.clamped(to: 0...1), y: p.y.clamped(to: 0...1),
                          scale: p.scale.clamped(to: scaleRange))
            }
        }
    }

    static func saveLayouts(_ layouts: Layouts, to defaults: UserDefaults = .standard) {
        guard let data = try? JSONEncoder().encode(layouts) else { return }
        defaults.set(data, forKey: layoutsKey)
    }

    static func resetLayouts(in defaults: UserDefaults = .standard) {
        defaults.removeObject(forKey: layoutsKey)
        NotificationCenter.default.post(name: didChange, object: nil)
    }
}

extension Comparable {
    func clamped(to range: ClosedRange<Self>) -> Self {
        min(max(self, range.lowerBound), range.upperBound)
    }
}
