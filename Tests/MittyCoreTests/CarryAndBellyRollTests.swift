import CoreGraphics
import Testing
@testable import MittyCore

/// Mitty on the made-up laptop, driven tick by tick with a cursor you move.
@MainActor
final class Rig {
    let cat: Cat
    let clock = ManualClock()
    var mouse: CGPoint
    let dt = 1.0 / 60

    init(seed: UInt64 = 7, windows: [WindowInfo] = [], mouse: CGPoint = CGPoint(x: 100, y: 820)) {
        self.mouse = mouse
        let world = World(source: FakeWorldSource(screens: [laptop], windows: windows), ownPID: 99)
        cat = Cat(lib: TestSupport.library, scale: 0.85, world: world, clock: clock, rng: .seeded(seed), mouse: mouse)
    }

    func tick() {
        clock.advance(by: dt)
        cat.tick(dt: dt, input: CatInput(mouse: mouse))
    }

    func run(_ seconds: Double, check: () -> Void = {}) {
        for _ in 0..<Int((seconds * 60).rounded()) { tick(); check() }
    }

    /// Runs until `done` (at most `limit` seconds); returns whether it happened.
    @discardableResult
    func run(until done: () -> Bool, limit: Double, check: () -> Void = {}) -> Bool {
        for _ in 0..<Int(limit * 60) {
            tick()
            check()
            if done() { return true }
        }
        return false
    }

    /// Dropped in, landed, and sitting about on the Dock.
    func settled() -> Rig {
        run(until: { cat.state == .idle && cat.pose == .sitting }, limit: 10)
        return self
    }

    /// Height of the top of his head on screen (points), whatever frame he shows.
    var headTop: CGFloat {
        let fr = cat.player.frame
        let top = CGFloat(fr.mask.solidRows?.lowerBound ?? 0)
        return cat.y - Cat.footPad * cat.sc + (CGFloat(fr.mask.height) - top) * cat.sc
    }

    /// Height of his lowest solid pixel on screen (points).
    var lowestPixel: CGFloat {
        let fr = cat.player.frame
        let bottom = CGFloat(fr.mask.solidRows?.upperBound ?? fr.mask.height - 1)
        return cat.y - Cat.footPad * cat.sc + (CGFloat(fr.mask.height) - 1 - bottom) * cat.sc
    }

    /// Press on him `above` points over his paws, drag the cursor along `path` (one point
    /// per tick) and hold still for `hold` seconds.
    func carry(grabAbove above: CGFloat = 30, path: [CGPoint], hold: Double = 0, check: () -> Void = {}) {
        let start = CGPoint(x: cat.x, y: cat.y + above)
        mouse = start
        cat.beginDrag(from: start)
        for p in path {
            mouse = p
            cat.drag(to: p)
            tick()
            check()
        }
        run(hold, check: check)
    }

    /// While still holding him, move the cursor along `path` (one point per tick).
    func move(along path: [CGPoint], check: () -> Void = {}) {
        for p in path {
            mouse = p
            cat.drag(to: p)
            tick()
            check()
        }
    }
}

/// A straight cursor path of `n` ticks from `a` to `b`.
func line(_ a: CGPoint, _ b: CGPoint, ticks n: Int) -> [CGPoint] {
    (1...n).map { i in
        let t = CGFloat(i) / CGFloat(n)
        return CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t)
    }
}

@Suite("Carrying him")
@MainActor
struct CarryTests {
    @Test("the carry art has a grab point, and its hanging frames hang above the ground line")
    func grabData() throws {
        let carry = TestSupport.library["carry"]
        #expect(carry.name == "carry")
        let g = try #require(carry.grab)
        #expect(g.y > 40 && g.y < carry.height)
        for i in Moves.carryRest.frames + Moves.carrySwing.frames {
            let rows = try #require(carry.frames[i].mask.solidRows)
            #expect(rows.upperBound < Int(carry.height) - Int(Cat.footPad), "carry_\(i + 1) reaches the ground line")
        }
        for i in Moves.carryLand.frames + Moves.carryPickup.frames {
            let rows = try #require(carry.frames[i].mask.solidRows)
            #expect(abs(rows.upperBound - (Int(carry.height) - Int(Cat.footPad) - 1)) <= 1, "carry_\(i + 1) isn't standing on the ground line")
        }
    }

