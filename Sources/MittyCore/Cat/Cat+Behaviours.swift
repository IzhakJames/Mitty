import CoreGraphics
import Foundation

extension Cat {
    // MARK: behaviours

    func cancelPlans() {
        inBellyRoll = false
        next = nil
        airThen = nil
        moveTarget = nil
        arrive = nil
    }

    func sitIdle(_ duration: Double) {
        ensureSitting { [unowned self] in
            self.state = .idle
            self.stateUntil = self.now + duration
            self.rebuildIdle()
        }
    }

    func settle() {
        if let s = scenario, s != .idle { act(s); return }
        sitIdle(Double.random(in: 3...8, using: &rng))
    }

    func sitCurious() {
        ensureSitting { [unowned self] in
            self.state = .idle
            self.stateUntil = self.now + 4
            self.play(Moves.idleLookAround, durs: [1.4, 1.0], loop: false)
        }
    }

    func goTo(_ tx: CGFloat, run: Bool, then: (() -> Void)? = nil) {
        let target = clampX(tx)
        ensureStanding { [unowned self] in
            self.moveTarget = target
            self.moveRun = run
            self.arrive = then
            self.beginMove()
        }
    }

    private func beginMove() {
        state = .move
        gaitSpeed = nextGaitSpeed
        nextGaitSpeed = 0
        showGait(moveRun ? "run" : "walk")
    }

    func finishMove() {
        moveTarget = nil
        let a = arrive
        arrive = nil
        if let a = a { a() } else { settle() }
    }

    func wander(run: Bool) {
        let sup = env.support(x: x, y: y)
        var lo = max(sup.minX, env.minX) + margin
        var hi = min(sup.maxX, env.maxX) - margin
        if hi - lo < 60 * sc {
            lo = env.minX + margin
            hi = env.maxX - margin
        }
        guard hi > lo else { settle(); return }
        var tx = CGFloat.random(in: lo...hi, using: &rng)
        let maxDist = (run ? 900 : 500) * sc
        if abs(tx - x) > maxDist { tx = x + (tx > x ? maxDist : -maxDist) }
        if abs(tx - x) < 40 * sc { settle(); return }
        goTo(tx, run: run)
    }

    func runAway() {
        let dir: CGFloat = mouse.x < x ? 1 : -1
        var tx = x + dir * CGFloat.random(in: 250...550, using: &rng) * sc
        if tx < env.minX + margin || tx > env.maxX - margin {
            tx = x - dir * CGFloat.random(in: 250...550, using: &rng) * sc
        }
        goTo(tx, run: true)
    }

    func hopDown() {
        let sup = env.support(x: x, y: y)
        guard sup.id != 0 else { wander(run: false); return }
        let leftEdge = sup.minX - 50 * sc
        let rightEdge = sup.maxX + 50 * sc
        var tx = (x - sup.minX < sup.maxX - x) ? leftEdge : rightEdge
        if tx < env.minX + margin || tx > env.maxX - margin {
            tx = (tx == leftEdge) ? rightEdge : leftEdge
        }
        goTo(tx, run: false)   // he simply walks off the edge and drops down
    }

    func perchTarget() -> (CGFloat, CGFloat)? {
        let cands = env.surfaces.filter { surf in
            let dy = surf.y - y
            return dy > 50 * sc && dy < 380 * sc && surf.maxX - surf.minX > 120 * sc && surf.id != supportID
                && abs((surf.minX + surf.maxX) / 2 - x) < 1200 * sc
        }
        guard let t = cands.randomElement(using: &rng) else { return nil }
        let tx = CGFloat.random(in: (t.minX + 50 * sc)...(t.maxX - 50 * sc), using: &rng)
        return (tx, t.y)
    }

    func perch(_ target: (CGFloat, CGFloat)) {
        let (tx, ty) = target
        let side: CGFloat = x < tx ? -1 : 1
        let sup = env.support(x: x, y: y)
        var takeoff = tx + side * 130 * sc
        takeoff = min(max(takeoff, sup.minX + 10), sup.maxX - 10)
        takeoff = clampX(takeoff)
        goTo(takeoff, run: abs(takeoff - x) > 400 * sc) { [unowned self] in
            self.jump(toX: tx, y: ty, apex: 45 * self.sc) { [unowned self] in
                self.settle()
            }
        }
    }

    /// How long he crouches (jump frame 2) before leaping `height` points up: a hop is quick,
    /// a leap up onto a window takes gathering.
    static func crouchTime(height: CGFloat, sc: CGFloat) -> Double {
        let k = min(max((height / sc - 30) / 270, 0), 1)
        return 0.1 + 0.15 * Double(k)
    }

