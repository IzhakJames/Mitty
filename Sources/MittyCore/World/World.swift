import CoreGraphics
import Foundation

/// The world Mitty walks on: the screen he's on, the floor (the top of the Dock, or the screen
/// bottom) and the top edges of windows, with the parts hidden behind other windows cut away.
@MainActor
public final class World {
    public private(set) var surfaces: [Surface] = []
    public private(set) var floorY: CGFloat = 0
    public private(set) var minX: CGFloat = 0
    public private(set) var maxX: CGFloat = 1440
    public private(set) var ceiling: CGFloat = 900
    public private(set) var screenFrame: CGRect = .zero
    public private(set) var dockAtBottom = false
    /// Every display, as of the last refresh.
    public private(set) var screens: [ScreenInfo] = []

    private let source: WorldSource
    private let ownPID: Int32

    /// `ownPID`'s windows (Mitty's own panel) are never surfaces.
    public init(source: WorldSource, ownPID: Int32 = ProcessInfo.processInfo.processIdentifier) {
        self.source = source
        self.ownPID = ownPID
    }

    /// The screen containing `p` (with 2 pt of slack), else one in the same column, else the
    /// main screen, else the first.
    public static func screen(containing p: CGPoint, screens: [ScreenInfo], main: ScreenInfo?) -> ScreenInfo? {
        if let s = screens.first(where: { $0.frame.insetBy(dx: -2, dy: -2).contains(p) }) { return s }
        if let s = screens.first(where: { p.x >= $0.frame.minX && p.x < $0.frame.maxX }) { return s }
        return main ?? screens.first
    }

    /// Re-reads the screen around `p` and the windows on it. Does nothing if there's no screen.
    public func refresh(around p: CGPoint, catHeight: CGFloat) {
        let screens = source.screens
        self.screens = screens
        guard let screen = World.screen(containing: p, screens: screens, main: source.mainScreen) else { return }
        let f = screen.frame
        let vf = screen.visibleFrame
        screenFrame = f
        floorY = vf.minY                 // top of the Dock when it sits at the bottom
        dockAtBottom = vf.minY > f.minY + 2
        minX = vf.minX
        maxX = vf.maxX
        ceiling = vf.maxY                // underside of the menu bar
        surfaces = World.surfaces(windows: source.windows(), primaryHeight: screens.first?.frame.height ?? 0,
                                  floorY: floorY, minX: minX, maxX: maxX, ceiling: ceiling,
                                  catHeight: catHeight, ownPID: ownPID)
    }

    /// Whether `p` is on (or within `slack` pt of) any display. True when no display is known.
    public func isOnAnyScreen(_ p: CGPoint, slack: CGFloat = 0) -> Bool {
        screens.isEmpty || screens.contains { $0.frame.insetBy(dx: -slack, dy: -slack).contains(p) }
    }

    /// The walkable top edges of `windows` (front to back).
    ///
    /// Only normal windows (layer 0) that aren't ours, are at least 20 % opaque and at least
    /// 160 × 100 pt count. An edge must be more than 60 pt above the floor and leave room for
    /// him under the menu bar. Parts of an edge covered by a window in front (anything reaching
    /// from just above the edge to within 60 % of his height above it) are cut away, and pieces
    /// shorter than 70 pt are dropped.
    nonisolated public static func surfaces(windows: [WindowInfo], primaryHeight: CGFloat,
                                            floorY: CGFloat, minX: CGFloat, maxX: CGFloat,
                                            ceiling: CGFloat, catHeight: CGFloat,
                                            ownPID: Int32) -> [Surface] {
        var rects: [(Int, CGRect)] = []   // front-to-back, in Cocoa coordinates
        for w in windows {
            guard let layer = w.layer, layer == 0 else { continue }
            if let pid = w.ownerPID, pid == ownPID { continue }
            if let a = w.alpha, a < 0.2 { continue }
            guard let cg = w.bounds else { continue }
            let r = CGRect(x: cg.minX, y: primaryHeight - cg.maxY, width: cg.width, height: cg.height)
            guard r.width >= 160, r.height >= 100 else { continue }
            rects.append((w.number, r))
        }
        var result: [Surface] = []
        for (i, item) in rects.enumerated() {
            let (num, r) = item
            let top = r.maxY
            guard top > floorY + 60, top < ceiling - catHeight else { continue }
            var segs: [(CGFloat, CGFloat)] = [(max(r.minX, minX), min(r.maxX, maxX))]
            // cut away the parts of this edge hidden behind windows in front of it
            for j in 0..<i {
                let o = rects[j].1
                guard o.minY < top + catHeight * 0.6, o.maxY > top + 1 else { continue }
                var kept: [(CGFloat, CGFloat)] = []
                for (a, b) in segs {
                    if o.maxX <= a || o.minX >= b { kept.append((a, b)); continue }
                    if o.minX > a { kept.append((a, o.minX)) }
                    if o.maxX < b { kept.append((o.maxX, b)) }
                }
                segs = kept
                if segs.isEmpty { break }
            }
            for (a, b) in segs where b - a >= 70 {
                result.append(Surface(id: num, minX: a, maxX: b, y: top))
            }
        }
        return result
    }

    /// What he's standing on at `x`: the highest surface at or below `y` (within `tolerance`),
    /// else the floor.
    public func support(x: CGFloat, y: CGFloat, tolerance: CGFloat = 2) -> Surface {
        var best = Surface(id: 0, minX: minX, maxX: maxX, y: floorY)
        for s in surfaces where x >= s.minX && x <= s.maxX && s.y <= y + tolerance && s.y > best.y {
            best = s
        }
        return best
    }

    /// The surface he lands on when falling at `x` from `fromY` to `toY`: the highest one crossed,
    /// or the floor once he reaches it; nil if he hasn't reached anything yet.
    public func landing(x: CGFloat, fromY: CGFloat, toY: CGFloat) -> Surface? {
        var best: Surface? = nil
        for s in surfaces where x >= s.minX && x <= s.maxX && s.y <= fromY + 0.5 && s.y >= toY {
            if s.y > (best?.y ?? -.infinity) { best = s }
        }
        if best == nil && toY <= floorY {
            best = Surface(id: 0, minX: minX, maxX: maxX, y: floorY)
        }
        return best
    }
}