    @Test("picked up, his head follows the cursor without jumping, and he ends up hanging from it")
    func followsSmoothly() throws {
        let rig = Rig().settled()
        let cat = rig.cat
        let start = CGPoint(x: cat.x, y: cat.y + 30)
        var last: (head: CGFloat, x: CGFloat, mouse: CGPoint)?
        var worst: CGFloat = 0
        rig.carry(path: line(start, CGPoint(x: start.x + 200, y: 520), ticks: 90), hold: 2) {
            if let l = last {
                // how far he moved on screen beyond what the cursor did, this tick
                let dHead = abs((rig.headTop - l.head) - (rig.mouse.y - l.mouse.y))
                let dx = abs((cat.x - l.x) - (rig.mouse.x - l.mouse.x))
                worst = max(worst, dHead, dx)
            }
            last = (rig.headTop, cat.x, rig.mouse)
            #expect(cat.player.name == "carry")
            #expect(abs(cat.tilt) <= Cat.maxTilt + 1e-9)
        }
        #expect(worst < 6, "he jumped \(worst) pt in one tick")
        #expect(cat.state == .dragged && cat.carryPhase == .held)
        // the cursor is at his grab point (to within the bit of sideways grab he keeps)
        let pivot = CGPoint(x: cat.x + cat.tiltPivot.x, y: cat.y + cat.tiltPivot.y)
        #expect(abs(pivot.y - rig.mouse.y) < 1)
        #expect(abs(pivot.x - rig.mouse.x) <= 10 * cat.sc + 1)
    }

    @Test("he swings when you move him and settles when you stop")
    func swings() {
        let rig = Rig().settled()
        let cat = rig.cat
        let start = CGPoint(x: cat.x, y: cat.y + 30)
        rig.carry(path: line(start, CGPoint(x: start.x, y: 500), ticks: 40), hold: 2)
        var biggest: CGFloat = 0
        var swayed = false
        #expect(cat.carryPhase == .held)
        let p = rig.mouse
        rig.move(along: line(p, CGPoint(x: p.x + 500, y: p.y), ticks: 25)) {
            biggest = max(biggest, abs(cat.tilt))
            swayed = swayed || cat.player.seq == Moves.carrySwing.frames
        }
        #expect(biggest > 0.05, "he barely swung (\(biggest) rad)")
        #expect(swayed)
        rig.run(4)
        #expect(abs(cat.tilt) < 0.01)
        #expect(cat.player.seq != Moves.carrySwing.frames)
    }

