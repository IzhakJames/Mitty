import CoreGraphics
import Foundation

extension Cat {
    // MARK: particles

    private func add(_ p: Particle) {
        var p = p
        particleSerial += 1
        p.id = particleSerial
        particles.append(p)
    }

    func spawn(_ text: String, color: ParticleColor, size: CGFloat = 18) {
        let side: CGFloat = facingRight ? 1 : -1
        let headX: CGFloat = pose == .sitting ? 0 : side * 22 * sc
        let headY: CGFloat = pose == .lying ? 50 * sc : 92 * sc
        add(Particle(text: text, color: color, x: headX, y: headY,
                                  vx: CGFloat.random(in: -8...8, using: &rng), vy: 34, size: size * max(0.75, sc), life: 1.3))
    }

    func spawnHearts(_ n: Int) {
        for _ in 0..<n {
            add(Particle(text: "♥", color: .heart,
                                      x: CGFloat.random(in: -25...25, using: &rng) * sc, y: CGFloat.random(in: 70...95, using: &rng) * sc,
                                      vx: CGFloat.random(in: -14...14, using: &rng), vy: CGFloat.random(in: 30...50, using: &rng),
                                      size: CGFloat.random(in: 13...19, using: &rng) * max(0.75, sc),
                                      life: Double.random(in: 1.0...1.6, using: &rng)))
        }
    }

    func spawnZ() {
        let side: CGFloat = facingRight ? 1 : -1
        add(Particle(text: "z", color: .sleepy, x: side * 38 * sc, y: 48 * sc,
                                  vx: side * 9, vy: 16, size: CGFloat.random(in: 12...17, using: &rng) * max(0.75, sc), life: 2.4))
    }
}
