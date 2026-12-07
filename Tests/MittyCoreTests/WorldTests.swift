import CoreGraphics
import Testing
@testable import MittyCore

/// A made-up desktop.
@MainActor
final class FakeWorldSource: WorldSource {
    var screens: [ScreenInfo]
    var mainScreen: ScreenInfo?
    var windowList: [WindowInfo]
    /// How many times the window list has been read (the costly call in the app).
    var reads = 0
    init(screens: [ScreenInfo], main: ScreenInfo? = nil, windows: [WindowInfo] = []) {
        self.screens = screens
        self.mainScreen = main
        self.windowList = windows
    }
    func windows() -> [WindowInfo] { reads += 1; return windowList }
}

/// A 1440 × 900 display with a 70 pt Dock at the bottom and a 25 pt menu bar.
let laptop = ScreenInfo(frame: CGRect(x: 0, y: 0, width: 1440, height: 900),
                        visibleFrame: CGRect(x: 0, y: 70, width: 1440, height: 805))

/// A window given in Cocoa coordinates (y up) on a display `primaryHeight` tall, converted
/// to the window server's coordinates (y down from the top of the first display).
func window(_ n: Int, x: CGFloat, y: CGFloat, w: CGFloat, h: CGFloat, primaryHeight: CGFloat = 900,
            pid: Int32? = 1, layer: Int? = 0, alpha: Double? = 1) -> WindowInfo {
    WindowInfo(number: n, ownerPID: pid, layer: layer, alpha: alpha,
               bounds: CGRect(x: x, y: primaryHeight - (y + h), width: w, height: h))
}

@Suite("Window top edges")
struct SurfaceTests {
    let catHeight: CGFloat = 80
    let ownPID: Int32 = 99

    func surfaces(_ windows: [WindowInfo]) -> [Surface] {
        World.surfaces(windows: windows, primaryHeight: 900, floorY: 70, minX: 0, maxX: 1440,
                       ceiling: 875, catHeight: catHeight, ownPID: ownPID)
    }

    @Test("a window's top edge becomes a surface, flipped to Cocoa coordinates")
    func singleWindow() {
        let s = surfaces([window(7, x: 100, y: 300, w: 400, h: 300)])
        #expect(s == [Surface(id: 7, minX: 100, maxX: 500, y: 600)])
    }

    @Test("edges are clipped to the screen")
    func clipped() {
        let s = surfaces([window(1, x: -50, y: 300, w: 400, h: 300)])
        #expect(s == [Surface(id: 1, minX: 0, maxX: 350, y: 600)])
    }

    @Test("a window in front cuts the edge behind it into two")
    func occludedMiddle() {
        let front = window(1, x: 250, y: 200, w: 200, h: 450)        // covers x 250…450 above y 600
        let back = window(2, x: 100, y: 300, w: 500, h: 300)
        let s = surfaces([front, back]).filter { $0.id == 2 }
        #expect(s == [Surface(id: 2, minX: 100, maxX: 250, y: 600), Surface(id: 2, minX: 450, maxX: 600, y: 600)])
    }

    @Test("a fully covered edge disappears; leftover pieces under 70 pt are dropped")
    func covered() {
        let front = window(1, x: 0, y: 200, w: 1000, h: 500)
        let back = window(2, x: 100, y: 300, w: 400, h: 300)
        #expect(surfaces([front, back]).filter { $0.id == 2 }.isEmpty)
        let partly = window(3, x: 160, y: 200, w: 500, h: 500)      // leaves only x 100…160 (60 pt)
        #expect(surfaces([partly, back]).filter { $0.id == 2 }.isEmpty)
    }

    @Test("windows in front only cut if they reach the space just above the edge")
    func occlusionBand() {
        let back = window(2, x: 100, y: 300, w: 400, h: 300)        // top at 600
        let highAbove = window(1, x: 0, y: 600 + 0.6 * catHeight, w: 1000, h: 200)   // starts above his reach
        let below = window(3, x: 0, y: 100, w: 1000, h: 501)        // ends at 601: not above the edge
        #expect(surfaces([highAbove, back]).contains { $0.id == 2 })
        #expect(surfaces([below, back]).contains { $0.id == 2 })
        let justAbove = window(4, x: 0, y: 100, w: 1000, h: 502)     // ends at 602: covers it
        #expect(!surfaces([justAbove, back]).contains { $0.id == 2 })
    }

