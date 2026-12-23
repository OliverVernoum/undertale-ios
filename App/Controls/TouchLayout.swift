import CoreGraphics

/// Default positions of the touch controls. Pure, so it can be checked away from a device.
/// At any size setting the default controls stay clear of each other and of the game picture:
/// they are shrunk until that holds. Below the minimum touch sizes, covering the picture wins.
enum TouchLayout {
    struct Spot {
        var center: CGPoint
        var diameter: CGFloat
    }

    struct Layout {
        var dpad, confirm, cancel, menu: Spot
        var buttons: [Spot] { [confirm, cancel, menu] }
    }

    static let minPad: CGFloat = 96
    static let minButton: CGFloat = 44

    /// Handheld look: C and pause are this much smaller than Z and X, but never under `minButton`.
    static let small: CGFloat = 0.75
    static func button(isPad: Bool, handheld: Bool) -> CGFloat { handheld ? (isPad ? 112 : 84) : (isPad ? 90 : 68) }

    static func defaults(bounds: CGSize, safe: CGRect, isPad: Bool, size: CGFloat, picture: CGRect,
                         handheld: Bool = false) -> Layout {
        let narrow = bounds.width > bounds.height ? 1 : min(1, safe.width / 360) // Slide Over and other narrow windows
        let pad: CGFloat = (isPad ? 200 : 150) * narrow
        let button: CGFloat = Self.button(isPad: isPad, handheld: handheld) * narrow
        let padFloor = min(size, minPad / pad)
        let buttonFloor = min(size, minButton / button)
        var padScale = size
        var buttonScale = size
        while true {
            let layout = handheld
                ? placeHandheld(safe: safe, below: picture.maxY, pad: pad * padScale, button: button * buttonScale)
                : place(bounds: bounds, safe: safe, pad: pad * padScale, button: button * buttonScale)
            let crossed = layout.buttons.contains { overlap($0, layout.dpad) }
                || overlap(layout.confirm, layout.cancel) || overlap(layout.confirm, layout.menu)
                || overlap(layout.cancel, layout.menu)
                || (handheld && [pause(menu: layout.menu, in: safe), fast(menu: layout.menu, in: safe)].contains { overlap($0, layout.dpad) })
                || (handheld && overlap(pause(menu: layout.menu, in: safe), fast(menu: layout.menu, in: safe)))
            let shrinkPad = padScale > padFloor && (crossed || overlap(layout.dpad, picture))
            let shrinkButtons = buttonScale > buttonFloor
                && (crossed || layout.buttons.contains { overlap($0, picture) })
            guard shrinkPad || shrinkButtons else { return layout }
            if shrinkPad { padScale = max(padFloor, padScale - 0.02) }
            if shrinkButtons { buttonScale = max(buttonFloor, buttonScale - 0.02) }
        }
    }

    private static func place(bounds: CGSize, safe: CGRect, pad: CGFloat, button: CGFloat) -> Layout {
        func spot(_ x: CGFloat, _ y: CGFloat, _ d: CGFloat) -> Spot {
            let diameter = min(d, safe.width, safe.height)
            return Spot(center: clamp(CGPoint(x: x, y: y), radius: diameter / 2, in: safe), diameter: diameter)
        }
        if bounds.width > bounds.height {
            let z = CGPoint(x: safe.maxX - 6 - button / 2, y: safe.maxY - 6 - button * 1.5)
            return Layout(dpad: spot(safe.minX + 6 + pad / 2, safe.maxY - 16 - pad / 2, pad),
                          confirm: spot(z.x, z.y, button),
                          cancel: spot(z.x - button * 0.7, z.y + button * 0.95, button),
                          menu: spot(z.x, z.y - button * 1.3, button))
        }
        let y = safe.maxY - 16 - safe.height * 0.06 - pad / 2
        let right = safe.maxX - 16 - button / 2
        return Layout(dpad: spot(safe.minX + 16 + pad / 2, y, pad),
                      confirm: spot(right, y - button * 0.4, button),
                      cancel: spot(right - button - 6, y + button * 0.5, button),
                      menu: spot(right, y - button * 1.6, button))
    }

