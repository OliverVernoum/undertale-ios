import UIKit

/// Behind the picture and the controls in portrait: a wall from the area the player is in, and a frame.
final class HandheldView: UIView {
    /// A BSTitle, 1...7, or a BSLookArea.
    var area = 1 { didSet { if area != oldValue { setNeedsDisplay() } } }
    /// The game picture, in this view's coordinates.
    var picture = CGRect.zero { didSet { if picture != oldValue { setNeedsDisplay() } } }

    // The same as "line" in tools/game_art.py, which colours the buttons.
    private static let lines: [(CGFloat, CGFloat, CGFloat)] = [
        (150, 92, 156), (104, 130, 178), (88, 98, 190), (188, 84, 46), (58, 132, 206), (146, 146, 150), (74, 136, 124),
        // DELTARUNE, as BSLookArea in bs_bridge.h
        (224, 164, 60), (108, 108, 188), (72, 112, 222), (200, 44, 104), (142, 142, 196), (52, 204, 140), (52, 148, 216), (212, 56, 100),
        (206, 62, 74), (222, 92, 142), (170, 116, 66), (92, 116, 230), (136, 96, 206), (58, 88, 206), (186, 86, 196), (142, 92, 168), (204, 78, 60), (168, 160, 214),
    ]
    static func line(_ area: Int) -> (CGFloat, CGFloat, CGFloat) {
        let area = min(max(area, 1), lines.count)
        return PackStore.lists?.areas?[String(area)].map { (CGFloat($0[0]), CGFloat($0[1]), CGFloat($0[2])) } ?? lines[area - 1]
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        contentMode = .redraw
        isUserInteractionEnabled = false
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func draw(_ rect: CGRect) {
        guard let context = UIGraphicsGetCurrentContext() else { return }
        let line = Self.line(area)
        let colour = UIColor(red: line.0 / 255, green: line.1 / 255, blue: line.2 / 255, alpha: 1)
        colour.setFill()
        UIRectFill(bounds)
        if let wall = Art.image("wall", area: area) {
            context.interpolationQuality = .none
            let size = CGSize(width: wall.size.width * 2, height: wall.size.height * 2)
            for y in stride(from: 0, to: bounds.height, by: size.height) {
                for x in stride(from: 0, to: bounds.width, by: size.width) {
                    wall.draw(in: CGRect(origin: CGPoint(x: x, y: y), size: size))
                }
            }
        } else {
            UIColor(white: 0, alpha: 0.72).setFill()
            UIRectFillUsingBlendMode(bounds, .normal)
        }
        // Darker towards the bottom, in steps.
        for step in 0..<8 {
            UIColor(white: 0, alpha: CGFloat(step) * 0.05).setFill()
            UIRectFillUsingBlendMode(CGRect(x: 0, y: (bounds.height * CGFloat(step) / 8).rounded(), width: bounds.width,
                                            height: (bounds.height / 8).rounded(.up)), .normal)
        }
        colour.setFill()
        UIRectFill(picture.insetBy(dx: -6, dy: -6))
        UIColor.black.setFill()
        UIRectFill(picture.insetBy(dx: -2, dy: -2))
    }
}