    @Test("edges too close to the floor or too close to the menu bar are skipped")
    func heightLimits() {
        #expect(surfaces([window(1, x: 0, y: 0, w: 500, h: 130)]).isEmpty)                    // top 130 = floor + 60
        #expect(!surfaces([window(1, x: 0, y: 0, w: 500, h: 131)]).isEmpty)
        #expect(surfaces([window(1, x: 0, y: 500, w: 500, h: 295)]).isEmpty)                  // top 795 = ceiling - cat
        #expect(!surfaces([window(1, x: 0, y: 500, w: 500, h: 294)]).isEmpty)
    }

    @Test("ignored windows: other layers, ours, nearly transparent, too small, no bounds")
    func filters() {
        func kept(_ w: WindowInfo) -> Bool { !surfaces([w]).isEmpty }
        let ok = window(1, x: 100, y: 300, w: 400, h: 300)
        #expect(kept(ok))
        #expect(!kept(window(1, x: 100, y: 300, w: 400, h: 300, layer: 3)))
        #expect(!kept(window(1, x: 100, y: 300, w: 400, h: 300, layer: nil)))
        #expect(!kept(window(1, x: 100, y: 300, w: 400, h: 300, pid: ownPID)))
        #expect(!kept(window(1, x: 100, y: 300, w: 400, h: 300, alpha: 0.19)))
        #expect(kept(window(1, x: 100, y: 300, w: 400, h: 300, alpha: 0.2)))
        #expect(kept(window(1, x: 100, y: 300, w: 400, h: 300, pid: nil, alpha: nil)))   // unknown: keep
        #expect(!kept(window(1, x: 100, y: 300, w: 159, h: 300)))
        #expect(!kept(window(1, x: 100, y: 500, w: 400, h: 99)))
        #expect(!kept(WindowInfo(number: 1, bounds: nil)))
    }

    @Test("ignored windows don't hide the edges behind them")
    func ignoredDontOcclude() {
        let ours = window(1, x: 0, y: 200, w: 1000, h: 500, pid: ownPID)
        let back = window(2, x: 100, y: 300, w: 400, h: 300)
        #expect(surfaces([ours, back]).contains { $0.id == 2 })
    }
}

@Suite("World")
@MainActor
struct WorldTests {
    @Test("the floor is the top of the Dock and the ceiling the underside of the menu bar")
    func floorAndCeiling() {
        let world = World(source: FakeWorldSource(screens: [laptop]), ownPID: 99)
        world.refresh(around: CGPoint(x: 500, y: 100), catHeight: 80)
        #expect(world.floorY == 70 && world.ceiling == 875)
        #expect(world.minX == 0 && world.maxX == 1440)
        #expect(world.dockAtBottom)
        #expect(world.screenFrame == laptop.frame)
    }

    @Test("a hidden or side Dock leaves the floor at the screen bottom")
    func noDockAtBottom() {
        let s = ScreenInfo(frame: laptop.frame, visibleFrame: CGRect(x: 60, y: 0, width: 1380, height: 875))
        let world = World(source: FakeWorldSource(screens: [s]), ownPID: 99)
        world.refresh(around: CGPoint(x: 500, y: 100), catHeight: 80)
        #expect(world.floorY == 0 && !world.dockAtBottom && world.minX == 60)
    }

    @Test("picks the screen he's on, with fallbacks")
    func screenChoice() {
        let right = ScreenInfo(frame: CGRect(x: 1440, y: 0, width: 1920, height: 1080),
                               visibleFrame: CGRect(x: 1440, y: 0, width: 1920, height: 1055))
        let screens = [laptop, right]
        #expect(World.screen(containing: CGPoint(x: 2000, y: 500), screens: screens, main: nil) == right)
        #expect(World.screen(containing: CGPoint(x: 3361.5, y: 500), screens: screens, main: nil) == right) // 2 pt slack
        #expect(World.screen(containing: CGPoint(x: 100, y: 5000), screens: screens, main: nil) == laptop)  // same column
        #expect(World.screen(containing: CGPoint(x: 9000, y: 0), screens: screens, main: right) == right)   // main
        #expect(World.screen(containing: CGPoint(x: 9000, y: 0), screens: screens, main: nil) == laptop)    // first
        #expect(World.screen(containing: .zero, screens: [], main: nil) == nil)
    }

