import UIKit
import OpenGLES
import OpenGLES.ES3
import QuartzCore

/// The one GL context shared by the engine and the view.
@MainActor
enum GL {
    static let context: EAGLContext? = EAGLContext(api: .openGLES3)
    static func makeCurrent() { EAGLContext.setCurrent(context) }
}

/// Owns the on-screen framebuffer. The framebuffer id stays the same for the view's whole life because
/// the engine is given it once, in bs_start; only the renderbuffer storage is reallocated on resize.
final class GameView: UIView {
    override class var layerClass: AnyClass { CAEAGLLayer.self }

    private(set) var framebuffer: GLuint = 0
    private var renderbuffer: GLuint = 0
    private(set) var pixelWidth: GLint = 0
    private(set) var pixelHeight: GLint = 0
    private var allocatedSize = CGSize.zero
    /// While true the renderbuffer is not reallocated, so Core Animation keeps showing the last frame,
    /// scaled to fit the new bounds.
    var frozen = false {
        didSet { if !frozen { setNeedsLayout() } }
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        isOpaque = true
        isUserInteractionEnabled = false
        layer.contentsGravity = .resizeAspect
        if let eagl = layer as? CAEAGLLayer {
            eagl.isOpaque = true
            eagl.drawableProperties = [
                kEAGLDrawablePropertyRetainedBacking: false,
                kEAGLDrawablePropertyColorFormat: kEAGLColorFormatRGBA8,
            ]
        }
        GL.makeCurrent()
        glGenFramebuffers(1, &framebuffer)
        glGenRenderbuffers(1, &renderbuffer)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used") }

    override func layoutSubviews() {
        super.layoutSubviews()
        contentScaleFactor = max(1, traitCollection.displayScale)
        let size = CGSize(width: bounds.width * contentScaleFactor, height: bounds.height * contentScaleFactor)
        // No GL calls in the background; the controller asks for layout again on return.
        guard framebuffer != 0, size.width >= 1, size.height >= 1, size != allocatedSize,
              !frozen || allocatedSize == .zero,
              UIApplication.shared.applicationState != .background,
              let context = GL.context, let eagl = layer as? CAEAGLLayer else { return }
        GL.makeCurrent()
        glBindFramebuffer(GLenum(GL_FRAMEBUFFER), framebuffer)
        glBindRenderbuffer(GLenum(GL_RENDERBUFFER), renderbuffer)
        guard context.renderbufferStorage(Int(GL_RENDERBUFFER), from: eagl) else { return }
        glFramebufferRenderbuffer(GLenum(GL_FRAMEBUFFER), GLenum(GL_COLOR_ATTACHMENT0),
                                  GLenum(GL_RENDERBUFFER), renderbuffer)
        glGetRenderbufferParameteriv(GLenum(GL_RENDERBUFFER), GLenum(GL_RENDERBUFFER_WIDTH), &pixelWidth)
        glGetRenderbufferParameteriv(GLenum(GL_RENDERBUFFER), GLenum(GL_RENDERBUFFER_HEIGHT), &pixelHeight)
        guard glCheckFramebufferStatus(GLenum(GL_FRAMEBUFFER)) == GLenum(GL_FRAMEBUFFER_COMPLETE) else {
            pixelWidth = 0
            pixelHeight = 0
            return
        }
        allocatedSize = size
    }

    func present() {
        glBindRenderbuffer(GLenum(GL_RENDERBUFFER), renderbuffer)
        GL.context?.presentRenderbuffer(Int(GL_RENDERBUFFER))
    }

    func destroy() {
        GL.makeCurrent()
        if framebuffer != 0 { glDeleteFramebuffers(1, &framebuffer) }
        if renderbuffer != 0 { glDeleteRenderbuffers(1, &renderbuffer) }
        framebuffer = 0
        renderbuffer = 0
        pixelWidth = 0
        pixelHeight = 0
    }
}