    /// How long he shows the two landing frames (jump frames 5 and 6) after falling `drop`
    /// points: a long fall squashes him down for longer before he straightens up.
    static func landingTimes(drop: CGFloat, sc: CGFloat) -> [Double] {
        let k = Double(min(max((drop / sc - 80) / 320, 0), 1))
        return [0.08 + 0.2 * k, 0.08 + 0.06 * k]
    }

    func jump(toX tx: CGFloat, y ty: CGFloat, apex: CGFloat, then: (() -> Void)? = nil) {
        ensureStanding { [unowned self] in
            if abs(tx - self.x) > 2 { self.facingRight = tx > self.x }
            let h = max(ty - self.y, 0) + apex
            self.oneShot(Moves.jumpTakeoff, durs: [0.08, Cat.crouchTime(height: h, sc: self.sc)]) { [unowned self] in
                let g = self.gravity
                let dy = ty - self.y
                let h = max(dy, 0) + apex
                let vy0 = sqrt(2 * g * h)
                let tUp = vy0 / g
                let tDown = sqrt(max(0, 2 * (h - dy) / g))
                let flight = max(0.15, tUp + tDown)
                self.launch(vx: (tx - self.x) / flight, vy: vy0, then: then)
            }
        }
    }

    func launch(vx: CGFloat, vy: CGFloat, via: PoseVia = .airborne, then: (() -> Void)?) {
        self.vx = vx
        self.vy = vy
        airThen = then
        state = .air
        setPose(.standing, via: via)
        play(vy > 0 ? Moves.jumpRising : Moves.jumpFalling, loop: true)
    }

    func fall(withVX v: CGFloat) {
        next = nil
        inBellyRoll = false
        if pose == .lying { spawn("!", color: .accent) }
        if pose == .lying || player.anim.blendsOut { startFade() }
        vx = v
        vy = 0
        state = .air
        setPose(.standing, via: .airborne)
        play(Moves.jumpFalling, loop: true)
    }

    func land() {
        if droppedFromCarry {
            landFromCarry()
            return
        }
        oneShot(Moves.jumpLanding, durs: Cat.landingTimes(drop: landingDrop, sc: sc)) { [unowned self] in
            self.setPose(.standing, via: .frames)
            let then = self.airThen
            self.airThen = nil
            if let then = then {
                then()
            } else if self.moveTarget != nil {
                self.beginMove()
            } else if self.chasing {
                self.enterChase()
            } else {
                self.settle()
            }
        }
    }

    public func goSleep() {
        cancelPlans()
        chaseUntil = 0
        var tx: CGFloat
        if env.dockAtBottom {
            // curl up on top of the Dock, somewhere near its middle
            tx = env.screenFrame.midX + CGFloat.random(in: -0.22...0.22, using: &rng) * env.screenFrame.width
        } else {
            tx = CGFloat.random(in: (env.minX + margin)...max(env.minX + margin + 1, env.maxX - margin), using: &rng)
        }
        if supportID != 0 {
            let sup = env.support(x: x, y: y)
            if tx > sup.minX - 30 && tx < sup.maxX + 30 {
                tx = (x - sup.minX < sup.maxX - x) ? sup.minX - 60 * sc : sup.maxX + 60 * sc
            }
        }
        goTo(tx, run: false) { [unowned self] in
            self.yawn { [unowned self] in self.lieDown() }
        }
    }

    private func lieDown() {
        ensureSitting { [unowned self] in
            self.startFade()
            self.setPose(.lying, via: .fade)
            self.state = .sleep
            self.stateUntil = self.scenario == .sleep ? .infinity : self.now + Double.random(in: 45...120, using: &rng)
            self.nextZ = self.now + 1.2
            self.play("sleep", dur: 0.8, loop: true)
        }
    }

    func wake(startled: Bool) {
        cancelPlans()
        if startled {
            spawn("!", color: .accent, size: 22)
            startFade()
            setPose(.standing, via: .airborne)     // leaps up
            jump(toX: x, y: y, apex: 34 * sc) { [unowned self] in self.stretch() }
        } else {
            ensureSitting { [unowned self] in
                self.oneShot(Moves.idleWakeUp, durs: [0.6, 0.3, 0.7]) { [unowned self] in
                    self.yawn { [unowned self] in self.stretch() }
                }
            }
        }
    }

    func stretch() {
        ensureStanding { [unowned self] in
            self.oneShot("stretch", durs: [0.2, 0.25, 0.9, 0.8, 0.3, 0.3]) { [unowned self] in
                self.setPose(.standing, via: .frames)
                if Bool.random(using: &rng) { self.wander(run: false) } else { self.settle() }
            }
        }
    }

    func playYarn() {
        ensureSitting(side: true) { [unowned self] in
            self.state = .play
            self.stateUntil = self.now + Double.random(in: 4...9, using: &rng)
            self.play("play", dur: 0.14, loop: true)
        }
    }
}
