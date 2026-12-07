import CoreGraphics
import Testing
@testable import MittyCore

/// A window whose top edge (y 300, x 300...1100) he can stand on, above the Dock (y 70).
let shelf = window(1, x: 300, y: 100, w: 800, h: 200)

@MainActor
extension Rig {
    /// Puts him at `p`, standing on whatever is there, sitting still for a long while.
    func park(at p: CGPoint) {
        cat.cancelPlans()
        cat.x = p.x
        cat.y = p.y
        cat.refreshEnvironment()
        cat.fall(withVX: 0)
        run(until: { cat.state != .air }, limit: 2)
        cat.cancelPlans()
        cat.sitIdle(600)
        run(until: { cat.state == .idle }, limit: 2)
    }
}

struct JumpCase: CustomTestStringConvertible, Sendable {
    let from: CGPoint
    let to: CGPoint
    let apex: CGFloat         // above the higher end, in points at scale 1
    var testDescription: String { "(\(Int(from.x)), \(Int(from.y))) → (\(Int(to.x)), \(Int(to.y))), apex \(Int(apex))" }

    static let all: [JumpCase] = {
        var c: [JumpCase] = []
        // along the Dock, under the window (too low to reach it)
        for dx: CGFloat in [-400, -150, -40, 0, 40, 150, 400] {
            for apex: CGFloat in [26, 45] {
                c.append(JumpCase(from: CGPoint(x: 700, y: 70), to: CGPoint(x: 700 + dx, y: 70), apex: apex))
            }
        }
        // up onto the window, from either side
        c.append(JumpCase(from: CGPoint(x: 150, y: 70), to: CGPoint(x: 450, y: 300), apex: 45))
        c.append(JumpCase(from: CGPoint(x: 1250, y: 70), to: CGPoint(x: 900, y: 300), apex: 45))
        c.append(JumpCase(from: CGPoint(x: 220, y: 70), to: CGPoint(x: 340, y: 300), apex: 30))
        // down off it, and along it
        c.append(JumpCase(from: CGPoint(x: 1000, y: 300), to: CGPoint(x: 1300, y: 70), apex: 45))
        c.append(JumpCase(from: CGPoint(x: 400, y: 300), to: CGPoint(x: 120, y: 70), apex: 30))
        c.append(JumpCase(from: CGPoint(x: 500, y: 300), to: CGPoint(x: 800, y: 300), apex: 45))
        return c
    }()
}

@Suite("Physics")
@MainActor
struct PhysicsTests {
    @Test("a jump lands within 2 pt of where he aimed, at 60 and 30 ticks a second",
          arguments: JumpCase.all, [1.0 / 60, 1.0 / 30])
    func jumpAccuracy(c: JumpCase, dt: Double) throws {
        let rig = Rig(windows: [shelf], dt: dt)
        let cat = rig.cat
        rig.park(at: c.from)
        try #require(cat.y == c.from.y, "he should start at y \(c.from.y), is at \(cat.y)")
        var landed: CGPoint?
        cat.jump(toX: c.to.x, y: c.to.y, apex: c.apex * cat.sc) { landed = CGPoint(x: cat.x, y: cat.y) }
        rig.run(until: { landed != nil }, limit: 4)
        let at = try #require(landed, "he never landed")
        #expect(abs(at.x - c.to.x) <= 2, "landed at x \(at.x)")
        #expect(at.y == c.to.y, "landed at y \(at.y)")
    }

    @Test("falling from any height lands on the Dock, never below it",
          arguments: [100, 400, 800] as [CGFloat], [1.0 / 60, 1.0 / 30, 0.05])
    func falls(from height: CGFloat, dt: Double) {
        let rig = Rig(dt: dt)
        let cat = rig.cat
        rig.park(at: CGPoint(x: 700, y: 70))
        cat.y = height
        cat.fall(withVX: 0)
        let landed = rig.run(until: { cat.state != .air }, limit: 5) {
            #expect(cat.y >= 70, "he went through the Dock: y \(cat.y)")
        }
        #expect(landed)
        #expect(cat.y == 70)
    }

    @Test("a throw is capped at 1100 pt/s")
    func throwCap() {
        let rig = Rig()
        let cat = rig.cat
        rig.park(at: CGPoint(x: 700, y: 70))
        let start = CGPoint(x: 700, y: 100)
        rig.carry(path: line(start, CGPoint(x: 700, y: 400), ticks: 30), hold: 1)
        rig.move(along: line(rig.mouse, CGPoint(x: 1400, y: 900), ticks: 3))   // a 700 pt yank in 1/20 s
        cat.endDrag()
        #expect(abs(cat.vx) <= 1100 && abs(cat.vy) <= 1100)
        #expect(cat.vx > 0 && cat.vy > 0)
    }

