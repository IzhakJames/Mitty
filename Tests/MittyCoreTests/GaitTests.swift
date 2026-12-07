import CoreGraphics
import Testing
@testable import MittyCore

/// Walking and running: frames advance by distance (no skating), speed eases in and out.
@MainActor
struct GaitTests {
    /// Sends him from x 300 to `to` along the Dock and records (x, frame index) each tick in the gait.
    func trip(run: Bool, to tx: CGFloat, dt: Double = 1.0 / 60) -> (rig: Rig, samples: [(x: CGFloat, frame: Int, speed: CGFloat)]) {
        let rig = Rig(dt: dt)
        rig.park(at: CGPoint(x: 300, y: 70))
        rig.cat.goTo(tx, run: run)
        var s: [(CGFloat, Int, CGFloat)] = []
        _ = rig.run(until: { rig.cat.state == .idle && !s.isEmpty }, limit: 30) {
            if rig.cat.state == .move { s.append((rig.cat.x, rig.cat.player.pos, rig.cat.gaitSpeed)) }
        }
        return (rig, s)
    }

    @Test(arguments: [false, true], [1.0 / 60, 1.0 / 30])
    func noSkating(run: Bool, dt: Double) {
        let (rig, s) = trip(run: run, to: 1100, dt: dt)
        #expect(abs(rig.cat.x - 1100) < 0.5)
        let stride = rig.cat.lib[run ? "run" : "walk"].stride * rig.cat.sc
        // distance travelled per frame shown, over whole frames
        var changes: [CGFloat] = []
        for i in 1..<s.count where s[i].frame != s[i - 1].frame { changes.append(s[i].x) }
        #expect(changes.count > 5)
        for i in 1..<changes.count {
            let d = changes[i] - changes[i - 1]
            // one stride per frame, give or take one tick's travel
            let slack = (run ? rig.cat.runSpeed : rig.cat.walkSpeed) * CGFloat(dt) + 0.01
            #expect(abs(d - stride) <= slack, "frame \(i): moved \(d), stride \(stride)")
        }
    }

    @Test(arguments: [false, true])
    func easesInAndOut(run: Bool) {
        let (rig, s) = trip(run: run, to: 1100)
        let cruise = run ? rig.cat.runSpeed : rig.cat.walkSpeed
        let first = s.prefix(3).map(\.speed).max() ?? 0
        #expect(first < cruise * 0.4, "starts slow")
        #expect(s.map(\.speed).max()! >= cruise - 0.01, "reaches full speed")
        let i = s.firstIndex { $0.speed >= cruise - 0.01 }!
        let rampTime = Double(i) / 60
        #expect(rampTime > 0.15 && rampTime < 0.35, "ramp \(rampTime) s")
        // slowing at the end: the last ticks are well under cruise speed
        #expect(s.suffix(3).map(\.speed).max()! < cruise * 0.5, "slows to a stop")
        // never jumps in speed
        for k in 1..<s.count {
            #expect(abs(s[k].speed - s[k - 1].speed) <= cruise / 0.25 / 60 + Cat.minGaitSpeed * rig.cat.sc + 0.01)
        }
    }

    @Test func shortHopStillArrives() {
        let (rig, _) = trip(run: false, to: 310)
        #expect(abs(rig.cat.x - 310) < 0.5)
    }
}

/// Turning round: never a flip mid-stride.
@MainActor
struct TurnTests {
    /// Checks every tick that he only changes direction while looking at you (sit index 1).
    @MainActor final class FlipWatch {
        let rig: Rig
        var last: Bool
        var flips = 0
        init(_ rig: Rig) { self.rig = rig; last = rig.cat.facingRight }
        func check() {
            let c = rig.cat
            guard c.facingRight != last else { return }
            last = c.facingRight
            guard c.state == .move || c.state == .chase else { return }
            #expect(c.player.name == "sit" && c.player.seq[c.player.pos] == 1, "flipped on \(c.player.name)")
            flips += 1
        }
    }

    @Test(arguments: [false, true])
    func turnsWhileMoving(run: Bool) {
        let rig = Rig()
        rig.park(at: CGPoint(x: 400, y: 70))
        rig.cat.facingRight = true
        rig.cat.goTo(1100, run: run)
        rig.run(1.0)
        #expect(rig.cat.state == .move && rig.cat.gaitSpeed > 0)
        let x0 = rig.cat.x
        rig.cat.moveTarget = 200                       // changes his mind mid-stride
        let w = FlipWatch(rig)
        var maxX = x0
        _ = rig.run(until: { rig.cat.state == .idle }, limit: 30) {
            w.check()
            if rig.cat.state == .move { maxX = max(maxX, rig.cat.x) }
        }
        #expect(abs(rig.cat.x - 200) < 0.5)
        #expect(w.flips == 1)
        #expect(maxX > x0 + 2, "slid to a stop rather than stopping dead")
    }

    @Test func turnsBeforeSettingOff() {
        let rig = Rig()
        rig.park(at: CGPoint(x: 800, y: 70))
        rig.cat.facingRight = true
        let w = FlipWatch(rig)
        rig.cat.goTo(300, run: false)
        _ = rig.run(until: { rig.cat.state == .idle }, limit: 30, check: w.check)
        #expect(abs(rig.cat.x - 300) < 0.5)
        #expect(w.flips == 1)
    }

    @Test func chaseTurnsToo() {
        let rig = Rig(mouse: CGPoint(x: 1200, y: 500))
        rig.park(at: CGPoint(x: 600, y: 70))
        rig.cat.facingRight = true
        rig.cat.startChase(duration: 20)
        let w = FlipWatch(rig)
        rig.run(1.0, check: w.check)
        rig.mouse = CGPoint(x: 100, y: 500)             // cursor goes the other way
        rig.run(3.0, check: w.check)
        #expect(w.flips >= 1)
        #expect(rig.cat.x < 600)
    }
}
