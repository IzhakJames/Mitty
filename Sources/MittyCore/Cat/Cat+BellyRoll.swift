import CoreGraphics
import Foundation

extension Cat {
    // MARK: belly roll
    //
    // From standing he lowers himself, lies on his side and rolls onto his back
    // (`Moves.bellyRollDown`), then stays belly up for 5-15 s looking at you, blinking and
    // shifting his paws (`bellyRollLook`, `bellyRollBlink`, `bellyRollPaws`), with his happy
    // face while you pet him (`bellyRollHappy`), and finally rolls back and sits up side-on
    // (`bellyRollUp`). Click him meanwhile and it's the classic belly trap.

    /// Room the belly roll takes either side of him, in points, if he faces `right`.
    func bellyRollExtent(facingRight right: Bool) -> (left: CGFloat, right: CGFloat) {
        let a = lib[Moves.bellyRollDown.anim]
        let behind = a.anchorX * sc
        let ahead = (a.width - a.anchorX) * sc
        return right == a.facesRight ? (behind, ahead) : (ahead, behind)
    }

    /// Where on the surface he's on he can roll over without hanging off its end (or off the
    /// screen), and which way he'll face there: right here if it fits, else the nearest spot
    /// he can walk to (walking turns him that way). Nil if the surface is too short.
    func bellyRollSpot() -> (x: CGFloat, facingRight: Bool)? {
        let sup = env.support(x: x, y: y)
        let lo = max(sup.minX, env.minX)
        let hi = min(sup.maxX, env.maxX)
        let here = bellyRollExtent(facingRight: facingRight)
        if x - here.left >= lo - 0.5 && x + here.right <= hi + 0.5 { return (x, facingRight) }
        var best: (x: CGFloat, facingRight: Bool)?
        for right in [true, false] {
            let e = bellyRollExtent(facingRight: right)
            let a = lo + e.left
            let b = hi - e.right
            guard a <= b else { continue }
            let tx = min(max(x, a), b)
            guard (tx > x) == right else { continue }      // he'd face the other way on arrival
            if abs(tx - x) < abs((best?.x ?? .infinity) - x) { best = (tx, right) }
        }
        return best
    }

    /// `canWalk`: if there's no room here, walk to where there is first (otherwise just settle).
    func bellyRoll(canWalk: Bool = true) {
        guard let spot = bellyRollSpot() else { settle(); return }
        if abs(spot.x - x) >= 1 {
            guard canWalk else { settle(); return }
            goTo(spot.x, run: false) { [unowned self] in self.bellyRoll(canWalk: false) }
            return
        }
        ensureStanding { [unowned self] in
            self.startFade()     // standing (sit frame 1) -> the belly roll's own standing frame
            self.inBellyRoll = true
            self.oneShot(Moves.bellyRollDown,
                         durs: [0.3, 0.22, 0.22, 0.25, 0.3, 0.3, 0.22, 0.16, 0.16, 0.3]) { [unowned self] in
                self.setPose(.lying, via: .frames)
                self.spawnHearts(1)
                self.state = .hold
                self.stateUntil = self.now + Double.random(in: 5...15, using: &rng)
                self.next = { [unowned self] in self.rollBack(grumpy: false) }
                self.rebuildBellyUp()
            }
        }
    }

    /// Belly up: looking at you, now and then blinking or shifting his paws; eyes squeezed
    /// shut and kneading while he's being petted.
    func rebuildBellyUp() {
        if now < happyUntil {
            play(Moves.bellyRollHappy, durs: [0.3, 0.28, 0.32, 0.28], loop: false)
            return
        }
        var move = Moves.bellyRollLook
        var durs = [Double.random(in: 1.0...2.6, using: &rng)]
        let r = Double.random(in: 0..<1, using: &rng)
        if r < 0.45 {
            move = move + Moves.bellyRollBlink + Moves.bellyRollLook
            durs += [0.16, 0.5]
        } else if r < 0.8 {
            move = move + Moves.bellyRollPaws
            durs += [0.4, 0.5]
        }
        play(move, durs: durs, loop: false)
    }

    /// Rolls back over and sits up side-on (`grumpy`: quickly, then runs off). Interrupted while
    /// still getting down, he just gets back up instead.
    func rollBack(grumpy: Bool) {
        inBellyRoll = false
        if grumpy { spawn("💢", color: .angry, size: 20) }
        let after: () -> Void = { [unowned self] in
            if grumpy { self.runAway() } else { self.sitIdle(Double.random(in: 2...5, using: &rng)) }
        }
        if player.name == Moves.bellyRollDown.anim, pose != .lying,
           let i = player.seq.indices.contains(player.pos) ? player.seq[player.pos] : nil,
           i <= Moves.bellyRollLastUpright {
            oneShot(Moves.bellyRollStandUp(from: i), dur: grumpy ? 0.06 : 0.1) { [unowned self] in
                self.setPose(.standing, via: .frames)
                after()
            }
            return
        }
        if player.name != Moves.bellyRollUp.anim { startFade() }
        let durs: [Double] = grumpy
            ? [0.07, 0.07, 0.07, 0.08, 0.08, 0.08, 0.08, 0.08, 0.1, 0.25]
            : [0.22, 0.2, 0.2, 0.22, 0.25, 0.22, 0.22, 0.22, 0.25, 0.5]
        oneShot(Moves.bellyRollUp, durs: durs) { [unowned self] in
            self.setPose(.sitting, via: .frames)      // side-on, like sit frame 4
            after()
        }
    }
}