    @Test("thrown at a wall, he bounces off it and stays on screen; thrown up, he stops at the menu bar")
    func wallsAndCeiling() {
        let rig = Rig()
        let cat = rig.cat
        rig.park(at: CGPoint(x: 300, y: 70))
        rig.carry(path: line(CGPoint(x: 300, y: 100), CGPoint(x: 300, y: 400), ticks: 30), hold: 1)
        rig.move(along: line(rig.mouse, CGPoint(x: 100, y: 420), ticks: 8))
        cat.endDrag()
        #expect(cat.vx < -500)
        var bounced = false
        rig.run(until: { cat.state != .air }, limit: 4) {
            #expect(cat.x >= cat.margin - 0.001, "through the left edge: x \(cat.x)")
            bounced = bounced || (cat.state == .air && cat.vx > 0)
        }
        #expect(bounced)

        rig.park(at: CGPoint(x: 700, y: 70))
        rig.carry(path: line(CGPoint(x: 700, y: 100), CGPoint(x: 700, y: 700), ticks: 20), hold: 0)
        rig.move(along: line(rig.mouse, CGPoint(x: 700, y: 860), ticks: 8))
        cat.endDrag()
        #expect(cat.vy > 500)
        rig.run(until: { cat.state != .air }, limit: 4) {
            #expect(cat.y <= 875 - 95 * cat.sc + 0.001, "up into the menu bar: y \(cat.y)")
        }
    }

    @Test("when the window he's on moves up or down, he rides along")
    func ridesAlong() throws {
        let rig = Rig(windows: [shelf])
        let cat = rig.cat
        rig.park(at: CGPoint(x: 700, y: 300))
        try #require(cat.y == 300)
        for top: CGFloat in [340, 260, 300] {
            // moved without the mouse (by its app): he catches up at the next read, ≤ 1 s
            // (dragged windows are read 10 times a second: PacingTests.ridesDraggedWindow)
            rig.desktop.windowList = [window(1, x: 300, y: top - 200, w: 800, h: 200)]
            rig.run(1.1)
            #expect(cat.y == top)
            #expect(cat.state == .idle)
        }
    }

    @Test("when the window he's on closes, he falls and lands on the Dock")
    func windowCloses() throws {
        let rig = Rig(windows: [shelf])
        let cat = rig.cat
        rig.park(at: CGPoint(x: 700, y: 300))
        try #require(cat.y == 300)
        rig.desktop.windowList = []
        #expect(rig.run(until: { cat.state == .air }, limit: 1))
        #expect(rig.run(until: { cat.state != .air }, limit: 2))
        #expect(cat.y == 70)
    }

    @Test("a huge time step (the Mac waking from sleep) keeps him on screen")
    func hugeStep() {
        for airborne in [false, true] {
            let rig = Rig(windows: [shelf])
            let cat = rig.cat
            rig.park(at: CGPoint(x: 700, y: 300))
            if airborne { cat.jump(toX: 1250, y: 70, apex: 40) ; rig.run(0.4) }
            rig.clock.advance(by: 30)
            cat.tick(dt: 30, input: CatInput(mouse: rig.mouse))
            rig.run(1)
            #expect(cat.x.isFinite && cat.y.isFinite)
            #expect(cat.x >= 0 && cat.x <= 1440)
            #expect(cat.y >= 70 && cat.y <= 875)
        }
    }
}

/// Take-off and landing weight (P2.6 part 4).
@MainActor
struct JumpWeightTests {
    @Test func crouchGrowsWithHeight() {
        #expect(Cat.crouchTime(height: 20, sc: 1) == 0.1)
        #expect(Cat.crouchTime(height: 400, sc: 1) == 0.25)
        #expect(Cat.crouchTime(height: 100, sc: 1) < Cat.crouchTime(height: 200, sc: 1))
    }

    @Test func longFallsLandHeavier() {
        #expect(Cat.landingTimes(drop: 30, sc: 1) == [0.08, 0.08])
        let heavy = Cat.landingTimes(drop: 600, sc: 1)
        #expect(heavy[0] > 0.25 && heavy[1] > 0.08)
    }

    /// Dropped from high up he holds the squash frame longer than after a hop.
    @Test func realLanding() {
        func squashTime(dropFrom height: CGFloat) -> Double {
            let rig = Rig()
            rig.park(at: CGPoint(x: 700, y: 70))
            rig.cat.cancelPlans()
            rig.cat.x = 700
            rig.cat.y = 70 + height
            rig.cat.fall(withVX: 0)
            _ = rig.run(until: { rig.cat.state != .air }, limit: 3)
            var t = 0.0
            while rig.cat.player.name == "jump" && rig.cat.player.seq[rig.cat.player.pos] == 4 && t < 2 {
                rig.tick()
                t += rig.dt
            }
            return t
        }
        let hop = squashTime(dropFrom: 20)
        let fall = squashTime(dropFrom: 500)
        #expect(fall > hop + 0.1, "hop \(hop) s, fall \(fall) s")
    }
}
