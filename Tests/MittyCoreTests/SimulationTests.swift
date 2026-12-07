import CoreGraphics
import Foundation
import Testing
@testable import MittyCore

/// A 1920 × 1080 display to the right of the laptop, without a Dock (its menu bar is 25 pt).
let rightDisplay = ScreenInfo(frame: CGRect(x: 1440, y: 0, width: 1920, height: 1080),
                              visibleFrame: CGRect(x: 1440, y: 0, width: 1920, height: 1055))

@Suite("Watchdog and long runs")
@MainActor
struct SimulationTests {
    @Test("a time step that isn't a positive number is ignored")
    func badSteps() {
        let rig = Rig().settled()
        let cat = rig.cat
        let before = (cat.x, cat.y, cat.activeTime)
        for dt in [Double.nan, .infinity, -.infinity, 0, -1, -0.0] { cat.tick(dt: dt, input: CatInput(mouse: rig.mouse)) }
        cat.tick(dt: 1.0 / 60, input: CatInput(mouse: CGPoint(x: CGFloat.nan, y: .infinity)))
        #expect(cat.x == before.0 && cat.y == before.1)
        #expect(cat.activeTime == before.2 + 1.0 / 60)
        rig.run(1)
        #expect(cat.x.isFinite && cat.y.isFinite)
    }

    @Test("a position that isn't a number is caught at once and he's summoned")
    func notANumber() {
        let rig = Rig().settled()
        let cat = rig.cat
        cat.x = .nan
        rig.tick()
        #expect(cat.recoveries.count == 1)
        #expect(cat.x.isFinite && cat.y.isFinite && cat.state == .air)
        #expect(rig.run(until: { cat.state != .air }, limit: 3))
        #expect(cat.y == 70)
    }

    @Test("stuck in one state for over two minutes, he's settled afresh")
    func stuck() {
        let rig = Rig().settled()
        let cat = rig.cat
        cat.cancelPlans()
        cat.state = .hold
        cat.stateUntil = .infinity        // a plan that never ends
        #expect(!rig.run(until: { !cat.recoveries.isEmpty }, limit: 115))
        #expect(rig.run(until: { !cat.recoveries.isEmpty }, limit: 10))
        #expect(cat.recoveries.first?.hasPrefix("stuck in hold") == true)
        #expect(rig.run(until: { cat.state == .idle }, limit: 3))
    }

    @Test("asleep, or while you play with him, isn't stuck")
    func notStuck() {
        let rig = Rig().settled()
        let cat = rig.cat
        cat.cancelPlans()
        cat.state = .hold
        cat.stateUntil = .infinity
        for _ in 0..<5 {                  // a click now and then for 4 minutes
            rig.run(50)
            cat.lastInteraction = rig.clock.now
        }
        #expect(cat.recoveries.isEmpty)
    }

    @Test("unplugging the display he's on brings him back to the laptop", arguments: [false, true])
    func displayUnplugged(midJump: Bool) throws {
        let rig = Rig(mouse: CGPoint(x: 2400, y: 900))
        rig.desktop.screens = [laptop, rightDisplay]
        let cat = rig.cat
        rig.park(at: CGPoint(x: 2400, y: 0))
        try #require(cat.x > 1500 && cat.y == 0, "he should start on the right display, is at (\(cat.x), \(cat.y))")
        if midJump {
            cat.jump(toX: 2900, y: 0, apex: 80)
            try #require(rig.run(until: { cat.state == .air }, limit: 1))
            rig.run(0.1)
        }
        rig.desktop.screens = [laptop]
        rig.mouse = CGPoint(x: 1200, y: 600)     // macOS moves the cursor to a display that's left
        cat.refreshEnvironment()                // what the app does when displays change
        #expect(rig.run(until: { cat.state != .air && cat.x < 1440 && cat.y == 70 }, limit: 3),
                "he's at (\(cat.x), \(cat.y)), \(cat.state)")
        rig.run(5) { #expect(cat.x < 1440 && cat.y >= 70) }
    }

