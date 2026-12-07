import AppKit
import MittyCore

@MainActor
final class CatView: NSView {
    weak var cat: Cat?
    /// Room under his ground line, for a tail swinging below it while he's carried.
    static let bottomMargin: CGFloat = 16
    private var downPoint = NSPoint.zero
    private var didDrag = false

    override var isOpaque: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    // Drawn with layers, not draw(_:): the sprite's `contents` is the frame's CGImage, set only
    // when the frame changes, and flipped with a transform; particles are animated by Core
    // Animation from when they appear, so they float without the app waking up.
    private let shadowLayer = CAShapeLayer()
    private let swingLayer = CALayer()          // rotates around his grab point while carried
    private let spriteLayer = CALayer()
    private let fadeLayer = CALayer()           // the previous frame, fading out
    private let particleLayer = CALayer()       // holds the particles; shifted when the panel jumps
    private var particleLayers: [Int: CALayer] = [:]
    private var shadowWidth: CGFloat = -1
    private var lastPanelX = CGFloat.nan
    private var particleImages: [String: (CGImage, CGSize)] = [:]

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layerContentsRedrawPolicy = .never
        guard let root = layer else { return }
        shadowLayer.fillColor = NSColor(calibratedWhite: 0, alpha: 0.13).cgColor
        for l in [spriteLayer, fadeLayer] {
            l.anchorPoint = .zero
            l.minificationFilter = .trilinear
            l.magnificationFilter = .linear
            swingLayer.addSublayer(l)
        }
        particleLayer.anchorPoint = .zero
        root.addSublayer(shadowLayer)
        root.addSublayer(swingLayer)
        root.addSublayer(particleLayer)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    /// Brings the layers up to date with `cat`. Cheap when nothing changed.
    func render() {
        guard let cat = cat else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        if swingLayer.frame != bounds { swingLayer.frame = bounds }
        if particleLayer.bounds != bounds { particleLayer.bounds = bounds }
        // the panel only moves now and then: he's wherever he is within it
        let panelX = window?.frame.minX ?? 0
        if !lastPanelX.isNaN && panelX != lastPanelX {
            particleLayer.position.x -= panelX - lastPanelX      // floating particles stay put on screen
        }
        lastPanelX = panelX
        let cx = cat.x - panelX
        let s = cat.sc
        let ground = CatView.bottomMargin + Cat.footPad * s   // his ground line in the view

        let grounded = cat.state != .air && cat.state != .dragged
        shadowLayer.isHidden = !grounded
        let w = (cat.pose == .lying ? 90 : 62) * s
        if grounded && w != shadowWidth {
            shadowWidth = w
            shadowLayer.path = CGPath(ellipseIn: CGRect(x: -w / 2, y: -3 * s, width: w, height: 7 * s), transform: nil)
        }
        let shadowAt = CGPoint(x: cx, y: ground)
        if grounded && shadowLayer.position != shadowAt { shadowLayer.position = shadowAt }

        // swinging from where he's held
        let pivot = CGPoint(x: cx + cat.tiltPivot.x, y: ground + cat.tiltPivot.y)
        let c = CGPoint(x: bounds.midX, y: bounds.midY)
        let swing = cat.tilt == 0 ? .identity
            : CGAffineTransform(translationX: pivot.x - c.x, y: pivot.y - c.y)
                .rotated(by: cat.tilt).translatedBy(x: c.x - pivot.x, y: c.y - pivot.y)
        if swingLayer.affineTransform() != swing { swingLayer.setAffineTransform(swing) }

        place(spriteLayer, cat.player.frame, cat.player.anim, flip: cat.flip(for: cat.player.anim), cx: cx, s: s)
        if let f = cat.fade {
            fadeLayer.isHidden = false
            place(fadeLayer, f.frame, f.anim, flip: f.flip, cx: cx, s: s)
            fadeLayer.opacity = Float(f.t / Cat.fadeTime)
        } else if !fadeLayer.isHidden {
            fadeLayer.isHidden = true
            fadeLayer.contents = nil
        }

        updateParticles(cat, cx: cx, base: ground)
    }

    /// Writes the layers as they are now (particles where they'll end) to a PNG, at 2×.
    func snapshot(to url: URL) {
        guard let root = layer else { return }
        let scale: CGFloat = 2
        guard let ctx = CGContext(data: nil, width: Int(bounds.width * scale), height: Int(bounds.height * scale),
                                  bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
        ctx.setFillColor(CGColor(red: 0.85, green: 0.86, blue: 0.9, alpha: 1))   // a light desktop
        ctx.fill(CGRect(x: 0, y: 0, width: ctx.width, height: ctx.height))
        ctx.scaleBy(x: scale, y: scale)
        root.render(in: ctx)
        guard let image = ctx.makeImage(),
              let dest = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil) else { return }
        CGImageDestinationAddImage(dest, image, nil)
        CGImageDestinationFinalize(dest)
    }