    /// D-pad left, Z and X slanted right, C and the pause button in a row at the bottom.
    private static func placeHandheld(safe: CGRect, below top: CGFloat, pad: CGFloat, button: CGFloat) -> Layout {
        let small = max(minButton, button * Self.small)
        let row = safe.maxY - 4 - small / 2
        let middle = (top + row - small / 2) / 2
        func spot(_ x: CGFloat, _ y: CGFloat, _ d: CGFloat) -> Spot {
            Spot(center: clamp(CGPoint(x: x, y: y), radius: d / 2, in: safe), diameter: d)
        }
        let right = safe.maxX - 14 - button / 2
        return Layout(dpad: spot(safe.minX + 18 + pad / 2, middle, pad),
                      confirm: spot(right, middle - button * 0.37, button),
                      cancel: spot(right - button, middle + button * 0.37, button),
                      menu: spot(safe.midX + small * 0.75, row, small))
    }

    /// Mirrors the menu button.
    static func pause(menu: Spot, in safe: CGRect) -> Spot {
        Spot(center: CGPoint(x: 2 * safe.midX - menu.center.x, y: menu.center.y), diameter: menu.diameter)
    }

    /// Fast-forward, left of the pause button and a little smaller.
    static func fast(menu: Spot, in safe: CGRect) -> Spot {
        let pause = Self.pause(menu: menu, in: safe), diameter = max(minButton, menu.diameter * 0.8)
        let x = max(safe.minX + 4 + diameter / 2, pause.center.x - menu.diameter * 1.3)
        return Spot(center: CGPoint(x: x, y: pause.center.y), diameter: diameter)
    }

    /// The handheld look on every screen and size setting: inside the safe area, off the picture, nothing touching.
    static func selfCheck() -> Bool {
        let phones = [(320, 548), (375, 647), (393, 759), (440, 862)].map { ($0, false) }
        let pads = [(744, 1089), (1024, 1322)].map { ($0, true) }
        return (phones + pads).allSatisfy { screen, isPad in
            [0.6, 1, 1.5].allSatisfy { (size: CGFloat) in
                let safe = CGRect(x: 0, y: 20, width: screen.0, height: screen.1)
                let picture = GameViewController.handheldPicture(safe: safe, scale: 2, integer: false, isPad: isPad, size: size)
                let layout = defaults(bounds: safe.size, safe: safe, isPad: isPad, size: size, picture: picture, handheld: true)
                let spots = [layout.dpad] + layout.buttons + [pause(menu: layout.menu, in: safe), fast(menu: layout.menu, in: safe)]
                return picture.width > 0 && spots.indices.allSatisfy { i in
                    let box = CGRect(x: spots[i].center.x - spots[i].diameter / 2, y: spots[i].center.y - spots[i].diameter / 2,
                                     width: spots[i].diameter, height: spots[i].diameter)
                    return safe.insetBy(dx: -0.5, dy: -0.5).contains(box) && !overlap(spots[i], picture)
                        && spots[(i + 1)...].allSatisfy { !overlap(spots[i], $0) }
                }
            }
        }
    }

    static func clamp(_ point: CGPoint, radius: CGFloat, in rect: CGRect) -> CGPoint {
        CGPoint(x: min(max(point.x, rect.minX + radius), rect.maxX - radius),
                y: min(max(point.y, rect.minY + radius), rect.maxY - radius))
    }

    static func overlap(_ a: Spot, _ b: Spot) -> Bool {
        hypot(a.center.x - b.center.x, a.center.y - b.center.y) < (a.diameter + b.diameter) / 2
    }

    static func overlap(_ a: Spot, _ rect: CGRect) -> Bool {
        guard !rect.isEmpty else { return false }
        let x = min(max(a.center.x, rect.minX), rect.maxX)
        let y = min(max(a.center.y, rect.minY), rect.maxY)
        return hypot(a.center.x - x, a.center.y - y) < a.diameter / 2
    }
}