    /// One fuzz scenario: random cursor moves, clicks, petting, drags and throws, windows
    /// opening, moving and closing, a second display plugged in and out, and ragged time
    /// steps (dropped frames, the Mac sleeping, zero, negative and NaN), for `hours` of his time.
    @Test("hours of random use: he never breaks, and is never lost for long (24 h for the first seed)",
          arguments: [1, 2, 3] as [UInt64])
    func fuzz(seed: UInt64) {
        var r = RandomSource.seeded(seed &* 7919)
        let rig = Rig(seed: seed)
        let cat = rig.cat
        let hours = seed == 1 ? 24.0 : 6.0
        var lostFor = 0.0, worstLost = 0.0, ticks = 0
        var plugged = false
        var holding = false

        func onScreen() -> Bool {
            let p = CGPoint(x: cat.x, y: cat.y + 20 * cat.sc)
            guard let s = rig.desktop.screens.first(where: { $0.frame.insetBy(dx: -2, dy: -2).contains(p) }) else { return false }
            return cat.y >= s.visibleFrame.minY - 40 * cat.sc
        }
        func randomPoint() -> CGPoint {
            let maxX: CGFloat = plugged ? 3360 : 1440
            return CGPoint(x: CGFloat.random(in: 0..<maxX, using: &r), y: CGFloat.random(in: 0..<900, using: &r))
        }

        while cat.activeTime < hours * 3600 {
            ticks += 1
            // ragged time steps
            let roll = Double.random(in: 0..<1, using: &r)
            let dt: Double = switch roll {
            case ..<0.55: 1.0 / 60
            case ..<0.85: Double.random(in: 1.0 / 60...0.1, using: &r)
            case ..<0.995: Double.random(in: 0.1...0.5, using: &r)
            case ..<0.997: Double.random(in: 2...600, using: &r)          // asleep, or a stall
            case ..<0.998: 0
            case ..<0.999: -Double.random(in: 0...1, using: &r)
            default: .nan
            }

            // what the user does
            let u = Double.random(in: 0..<1, using: &r)
            if holding {
                if u < 0.04 {
                    cat.endDrag(); holding = false
                } else {
                    let jerk: CGFloat = u < 0.2 ? 80 : 10
                    rig.mouse = CGPoint(x: rig.mouse.x + CGFloat.random(in: -jerk...jerk, using: &r),
                                        y: rig.mouse.y + CGFloat.random(in: -jerk...jerk, using: &r))
                    cat.drag(to: rig.mouse)
                }
            } else if u < 0.002, cat.state != .air {
                rig.mouse = CGPoint(x: cat.x, y: cat.y + 30)            // press on him and carry
                cat.beginDrag(from: rig.mouse); holding = true
            } else if u < 0.004 {
                rig.mouse = CGPoint(x: cat.x, y: cat.y + 30); cat.handleClick()
            } else if u < 0.03 {                                      // stroke him
                rig.mouse = CGPoint(x: cat.x + CGFloat.random(in: -20...20, using: &r), y: cat.y + 35)
            } else if u < 0.035 {
                rig.mouse = randomPoint()
            } else if u < 0.0352 {
                cat.summon()
            } else if u < 0.0354 {
                cat.followCursor.toggle()
            } else if u < 0.0356 {
                cat.goSleep()
            } else if u < 0.0362 {                                    // windows come and go
                rig.desktop.windowList = (0..<Int.random(in: 0...4, using: &r)).map { i in
                    let p = randomPoint()
                    return window(i + 1, x: p.x, y: p.y, w: CGFloat.random(in: 150...900, using: &r),
                                  h: CGFloat.random(in: 90...600, using: &r))
                }
            } else if u < 0.03625 {                                   // a display plugged in or out
                plugged.toggle()
                rig.desktop.screens = plugged ? [laptop, rightDisplay] : [laptop]
                if !plugged && rig.mouse.x >= 1440 { rig.mouse = CGPoint(x: 1000, y: 500) }
                cat.refreshEnvironment()
            }

            if dt.isFinite && dt > 0 { rig.clock.advance(by: dt) }
            cat.tick(dt: dt, input: CatInput(mouse: rig.mouse))

            #expect(cat.x.isFinite && cat.y.isFinite && cat.tilt.isFinite, "not a number after \(ticks) ticks")
            if !cat.x.isFinite || !cat.y.isFinite { return }
            let step = dt.isFinite && dt > 0 ? min(dt, 1) : 0
            lostFor = onScreen() || holding ? 0 : lostFor + step
            worstLost = max(worstLost, lostFor)
        }
        #expect(worstLost <= Cat.lostLimit + 1, "off screen for \(worstLost) s")
        #expect(!cat.recoveries.contains { $0.contains("number") }, "\(cat.recoveries)")
        #expect(cat.poseViolations.isEmpty, "\(cat.poseViolations)")
        #expect(cat.poseChanges > 50)
        print("fuzz seed \(seed): \(ticks) ticks, longest off screen \(String(format: "%.2f", worstLost)) s, rescues: \(cat.recoveries), pose changes: \(cat.poseChanges)")
    }
}