    @Test("let go, he falls and only plays the landing when he touches down; then he sits")
    func dropAndLand() {
        let rig = Rig().settled()
        let cat = rig.cat
        let start = CGPoint(x: cat.x, y: cat.y + 30)
        rig.carry(path: line(start, CGPoint(x: start.x, y: 600), ticks: 60), hold: 1.5)
        cat.endDrag()
        #expect(cat.state == .air)
        #expect(cat.player.name == "carry")
        var landedAt: CGFloat?
        rig.run(until: { cat.player.seq == Moves.carryLand.frames }, limit: 3) {
            if cat.state == .air { #expect(rig.lowestPixel >= 70 - 0.5, "he sank into the Dock while falling") }
        }
        landedAt = cat.y
        #expect(landedAt == 70)
        #expect(cat.state == .oneShot)
        rig.run(until: { cat.state == .idle }, limit: 4)
        #expect(cat.pose == .sitting)
        #expect(cat.player.name != "carry")
    }

    @Test("a throw keeps its momentum")
    func throwMomentum() {
        let rig = Rig().settled()
        let cat = rig.cat
        let start = CGPoint(x: 400, y: cat.y + 30)
        rig.cat.x = 400
        rig.carry(path: line(start, CGPoint(x: 400, y: 500), ticks: 30), hold: 1)
        rig.move(along: line(rig.mouse, CGPoint(x: 700, y: 520), ticks: 20))
        let releasedAt = cat.x
        cat.endDrag()
        rig.run(until: { cat.state != .air }, limit: 3)
        #expect(cat.x > releasedAt + 100, "he dropped straight down (\(cat.x - releasedAt) pt)")
    }

    @Test("carried sideways, he turns to face the way you move him, around where you hold him")
    func facesTheWayHeGoes() {
        let rig = Rig().settled()
        let cat = rig.cat
        cat.x = 700
        let start = CGPoint(x: 700, y: cat.y + 30)
        rig.carry(path: line(start, CGPoint(x: 700, y: 500), ticks: 30), hold: 1.5)
        for (dx, right) in [(-300, false), (300, true), (-300, false)] as [(CGFloat, Bool)] {
            let p = rig.mouse
            var worst: CGFloat = 0
            var last = cat.x - rig.mouse.x
            rig.move(along: line(p, CGPoint(x: p.x + dx, y: p.y), ticks: 30)) {
                // the cursor stays on the same spot of him: his offset from it barely changes,
                // or, as he turns, mirrors around it
                let rel = cat.x - rig.mouse.x
                worst = max(worst, min(abs(rel - last), abs(rel + last)))
                last = rel
            }
            #expect(cat.facingRight == right)
            #expect(worst < 3, "the hold point jumped \(worst) pt")
            rig.run(0.5)
        }
        // a quick wiggle doesn't flip him back and forth every tick
        var flips = 0
        var was = cat.facingRight
        let p = rig.mouse
        rig.move(along: (0..<30).map { i in CGPoint(x: p.x + (i % 4 < 2 ? 0 : 25), y: p.y) }) {
            if cat.facingRight != was { flips += 1; was = cat.facingRight }
        }
        #expect(flips <= 30 / Int(Cat.turnInterval * 60) + 1)
    }

    @Test("thrown, he faces the way he flies, and turns if he bounces off the screen edge")
    func thrownFacing() {
        let rig = Rig().settled()
        let cat = rig.cat
        cat.x = 700
        let start = CGPoint(x: 700, y: cat.y + 30)
        rig.carry(path: line(start, CGPoint(x: 700, y: 500), ticks: 30), hold: 1.5)
        rig.move(along: line(rig.mouse, CGPoint(x: 600, y: 520), ticks: 8))   // a flick to the left
        cat.endDrag()
        #expect(!cat.facingRight)
        rig.run(until: { cat.state != .air }, limit: 3)
        #expect(!cat.facingRight)
        // a hard throw into the right edge
        let s2 = CGPoint(x: cat.x, y: cat.y + 30)
        rig.carry(path: line(s2, CGPoint(x: 1300, y: 600), ticks: 40), hold: 0)
        rig.move(along: line(rig.mouse, CGPoint(x: 1420, y: 620), ticks: 4))
        cat.endDrag()
        #expect(cat.facingRight)
        var turned = false
        rig.run(until: { cat.state != .air }, limit: 4) { turned = turned || !cat.facingRight }
        #expect(turned, "he hit the edge facing it and didn't turn around")
    }

    @Test("after a hard throw he scampers on the way he was flying; a gentle one, he sits", arguments: [true, false])
    func runOn(hard: Bool) {
        let rig = Rig().settled()
        let cat = rig.cat
        cat.x = 400
        let start = CGPoint(x: 400, y: cat.y + 30)
        rig.carry(path: line(start, CGPoint(x: 400, y: 400), ticks: 30), hold: 1.5)
        // hard: 300 pt in 1/3 s (900 pt/s); gentle: 60 pt in 1/3 s (180 pt/s)
        rig.move(along: line(rig.mouse, CGPoint(x: 400 + (hard ? 300 : 60), y: 400), ticks: 20))
        cat.endDrag()
        rig.run(until: { cat.state != .air }, limit: 3)
        let landedX = cat.x
        #expect((abs(cat.landingVX) >= Cat.runOnSpeed) == hard)
        var ran = false
        rig.run(until: { cat.state == .idle }, limit: 6) {
            ran = ran || (cat.state == .move && cat.player.name == "run")
        }
        #expect(ran == hard)
        if hard {
            #expect(cat.x >= landedX + Cat.runOnDistance.lowerBound - 1)
            #expect(cat.facingRight)
        } else {
            #expect(abs(cat.x - landedX) < 1)
        }
    }

    @Test("he can't be pushed down into the Dock")
    func notThroughTheFloor() {
        let rig = Rig().settled()
        let cat = rig.cat
        let start = CGPoint(x: cat.x, y: cat.y + 30)
        rig.carry(path: line(start, CGPoint(x: start.x + 50, y: 5), ticks: 40), hold: 1) {
            #expect(cat.y >= 70)
        }
    }

    @Test("picked up in the middle of a belly roll")
    func pickedUpFromBellyRoll() {
        let rig = Rig().settled()
        let cat = rig.cat
        cat.cancelPlans()
        cat.bellyRoll()
        rig.run(until: { cat.state == .hold }, limit: 6)
        let start = CGPoint(x: cat.x, y: cat.y + 20)
        rig.carry(path: line(start, CGPoint(x: start.x, y: 400), ticks: 40), hold: 1)
        #expect(!cat.inBellyRoll)
        #expect(cat.state == .dragged && cat.player.name == "carry")
    }
}

@Suite("Belly roll")
@MainActor
struct BellyRollTests {
    @Test("rolls onto his back, stays 5-15 s, rolls back and sits up", arguments: [1, 2, 3] as [UInt64])
    func fullRoll(seed: UInt64) {
        let rig = Rig(seed: seed).settled()
        let cat = rig.cat
        cat.cancelPlans()
        cat.bellyRoll()
        #expect(rig.run(until: { cat.state == .hold && cat.inBellyRoll }, limit: 6))
        #expect(cat.player.name == "bellyroll" && cat.pose == .lying)
        let start = rig.clock.now
        rig.run(until: { cat.player.seq == Moves.bellyRollUp.frames }, limit: 20) {
            #expect(cat.y == 70)
            let shown = cat.player.seq[cat.player.pos]
            if cat.player.seq != Moves.bellyRollUp.frames {
                #expect((9...13).contains(shown), "frame \(shown + 1) while belly up")
            }
        }
        let lasted = rig.clock.now - start
        #expect(lasted >= 5 && lasted <= 15.2, "belly up for \(lasted) s")
        rig.run(until: { cat.state == .idle }, limit: 6)
        #expect(cat.pose == .sitting && !cat.inBellyRoll)
    }

