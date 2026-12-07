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
