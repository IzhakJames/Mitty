import AppKit
import QuartzCore

extension Cat {
    // MARK: interaction

    func contains(point p: NSPoint) -> Bool {
        let a = player.anim
        let fr = player.frame
        var lx = (p.x - x) / sc
        if flip(for: a) { lx = -lx }
        lx += a.anchorX
        let ly = (p.y - (y - Cat.footPad * sc)) / sc
        guard lx >= 0, ly >= 0 else { return false }
        let px = Int(lx)
        let py = Int(CGFloat(fr.rep.pixelsHigh) - ly)
        guard px < fr.rep.pixelsWide, py >= 0, py < fr.rep.pixelsHigh else { return false }
        return (fr.rep.colorAt(x: px, y: py)?.alphaComponent ?? 0) > 0.25
    }

    func handleClick() {
        let t = now
        clickTimes = clickTimes.filter { t - $0 < 2.5 }
        clickTimes.append(t)
        lastInteraction = t
        if state == .air || state == .dragged { return }
        if inBellyRoll {
            // the classic belly trap
            cancelPlans()
            rollBack(grumpy: Bool.random())
            return
        }
        cancelPlans()
        chaseUntil = followCursor ? .infinity : 0
        if pose == .lying { wake(startled: true); return }
        if clickTimes.count >= 4 {
            clickTimes.removeAll()
            spawn("💢", color: .systemRed, size: 20)
            runAway()
            return
        }
        switch Int.random(in: 0..<4) {
        case 0:
            spawnHearts(3)
            jump(toX: x, y: y, apex: 26 * sc) { [unowned self] in self.sitIdle(4) }
        case 1:
            spawn("?", color: Palette.accent, size: 22)
            sitCurious()
        case 2:
            spawnHearts(2)
            playYarn()
        default:
            startChase(duration: Double.random(in: 5...9))
        }
    }

    func beginDrag(from start: NSPoint) {
        cancelPlans()
        chaseUntil = followCursor ? .infinity : 0
        isDragging = true
        lastInteraction = now
        grab = NSPoint(x: x - start.x, y: y - start.y)
        state = .dragged
        pose = .standing
        play("jump", seq: [2], loop: true)
        dragSamples = [(now, start)]
        spawn("!", color: Palette.accent, size: 22)
    }

    func drag(to m: NSPoint) {
        x = m.x + grab.x
        y = m.y + grab.y
        let t = now
        dragSamples.append((t, m))
        dragSamples = dragSamples.filter { t - $0.0 < 0.12 }
    }

    func endDrag() {
        isDragging = false
        var v = CGPoint.zero
        if let first = dragSamples.first, let last = dragSamples.last, last.0 - first.0 > 0.01 {
            let dt = CGFloat(last.0 - first.0)
            v = CGPoint(x: (last.1.x - first.1.x) / dt, y: (last.1.y - first.1.y) / dt)
        }
        let cap: CGFloat = 1100
        supportID = 0
        env.refresh(around: NSPoint(x: x, y: y), catHeight: 95 * sc)
        launch(vx: max(-cap, min(cap, v.x)), vy: max(-cap, min(cap, v.y)), then: nil)
    }

    func summon() {
        cancelPlans()
        chaseUntil = followCursor ? .infinity : 0
        env.refresh(around: mouse, catHeight: 95 * sc)
        x = clampX(mouse.x)
        y = max(env.floorY, min(mouse.y + 40 * sc, env.ceiling - 100 * sc))
        fade = nil
        supportID = 0
        launch(vx: 0, vy: 250, then: nil)
        spawnHearts(2)
    }
}
