import CoreGraphics
@testable import MittyCore

/// Mitty on the made-up laptop, driven tick by tick with a cursor you move.
@MainActor
final class Rig {
    let cat: Cat
    let clock = ManualClock()
    /// The made-up desktop: change `windowList` to move or close windows.
    let desktop: FakeWorldSource
    var mouse: CGPoint
    /// Seconds per tick (the app runs at 60 Hz).
    let dt: Double

    init(seed: UInt64 = 7, windows: [WindowInfo] = [], mouse: CGPoint = CGPoint(x: 100, y: 820), dt: Double = 1.0 / 60) {
        self.mouse = mouse
        self.dt = dt
        desktop = FakeWorldSource(screens: [laptop], windows: windows)
        let world = World(source: desktop, ownPID: 99)
        cat = Cat(lib: TestSupport.library, scale: 0.85, world: world, clock: clock, rng: .seeded(seed), mouse: mouse)
    }

    func tick() {
        clock.advance(by: dt)
        cat.tick(dt: dt, input: CatInput(mouse: mouse))
    }

    func run(_ seconds: Double, check: () -> Void = {}) {
        for _ in 0..<Int((seconds / dt).rounded()) { tick(); check() }
    }

    /// Runs until `done` (at most `limit` seconds); returns whether it happened.
    @discardableResult
    func run(until done: () -> Bool, limit: Double, check: () -> Void = {}) -> Bool {
        for _ in 0..<Int((limit / dt).rounded()) {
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
