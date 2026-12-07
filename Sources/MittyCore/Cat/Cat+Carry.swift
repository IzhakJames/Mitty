import CoreGraphics
import Foundation

extension Cat {
    // MARK: being picked up, carried and put down
    //
    // Press on him and drag: he looks up at your hand, reaches up and is lifted off his paws
    // (`Moves.carryPickup`), closes his eyes (`carryLift`) and hangs from the cursor, dozing
    // (`carryRest`, `carryPeek`) or swaying while you move him (`carrySwing` plus a pendulum
    // tilt driven by the cursor's acceleration). Let go and he falls with your throw's
    // momentum (`carryDrop`, `carryFall`), and sits down when he touches a surface (`carryLand`).

    /// The pendulum he swings on while held: stiffness (1/s²), damping (1/s), how much the
    /// cursor's acceleration pushes him (pt/s² per radian), and the largest swing (radians).
    static let swingStiffness: CGFloat = 25
    static let swingDamping: CGFloat = 3.5
    static let swingPush: CGFloat = 600
    static let maxTilt: CGFloat = 0.3
    /// Moving you sideways faster than this (pt/s) turns him to face that way, at most once per
    /// `turnInterval` seconds so wiggling the mouse doesn't make him flicker.
    static let turnSpeed: CGFloat = 160
    static let turnInterval = 0.35
    /// Thrown at least this fast sideways (pt/s when he touches down), he doesn't sit down
    /// but scampers on the way he was flying, `runOnFactor` s worth of that speed (clamped).
    static let runOnSpeed: CGFloat = 480
    static let runOnFactor: CGFloat = 0.45
    static let runOnDistance: ClosedRange<CGFloat> = 150...500

    /// Where the cursor holds him, relative to his position (points), as drawn now.
    public var tiltPivot: CGPoint { grabPoint(of: lib[Moves.carryLift.anim]) }

    func grabPoint(of anim: Anim) -> CGPoint {
        let g = anim.grab ?? CGPoint(x: 0, y: 60)
        return CGPoint(x: (flip(for: anim) ? -g.x : g.x) * sc, y: g.y * sc)
    }

    public func beginDrag(from start: CGPoint) {
        cancelPlans()
        chaseUntil = followCursor ? .infinity : 0
        isDragging = true
        lastInteraction = now
        if player.name != Moves.carryPickup.anim || state == .air { startFade() }
        droppedFromCarry = false
        state = .dragged
        setPose(.standing, via: .airborne)
        carryPhase = .pickup
        dragPoint = start
        dragSamples = [(now, start)]
        dragVelocity = .zero
        // keep hold of him where you pressed; he eases over to hang from his grab point,
        // keeping a little of where you grabbed him sideways
        grab = CGPoint(x: x - start.x, y: y - start.y)
        let gp = grabPoint(of: lib[Moves.carryLift.anim])
        let along = min(max(-grab.x - gp.x, -10 * sc), 10 * sc)
        grabTarget = CGPoint(x: -(gp.x + along), y: -gp.y)
        play(Moves.carryPickup, durs: [0.12, 0.13, 0.15, 0.17], loop: false)
        spawn("!", color: .accent, size: 22)
    }

    public func drag(to m: CGPoint) {
        dragPoint = m
        let t = now
        dragSamples.append((t, m))
        dragSamples = dragSamples.filter { t - $0.0 < 0.12 }
        followCursor(grabbed: grab)
    }

    private func followCursor(grabbed g: CGPoint) {
        x = dragPoint.x + g.x
        // held above the floor: pressing him down into the Dock just keeps his paws on it
        y = max(dragPoint.y + g.y, env.floorY)
    }

    /// The cursor's velocity over the last 0.12 s (zero once it stops).
    private func recentDragVelocity() -> CGPoint {
        let t = now
        let recent = dragSamples.filter { t - $0.0 < 0.12 }
        guard let first = recent.first, let last = recent.last, last.0 - first.0 > 0.01 else { return .zero }
        let dt = CGFloat(last.0 - first.0)
        return CGPoint(x: (last.1.x - first.1.x) / dt, y: (last.1.y - first.1.y) / dt)
    }

