import CoreGraphics
import Testing
@testable import MittyCore

@MainActor
extension Rig {
    /// Ticks as the app does: every 1/60 or 1/30 s while he moves, else when he says he's next due.
    /// Returns how many ticks it took.
    @discardableResult
    func runPaced(_ seconds: Double, check: () -> Void = {}) -> Int {
        var t = 0.0, ticks = 0
        while t < seconds {
            let d: Double = switch cat.pace {
            case .fast: 1.0 / 60
            case .smooth: 1.0 / 30
            case .calm(let d): d
            }
            clock.advance(by: d)
            cat.tick(dt: d, input: CatInput(mouse: mouse))
            t += d
            ticks += 1
            check()
        }
        return ticks
    }
}

@Suite("Pacing")
@MainActor
struct PacingTests {
    @Test("flying, carried and running tick every frame; walking at 30 Hz")
    func moving() {
        let rig = Rig()
        let cat = rig.cat
        #expect(cat.state == .air && cat.pace == .fast)
        rig.park(at: CGPoint(x: 700, y: 70))
        cat.goTo(1100, run: false)
        rig.run(until: { cat.state == .move }, limit: 2)
        #expect(cat.pace == .smooth)
        cat.goTo(300, run: true)
        rig.run(until: { cat.state == .move && cat.moveRun }, limit: 2)
        #expect(cat.pace == .fast)
        rig.carry(path: line(CGPoint(x: cat.x, y: 100), CGPoint(x: cat.x, y: 300), ticks: 10))
        #expect(cat.pace == .fast)
    }

    @Test("sitting still, he's next due when his frame changes, at most half a second away")
    func calm() throws {
        let rig = Rig()
        let cat = rig.cat
        rig.park(at: CGPoint(x: 700, y: 70))
        rig.run(0.5)
        guard case .calm(let d) = cat.pace else { Issue.record("not calm: \(cat.pace)"); return }
        #expect(d >= 1.0 / 60 && d <= Cat.maxCalmDelay)
        #expect(d <= cat.player.timeToNextFrame + 1e-9)
    }

    @Test("the cursor over him (petting) ticks at 30 Hz")
    func petting() {
        let rig = Rig()
        let cat = rig.cat
        rig.park(at: CGPoint(x: 700, y: 70))
        rig.mouse = CGPoint(x: cat.x, y: cat.y + 30 * cat.sc)
        rig.tick()
        #expect(cat.pace == .smooth)
    }

    @Test("ticked only when due for an hour, he still sleeps, walks and sits, and stays on screen",
          arguments: [1, 2] as [UInt64])
    func pacedHour(seed: UInt64) {
        let rig = Rig(seed: seed, mouse: CGPoint(x: 1400, y: 870))   // cursor parked in a corner
        let cat = rig.cat
        var seen = Set<String>()
        let ticks = rig.runPaced(3600) {
            seen.insert(String(describing: cat.state))
            #expect(cat.x >= 0 && cat.x <= 1440 && cat.y >= 70, "lost at (\(cat.x), \(cat.y))")
        }
        #expect(seen.isSuperset(of: ["idle", "move", "sleep"]), "\(seen)")
        #expect(cat.recoveries.isEmpty, "\(cat.recoveries)")
        // 60 Hz would be 216 000 ticks
        #expect(ticks < 100_000, "\(ticks) ticks")
        print("paced hour, seed \(seed): \(ticks) ticks (\(String(format: "%.1f", Double(ticks) / 3600)) per second), states \(seen.sorted())")
    }
}
