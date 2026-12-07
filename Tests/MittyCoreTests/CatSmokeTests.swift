import CoreGraphics
import Testing
@testable import MittyCore

/// Mitty running headless: a made-up desktop, a manual clock and seeded randomness.
@Suite("Cat, headless")
@MainActor
struct CatSmokeTests {
    func makeCat(seed: UInt64, windows: [WindowInfo] = []) -> (Cat, ManualClock) {
        let clock = ManualClock()
        let world = World(source: FakeWorldSource(screens: [laptop], windows: windows), ownPID: 99)
        let cat = Cat(lib: TestSupport.library, scale: 0.85, world: world, clock: clock,
                      rng: .seeded(seed), mouse: CGPoint(x: 700, y: 400))
        return (cat, clock)
    }

    /// Runs him for `seconds` at 60 Hz with the cursor parked at `mouse`.
    func run(_ cat: Cat, _ clock: ManualClock, seconds: Double, mouse: CGPoint = CGPoint(x: 700, y: 400),
             check: (Cat) -> Void = { _ in }) {
        let dt = 1.0 / 60
        for _ in 0..<Int(seconds * 60) {
            clock.advance(by: dt)
            cat.tick(dt: dt, input: CatInput(mouse: mouse))
            check(cat)
        }
    }

    @Test("he drops in from the top and lands on the Dock")
    func dropsAndLands() {
        let (cat, clock) = makeCat(seed: 1)
        #expect(cat.state == .air)
        #expect(cat.y > 700)
        run(cat, clock, seconds: 2)
        #expect(cat.state != .air)
        #expect(cat.y == 70)                    // the top of the Dock
    }

    @Test("ten simulated minutes: always on screen, never below the floor", arguments: [1, 2, 3] as [UInt64])
    func tenMinutes(seed: UInt64) {
        let shelf = window(1, x: 300, y: 200, w: 500, h: 300)    // a window top at y 500 to perch on
        let (cat, clock) = makeCat(seed: seed, windows: [shelf])
        var states = Set<String>()
        run(cat, clock, seconds: 600) { c in
            #expect(c.x.isFinite && c.y.isFinite)
            #expect(c.x >= 0 && c.x <= 1440)
            #expect(c.y >= 70 - 0.001)
            states.insert("\(c.state)")
        }
        #expect(states.count >= 3, "he only did \(states.sorted())")
    }

    @Test("the same seed replays exactly the same")
    func repeatable() {
        func trace(_ seed: UInt64) -> [CGFloat] {
            let (cat, clock) = makeCat(seed: seed)
            var xs: [CGFloat] = []
            run(cat, clock, seconds: 120) { xs.append($0.x) }
            return xs
        }
        #expect(trace(42) == trace(42))
        #expect(trace(42) != trace(43))
    }
}
