import AppKit
import MittyCore

@MainActor
final class CatView: NSView {
    weak var cat: Cat?
    var images: SpriteImages?
    /// Room under his ground line, for a tail swinging below it while he's carried.
    static let bottomMargin: CGFloat = 16
    private var downPoint = NSPoint.zero
    private var didDrag = false

    override var isOpaque: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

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

    override func draw(_ dirtyRect: NSRect) {
        NSColor.clear.setFill()
        bounds.fill(using: .copy)
        guard let cat = cat else { return }
        NSGraphicsContext.current?.imageInterpolation = .high
        let cx = bounds.midX
        let s = cat.sc
        let bottom = CatView.bottomMargin           // his ground line is footPad above this

        if cat.state != .air && cat.state != .dragged {
            let w = (cat.pose == .lying ? 90 : 62) * s
            let shadow = NSBezierPath(ovalIn: NSRect(x: cx - w / 2, y: bottom + Cat.footPad * s - 3 * s, width: w, height: 7 * s))
            NSColor(calibratedWhite: 0, alpha: 0.13).setFill()
            shadow.fill()
        }

        NSGraphicsContext.saveGraphicsState()
        if cat.tilt != 0 {
            // swinging from where he's held
            let p = cat.tiltPivot
            let t = NSAffineTransform()
            t.translateX(by: cx + p.x, yBy: bottom + Cat.footPad * s + p.y)
            t.rotate(byRadians: cat.tilt)
            t.translateX(by: -(cx + p.x), yBy: -(bottom + Cat.footPad * s + p.y))
            t.concat()
        }
        drawFrame(cat.player.frame, anim: cat.player.anim, flip: cat.flip(for: cat.player.anim), alpha: 1, cx: cx, y: bottom, s: s)
        if let f = cat.fade {
            drawFrame(f.frame, anim: f.anim, flip: f.flip, alpha: CGFloat(f.t / Cat.fadeTime), cx: cx, y: bottom, s: s)
        }
        NSGraphicsContext.restoreGraphicsState()

        let base = bottom + Cat.footPad * s
        for p in cat.particles {
            let k = p.age / p.life
            let alpha = CGFloat(max(0, 1 - k * k))
            let attrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: p.size, weight: .heavy),
                .foregroundColor: Palette.color(p.color).withAlphaComponent(alpha),
            ]
            let str = NSAttributedString(string: p.text, attributes: attrs)
            let sz = str.size()
            str.draw(at: NSPoint(x: cx + p.x - sz.width / 2, y: base + p.y))
        }
    }

    private func drawFrame(_ fr: Frame, anim: Anim, flip: Bool, alpha: CGFloat, cx: CGFloat, y: CGFloat, s: CGFloat) {
        NSGraphicsContext.saveGraphicsState()
        let t = NSAffineTransform()
        t.translateX(by: cx, yBy: y)
        t.scaleX(by: flip ? -1 : 1, yBy: 1)
        t.concat()
        let r = NSRect(x: -anim.anchorX * s, y: 0, width: anim.width * s, height: anim.height * s)
        images?.image(fr, of: anim).draw(in: r, from: .zero, operation: .sourceOver, fraction: alpha)
        NSGraphicsContext.restoreGraphicsState()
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