    func shelfRig(width: CGFloat) -> Rig {
        // a window top at y 400, x 300...300+width; he sits on it near its right end
        let shelf = window(1, x: 300, y: 200, w: width, h: 200)
        let rig = Rig(windows: [shelf])
        let cat = rig.cat
        cat.x = 300 + width - 30
        cat.y = 400
        cat.refreshEnvironment()
        rig.run(1)
        return rig
    }

    @Test("near the end of a window he first moves over, so he never hangs off it")
    func awayFromEdges() throws {
        let rig = shelfRig(width: 400)
        let cat = rig.cat
        try #require(cat.y == 400, "he should be on the shelf")
        cat.cancelPlans()
        cat.bellyRoll()
        #expect(rig.run(until: { cat.state == .hold && cat.inBellyRoll }, limit: 10))
        #expect(cat.y == 400)
        let e = cat.bellyRollExtent(facingRight: cat.facingRight)
        #expect(cat.x - e.left >= 300 - 0.5 && cat.x + e.right <= 700 + 0.5)
    }

    @Test("on a window too short for it, he doesn't roll over")
    func noRoom() throws {
        // windows narrower than 160 pt aren't surfaces, but one in front can leave a short piece:
        // the window top at y 400 is cut to x 300...420 by the window in front, from x 420
        let shelf = window(1, x: 300, y: 200, w: 400, h: 200)
        let front = window(2, x: 420, y: 250, w: 400, h: 300)
        let rig = Rig(windows: [front, shelf])
        let cat = rig.cat
        cat.x = 360
        cat.y = 400
        cat.refreshEnvironment()
        rig.run(1)
        try #require(cat.y == 400, "he should be on the shelf")
        #expect(cat.bellyRollExtent(facingRight: true).left + cat.bellyRollExtent(facingRight: true).right > 120)
        #expect(cat.bellyRollSpot() == nil)
        cat.cancelPlans()
        cat.bellyRoll()
        rig.run(3)
        #expect(!cat.inBellyRoll && cat.player.name != "bellyroll")
    }

    @Test("petting him on his back: happy face, hearts, and he stays longer")
    func petting() {
        let rig = Rig().settled()
        let cat = rig.cat
        cat.cancelPlans()
        cat.bellyRoll()
        rig.run(until: { cat.state == .hold && cat.inBellyRoll }, limit: 6)
        cat.stateUntil = rig.clock.now + 1.5      // he was about to roll back
        let until = cat.stateUntil
        var happy = false
        var hearts = 0
        // stroke his belly back and forth
        for i in 0..<180 {
            rig.mouse = CGPoint(x: cat.x + CGFloat((i / 6) % 2 == 0 ? -15 : 15), y: cat.y + 18)
            rig.tick()
            happy = happy || cat.player.seq == Moves.bellyRollHappy.frames
            hearts = max(hearts, cat.particles.filter { $0.text == "♥" }.count)
        }
        #expect(happy)
        #expect(hearts >= 2)
        #expect(cat.stateUntil > until)
    }

    @Test("click his belly: the trap snaps shut")
    func bellyTrap() {
        let rig = Rig().settled()
        let cat = rig.cat
        cat.cancelPlans()
        cat.bellyRoll()
        rig.run(until: { cat.state == .hold && cat.inBellyRoll }, limit: 6)
        cat.handleClick()
        #expect(!cat.inBellyRoll)
        #expect(cat.player.seq == Moves.bellyRollUp.frames)
    }

    @Test("interrupted while still getting down, he gets back up the way he came")
    func interruptedEarly() {
        let rig = Rig().settled()
        let cat = rig.cat
        cat.cancelPlans()
        cat.bellyRoll()
        rig.run(until: { cat.player.name == "bellyroll" && cat.player.seq[cat.player.pos] == 3 }, limit: 6)
        cat.handleClick()
        #expect(cat.player.seq == Moves.bellyRollStandUp(from: 3).frames)
        #expect(cat.player.seq == [3, 2, 1, 0])
    }

    @Test("gentle clicks and petting make him likelier to roll over")
    func affection() {
        let rig = Rig().settled()
        let cat = rig.cat
        #expect(cat.affection == 0)
        cat.handleClick()
        #expect(cat.affection > 0)
        rig.run(1200)
        #expect(cat.affection == 0)
    }
}
