import CoreGraphics
import Foundation

extension Cat {
    // MARK: chasing the cursor

    public func startChase(duration: Double) {
        cancelPlans()
        chaseUntil = now + duration
        spawn("!", color: .accent, size: 22)
        if pose == .lying { startFade(); setPose(.sitting, via: .fade) }
        ensureStanding { [unowned self] in self.enterChase() }
    }

    func enterChase() {
        state = .chase
        showGait("run")
    }

    func endChase() {
        if followCursor { chaseUntil = .infinity; return }
        chaseUntil = 0
        chaseCooldown = now + 15
        settle()
    }

    func updateChase(_ dt: Double) {
        guard chasing else { endChase(); return }
        let tx = clampX(mouse.x)
        let dx = tx - x
        let dy = mouse.y - y
        if abs(dx) > 22 * sc || turning != nil {
            // runs when the cursor is far, eases down to a walk as he closes in
            let run = abs(dx) > 150 * sc || (player.name == "run" && gaitSpeed > chaseWalkSpeed)
            let arrived = stepGait(toward: tx, cruise: run ? chaseRunSpeed : chaseWalkSpeed,
                                   gait: run ? "run" : "walk", dt: dt, stopShort: 22 * sc)
            energy -= dt / 400
            if !arrived { return }
        }
        if tryPounce(dy: dy) { return }
        ensureSitting(side: true) { [unowned self] in
            self.state = .chaseWatch
            self.play(Moves.tailFlick, dur: 0.1, loop: true)
        }
    }

    func tryPounce(dy: CGFloat) -> Bool {
        let t = now
        let dir: CGFloat = facingRight ? 1 : -1
        if dy > 45 * sc && dy < 360 * sc && t > jumpCooldown {
            // leap up at the cursor
            jumpCooldown = t + 1.4
            jump(toX: mouse.x + dir * 25 * sc, y: mouse.y, apex: 25 * sc)
            return true
        }
        if dy > -30 * sc && dy <= 45 * sc && t > pounceCooldown {
            // pounce on the cursor
            pounceCooldown = t + 2.5
            jump(toX: x + dir * 45 * sc, y: y, apex: 30 * sc) { [unowned self] in
                if Bool.random(using: &rng) { self.spawn("!", color: .accent) }
                if self.chasing { self.enterChase() } else { self.settle() }
            }
            return true
        }
        return false
    }

    /// A fast cursor nearby may set him off: a 3 % chance per 1/60 s, whatever the tick rate.
    func maybeStartChase(_ dt: Double) {
        guard !chasing, !lowPower, now > chaseCooldown, energy > 0.25, state == .idle || state == .move else { return }
        let dx = mouse.x - x
        let dy = mouse.y - (y + 40 * sc)
        let dist = sqrt(dx * dx + dy * dy)
        if mouseSpeed > 1400 && dist < 420 * sc && Double.random(in: 0..<1, using: &rng) < 1 - pow(0.97, dt * 60) {
            startChase(duration: Double.random(in: 6...12, using: &rng))
        }
    }
}