    @Test("windows on a second display are flipped using the first display's height")
    func secondDisplay() {
        // a taller display to the right; window server y is measured down from the laptop's top
        let right = ScreenInfo(frame: CGRect(x: 1440, y: -180, width: 1920, height: 1080),
                               visibleFrame: CGRect(x: 1440, y: -180, width: 1920, height: 1055))
        let w = window(5, x: 1600, y: 200, w: 600, h: 400)            // Cocoa: top at 600
        let world = World(source: FakeWorldSource(screens: [laptop, right], windows: [w]), ownPID: 99)
        world.refresh(around: CGPoint(x: 2000, y: 0), catHeight: 80)
        #expect(world.surfaces == [Surface(id: 5, minX: 1600, maxX: 2200, y: 600)])
        #expect(world.floorY == -180)
    }

    @Test("with no screens, nothing changes")
    func noScreens() {
        let source = FakeWorldSource(screens: [laptop], windows: [window(1, x: 100, y: 300, w: 400, h: 300)])
        let world = World(source: source, ownPID: 99)
        world.refresh(around: CGPoint(x: 500, y: 100), catHeight: 80)
        source.screens = []
        source.windowList = []
        world.refresh(around: CGPoint(x: 500, y: 100), catHeight: 80)
        #expect(world.surfaces.count == 1 && world.floorY == 70)
    }

    func worldWithShelves() -> World {
        let low = window(1, x: 100, y: 200, w: 400, h: 200)        // top 400, x 100…500
        // top 600, x 300…700, in front; its bottom (450) is above his reach over the low edge
        // (400 + 0.6 × 80 = 448), so it doesn't hide it
        let high = window(2, x: 300, y: 450, w: 400, h: 150)
        let world = World(source: FakeWorldSource(screens: [laptop], windows: [high, low]), ownPID: 99)
        world.refresh(around: CGPoint(x: 500, y: 100), catHeight: 80)
        return world
    }

    @Test("support: the highest surface at or below him, else the floor")
    func support() {
        let world = worldWithShelves()
        #expect(world.support(x: 200, y: 400).id == 1)
        #expect(world.support(x: 400, y: 650).id == 2)
        #expect(world.support(x: 400, y: 500).id == 1)               // under the high shelf
        #expect(world.support(x: 200, y: 401.9).id == 1)             // within tolerance
        #expect(world.support(x: 200, y: 397).id == 0)               // just below the shelf: floor
        #expect(world.support(x: 900, y: 650) == Surface(id: 0, minX: 0, maxX: 1440, y: 70))
    }

    @Test("landing: the highest surface crossed in this step, or the floor once reached")
    func landing() {
        let world = worldWithShelves()
        #expect(world.landing(x: 400, fromY: 610, toY: 590)?.id == 2)
        #expect(world.landing(x: 400, fromY: 590, toY: 380)?.id == 1)   // fell past nothing above 590
        #expect(world.landing(x: 400, fromY: 700, toY: 650) == nil)     // still in the air
        #expect(world.landing(x: 900, fromY: 100, toY: 69)?.id == 0)
        #expect(world.landing(x: 900, fromY: 100, toY: 71) == nil)
    }
}

@Suite("World occlusion")
@MainActor
struct WorldOcclusionTests {
    @Test("a window in front that comes down over a lower edge hides that part of it")
    func lowerEdgeHidden() {
        let low = window(1, x: 100, y: 200, w: 400, h: 200)        // top 400, x 100…500
        let high = window(2, x: 300, y: 400, w: 400, h: 200)       // in front, bottom at 400
        let world = World(source: FakeWorldSource(screens: [laptop], windows: [high, low]), ownPID: 99)
        world.refresh(around: CGPoint(x: 500, y: 100), catHeight: 80)
        #expect(world.surfaces.filter { $0.id == 1 } == [Surface(id: 1, minX: 100, maxX: 300, y: 400)])
        #expect(world.support(x: 400, y: 500).id == 0)              // that part of the edge is gone
    }
}