    func updateCarry(_ dt: Double) {
        let d = CGFloat(max(dt, 0.0001))

        // swing like a pendulum hanging from the cursor: pulled right, his body lags left
        let v = recentDragVelocity()
        let k = min(1, d * 20)
        let smoothed = CGPoint(x: dragVelocity.x + (v.x - dragVelocity.x) * k,
                               y: dragVelocity.y + (v.y - dragVelocity.y) * k)
        let accel = max(-20000, min(20000, (smoothed.x - dragVelocity.x) / d))
        dragVelocity = smoothed
        if abs(dragVelocity.x) > Cat.turnSpeed, (dragVelocity.x > 0) != facingRight, now - lastFlip > Cat.turnInterval {
            turnWhileHeld()
        }
        let held: CGFloat = carryPhase == .pickup ? 0.4 : 1     // still half on the ground
        tiltSpeed += (-Cat.swingStiffness * tilt - Cat.swingDamping * tiltSpeed - held * accel / Cat.swingPush) * d
        tilt += tiltSpeed * d
        if abs(tilt) > Cat.maxTilt {
            tilt = tilt > 0 ? Cat.maxTilt : -Cat.maxTilt
            tiltSpeed = 0
        }

        // ease from where you grabbed him to hanging from his grab point
        let rate: CGFloat = carryPhase == .pickup ? 5 : 12
        let e = 1 - exp(-rate * d)
        grab.x += (grabTarget.x - grab.x) * e
        grab.y += (grabTarget.y - grab.y) * e
        followCursor(grabbed: grab)

        player.update(dt)
        let moving = hypot(dragVelocity.x, dragVelocity.y) > 220 || abs(tiltSpeed) > 1.2
        if moving { lastCarryMove = now }
        switch carryPhase {
        case .pickup:
            guard player.finished else { return }
            // the hanging frames are drawn from the top of his head: keep his head where it is
            // as his paws leave the ground, and let the grab ease take him the rest of the way
            let before = player.frame.mask.solidRows?.lowerBound ?? 0
            play(Moves.carryLift, durs: [0.25, 0.3, 0.4], loop: false)
            let after = player.frame.mask.solidRows?.lowerBound ?? 0
            grab.y += CGFloat(after - before) * sc
            followCursor(grabbed: grab)
            carryPhase = .lift
        case .lift:
            if player.finished {
                carryPhase = .held
                rebuildCarryIdle()
            }
        case .held:
            let swinging = player.seq == Moves.carrySwing.frames
            if moving && !swinging {
                play(Moves.carrySwing, dur: 0.09, loop: true)
            } else if swinging && now - lastCarryMove > 0.6 {
                rebuildCarryIdle()
            } else if !swinging && player.finished {
                rebuildCarryIdle()
            }
        }
    }

    /// Faces the other way, mirrored around where you hold him, so the cursor stays on the
    /// same spot of him.
    func turnWhileHeld() {
        startFade()
        facingRight.toggle()
        lastFlip = now
        grab.x = -grab.x
        grabTarget.x = -grabTarget.x
        followCursor(grabbed: grab)
    }

    /// Dozing in your hand, now and then peeking at you.
    func rebuildCarryIdle() {
        var move = Moves.carryRest
        var durs = [Double.random(in: 1.5...4, using: &rng)]
        if Double.random(in: 0..<1, using: &rng) < 0.4 {
            move = move + Moves.carryPeek
            durs += [0.12, Double.random(in: 0.6...1.4, using: &rng), 0.12]
        }
        play(move, durs: durs, loop: false)
    }

    public func endDrag() {
        isDragging = false
        var v = CGPoint.zero
        if let first = dragSamples.first, let last = dragSamples.last, now - last.0 < 0.1, last.0 - first.0 > 0.01 {
            let dt = CGFloat(last.0 - first.0)
            v = CGPoint(x: (last.1.x - first.1.x) / dt, y: (last.1.y - first.1.y) / dt)
        }
        let cap: CGFloat = 1100
        supportID = 0
        env.refresh(around: CGPoint(x: x, y: y), catHeight: 95 * sc)
        vx = max(-cap, min(cap, v.x))
        vy = max(-cap, min(cap, v.y))
        airThen = nil
        state = .air
        setPose(.standing, via: .airborne)
        droppedFromCarry = true
        if player.name != Moves.carryDrop.anim { startFade() }
        play(Moves.carryDrop, loop: true)
        if abs(vx) > 30 * sc { facingRight = vx > 0 }
    }

    /// Transparent rows between the lowest solid pixel of the frame he shows and the ground
    /// line, in sprite px: hanging frames don't reach down to it.
    var hangGap: CGFloat {
        guard let rows = player.frame.mask.solidRows else { return 0 }
        return max(0, CGFloat(player.frame.mask.height - 1 - rows.upperBound) - Cat.footPad)
    }

    func landFromCarry() {
        droppedFromCarry = false
        let v = landingVX
        if abs(v) >= Cat.runOnSpeed && !chasing {
            let dir: CGFloat = v > 0 ? 1 : -1
            let dist = min(max(abs(v) * Cat.runOnFactor, Cat.runOnDistance.lowerBound), Cat.runOnDistance.upperBound)
            let tx = clampX(x + dir * dist)
            if abs(tx - x) > 40 * sc {                     // not right up against the screen edge
                facingRight = dir > 0
                // touches down, scrambles up and runs on (goTo stands him up from sitting)
                oneShot(Moves.carryTouchDown, dur: 0.1) { [unowned self] in
                    self.setPose(.sitting, via: .frames)
                    self.nextGaitSpeed = min(abs(v), self.runSpeed)     // up and away at speed
                    self.goTo(tx, run: true)
                }
                return
            }
        }
        oneShot(Moves.carryLand, durs: [0.08, 0.3, 0.45, 0.35]) { [unowned self] in
            self.setPose(.sitting, via: .frames)      // side-on, like sit frame 4
            if self.chasing {
                self.ensureStanding { [unowned self] in self.enterChase() }
            } else {
                self.sitIdle(Double.random(in: 2...5, using: &rng))
            }
        }
    }

    /// Once he's let go, any swing settles quickly.
    func relaxTilt(_ dt: Double) {
        guard tilt != 0 else { return }
        tiltSpeed = 0
        tilt *= exp(-10 * CGFloat(dt))
        if abs(tilt) < 0.002 { tilt = 0 }
    }
}
