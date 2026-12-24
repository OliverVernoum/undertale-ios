import SwiftUI

/// A picture of the game, to keep or to share.
struct PhotoView: View {
    let picture: UIImage
    /// 0...255, of the area the player is in.
    let line: (CGFloat, CGFloat, CGFloat)
    let done: () -> Void
    @AppStorage("photo.frame") private var frame = 0
    @State private var file: URL?

    // Explicit: the memberwise initializer would be private because of the properties above.
    init(picture: UIImage, line: (CGFloat, CGFloat, CGFloat), done: @escaping () -> Void) {
        self.picture = picture
        self.line = line
        self.done = done
    }

    var body: some View {
        let framed = Self.framed(picture, frame, line)
        PixelScreen(title: "PHOTO", backTitle: "Done", back: done) {
            Image(uiImage: framed).interpolation(.none).resizable().scaledToFit().accessibilityLabel("The photo")
            PixelBox {
                PixelPicker(title: "Frame", selection: $frame, options: [(value: 0, name: "None"), (value: 1, name: "White box"), (value: 2, name: "The area's colour")])
                if let file {
                    // A system share button: reached by touch, not by controller.
                    ShareLink(item: file) {
                        Text("Share or save").font(Theme.font(.body)).foregroundStyle(Color(Theme.orange)).frame(maxWidth: .infinity, minHeight: 44)
                            .overlay(Rectangle().strokeBorder(Color(Theme.orange), lineWidth: 3))
                    }
                    .padding(.leading, 24)
                }
            }
        }
        .onAppear(perform: write)
        .onChange(of: frame) { write() }
    }

    private func write() {
        let target = FileManager.default.temporaryDirectory.appendingPathComponent("Photo.png")
        file = (try? Self.framed(picture, frame, line).pngData()?.write(to: target)) != nil ? target : nil
    }

    static func framed(_ picture: UIImage, _ style: Int, _ line: (CGFloat, CGFloat, CGFloat)) -> UIImage {
        guard style != 0, let image = picture.cgImage else { return picture }
        let size = CGSize(width: image.width, height: image.height), unit = max(1, (size.width / 160).rounded()) // four of the game's pixels
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let full = CGSize(width: size.width + unit * 12, height: size.height + unit * 12)
        return UIGraphicsImageRenderer(size: full, format: format).image { context in
            UIColor.black.setFill()
            context.fill(CGRect(origin: .zero, size: full))
            (style == 1 ? UIColor.white : UIColor(red: line.0 / 255, green: line.1 / 255, blue: line.2 / 255, alpha: 1)).setFill()
            context.fill(CGRect(origin: .zero, size: full).insetBy(dx: unit * 2, dy: unit * 2))
            UIColor.black.setFill()
            context.fill(CGRect(origin: .zero, size: full).insetBy(dx: unit * 4, dy: unit * 4))
            UIImage(cgImage: image).draw(in: CGRect(x: unit * 6, y: unit * 6, width: size.width, height: size.height))
        }
    }
}
