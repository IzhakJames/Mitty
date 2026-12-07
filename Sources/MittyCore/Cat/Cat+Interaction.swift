import CoreGraphics
import Foundation

extension Cat {
    // MARK: interaction

    public func contains(point p: CGPoint) -> Bool {
        let a = player.anim
        let fr = player.frame
        var lx = (p.x - x) / sc
        if flip(for: a) { lx = -lx }
        lx += a.anchorX
        let ly = (p.y - (y - Cat.footPad * sc)) / sc
        guard lx >= 0, ly >= 0 else { return false }
        let px = Int(lx)
        let py = Int(CGFloat(fr.mask.height) - ly)
        return fr.mask[px, py]
    }

    public func handleClick() {
        let t = now
        clickTimes = clickTimes.filter { t - $0 < 2.5 }
        clickTimes.append(t)
        lastInteraction = t
        if clickTimes.count == 1 { affection = min(1, affection + 0.1) }   // a gentle click, not a barrage
        if state == .air || state == .dragged { return }
        if inBellyRoll {
            // the classic belly trap
            cancelPlans()
            rollBack(grumpy: Bool.random(using: &rng))
            return
        }
        cancelPlans()
        chaseUntil = followCursor ? .infinity : 0
        if pose == .lying { wake(startled: true); return }
        if clickTimes.count >= 4 {
            clickTimes.removeAll()
            spawn("💢", color: .angry, size: 20)
            runAway()
            return
        }
        switch Int.random(in: 0..<4, using: &rng) {
        case 0:
            spawnHearts(3)
            jump(toX: x, y: y, apex: 26 * sc) { [unowned self] in self.sitIdle(4) }
        case 1:
            spawn("?", color: .accent, size: 22)
            sitCurious()
        case 2:
            spawnHearts(2)
            playYarn()
        default:
            startChase(duration: Double.random(in: 5...9, using: &rng))
        }
    }

    public func summon() {
        cancelPlans()
        chaseUntil = followCursor ? .infinity : 0
        env.refresh(around: mouse, catHeight: 95 * sc)
        x = clampX(mouse.x)
        y = max(env.floorY, min(mouse.y + 40 * sc, env.ceiling - 100 * sc))
        fade = nil
        supportID = 0
        launch(vx: 0, vy: 250, via: .appear, then: nil)
        spawnHearts(2)
    }
}
