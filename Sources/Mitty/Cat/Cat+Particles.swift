import AppKit
import MittyCore
import QuartzCore

extension Cat {
    // MARK: particles

    func spawn(_ text: String, color: NSColor, size: CGFloat = 18) {
        let side: CGFloat = facingRight ? 1 : -1
        let headX: CGFloat = pose == .sitting ? 0 : side * 22 * sc
        let headY: CGFloat = pose == .lying ? 50 * sc : 92 * sc
        particles.append(Particle(text: text, color: color, x: headX, y: headY,
                                  vx: CGFloat.random(in: -8...8), vy: 34, size: size * max(0.75, sc), life: 1.3))
    }

    func spawnHearts(_ n: Int) {
        for _ in 0..<n {
            particles.append(Particle(text: "♥", color: Palette.heart,
                                      x: CGFloat.random(in: -25...25) * sc, y: CGFloat.random(in: 70...95) * sc,
                                      vx: CGFloat.random(in: -14...14), vy: CGFloat.random(in: 30...50),
                                      size: CGFloat.random(in: 13...19) * max(0.75, sc),
                                      life: Double.random(in: 1.0...1.6)))
        }
    }

    func spawnZ() {
        let side: CGFloat = facingRight ? 1 : -1
        particles.append(Particle(text: "z", color: Palette.sleepy, x: side * 38 * sc, y: 48 * sc,
                                  vx: side * 9, vy: 16, size: CGFloat.random(in: 12...17) * max(0.75, sc), life: 2.4))
    }
}