    /// Puts `frame` in `l`: anchored at his body centre on the ground line, mirrored if `flip`.
    private func place(_ l: CALayer, _ frame: Frame, _ anim: Anim, flip: Bool, cx: CGFloat, s: CGFloat) {
        if l.contents as AnyObject? !== frame.image { l.contents = frame.image }
        let size = CGSize(width: anim.width * s, height: anim.height * s)
        if l.bounds.size != size { l.bounds = CGRect(origin: .zero, size: size) }
        // a flipped layer is mirrored around its left edge, so shift it by its width
        let left = flip ? cx + anim.anchorX * s : cx - anim.anchorX * s
        let pos = CGPoint(x: left, y: CatView.bottomMargin)
        if l.position != pos { l.position = pos }
        let t: CGAffineTransform = flip ? CGAffineTransform(scaleX: -1, y: 1) : .identity
        if l.affineTransform() != t { l.setAffineTransform(t) }
    }

    private func updateParticles(_ cat: Cat, cx: CGFloat, base: CGFloat) {
        if particleLayers.isEmpty && cat.particles.isEmpty { particleLayer.position = .zero }
        let shift = particleLayer.position.x
        var live = Set<Int>()
        for p in cat.particles {
            live.insert(p.id)
            guard particleLayers[p.id] == nil else { continue }
            let (image, size) = particleImage(p)
            let l = CALayer()
            l.contents = image
            l.bounds = CGRect(origin: .zero, size: size)
            l.anchorPoint = CGPoint(x: 0.5, y: 0)
            l.contentsScale = window?.backingScaleFactor ?? 2
            let left = p.life - p.age
            let from = CGPoint(x: cx + p.x - shift, y: base + p.y)
            let to = CGPoint(x: from.x + p.vx * left, y: from.y + p.vy * left)
            l.position = to
            l.opacity = 0
            let move = CABasicAnimation(keyPath: "position")
            move.fromValue = NSValue(point: from)
            move.toValue = NSValue(point: to)
            let fade = CAKeyframeAnimation(keyPath: "opacity")
            let steps = 8
            fade.values = (0...steps).map { i -> Float in
                let k = (p.age + left * Double(i) / Double(steps)) / p.life
                return Float(max(0, 1 - k * k))
            }
            let group = CAAnimationGroup()
            group.animations = [move, fade]
            group.duration = left
            particleLayer.addSublayer(l)
            l.add(group, forKey: "float")
            particleLayers[p.id] = l
        }
        for (id, l) in particleLayers where !live.contains(id) {
            l.removeFromSuperlayer()
            particleLayers[id] = nil
        }
    }

    /// The particle's text drawn once per text, colour and size, at the screen's resolution.
    private func particleImage(_ p: Particle) -> (CGImage?, CGSize) {
        let size = (p.size * 2).rounded() / 2
        let key = "\(p.text)|\(p.color)|\(size)"
        if let hit = particleImages[key] { return (hit.0, hit.1) }
        let str = NSAttributedString(string: p.text, attributes: [
            .font: NSFont.systemFont(ofSize: size, weight: .heavy),
            .foregroundColor: Palette.color(p.color),
        ])
        let sz = str.size()
        let scale = window?.backingScaleFactor ?? 2
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(ceil(sz.width * scale)),
                                         pixelsHigh: Int(ceil(sz.height * scale)), bitsPerSample: 8,
                                         samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                         colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return (nil, sz) }
        rep.size = sz
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        str.draw(at: .zero)
        NSGraphicsContext.restoreGraphicsState()
        guard let image = rep.cgImage else { return (nil, sz) }
        particleImages[key] = (image, sz)
        return (image, sz)
    }

    override func mouseDown(with event: NSEvent) {
        downPoint = NSEvent.mouseLocation
        didDrag = false
    }

    override func mouseDragged(with event: NSEvent) {
        guard let cat = cat else { return }
        let m = NSEvent.mouseLocation
        if !didDrag {
            let dx = m.x - downPoint.x
            let dy = m.y - downPoint.y
            if dx * dx + dy * dy > 16 {
                didDrag = true
                cat.beginDrag(from: downPoint)
            }
        }
        if didDrag { cat.drag(to: m) }
    }

    override func mouseUp(with event: NSEvent) {
        guard let cat = cat else { return }
        if didDrag { cat.endDrag() } else { cat.handleClick() }
        didDrag = false
    }
}

/// The colours of Mitty's particles.
enum Palette {
    static let heart = NSColor(calibratedRed: 1.0, green: 0.42, blue: 0.52, alpha: 1)
    static let accent = NSColor(calibratedRed: 0.96, green: 0.62, blue: 0.22, alpha: 1)
    static let sleepy = NSColor(calibratedRed: 0.55, green: 0.52, blue: 0.80, alpha: 1)

    static func color(_ c: ParticleColor) -> NSColor {
        switch c {
        case .heart: return heart
        case .accent: return accent
        case .sleepy: return sleepy
        case .angry: return .systemRed
        }
    }
}
