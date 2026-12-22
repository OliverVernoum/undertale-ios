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

    static func defaults(bounds: CGSize, safe: CGRect, isPad: Bool, size: CGFloat, picture: CGRect) -> Layout {
        let narrow = bounds.width > bounds.height ? 1 : min(1, safe.width / 360) // Slide Over and other narrow windows
        let pad: CGFloat = (isPad ? 200 : 150) * narrow
        let button: CGFloat = (isPad ? 90 : 68) * narrow
        let padFloor = min(size, minPad / pad)
        let buttonFloor = min(size, minButton / button)
        var padScale = size
        var buttonScale = size
        while true {
            let layout = place(bounds: bounds, safe: safe, pad: pad * padScale, button: button * buttonScale)
            let crossed = layout.buttons.contains { overlap($0, layout.dpad) }
                || overlap(layout.confirm, layout.cancel) || overlap(layout.confirm, layout.menu)
                || overlap(layout.cancel, layout.menu)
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
