import AppKit

// MARK: - The world Mitty walks on (Dock / screen bottom + tops of windows)

struct Surface {
    let id: Int        // 0 = floor (just above the Dock), otherwise a window number
    let minX: CGFloat
    let maxX: CGFloat
    let y: CGFloat
}

@MainActor
final class Environment {
    private(set) var surfaces: [Surface] = []
    private(set) var floorY: CGFloat = 0
    private(set) var minX: CGFloat = 0
    private(set) var maxX: CGFloat = 1440
    private(set) var ceiling: CGFloat = 900
    private(set) var screenFrame: NSRect = .zero
    private(set) var dockAtBottom = false
    private let myPID = ProcessInfo.processInfo.processIdentifier

    static func screen(containing p: NSPoint) -> NSScreen? {
        let screens = NSScreen.screens
        if let s = screens.first(where: { $0.frame.insetBy(dx: -2, dy: -2).contains(p) }) { return s }
        if let s = screens.first(where: { p.x >= $0.frame.minX && p.x < $0.frame.maxX }) { return s }
        return NSScreen.main ?? screens.first
    }

    func refresh(around p: NSPoint, catHeight: CGFloat) {
        guard let screen = Environment.screen(containing: p) else { return }
        let f = screen.frame
        let vf = screen.visibleFrame
        screenFrame = f
        floorY = vf.minY                 // top of the Dock when it sits at the bottom
        dockAtBottom = vf.minY > f.minY + 2
        minX = vf.minX
        maxX = vf.maxX
        ceiling = vf.maxY                // underside of the menu bar
        surfaces = windowSurfaces(catHeight: catHeight)
    }

    private func windowSurfaces(catHeight: CGFloat) -> [Surface] {
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements],
                                                    kCGNullWindowID) as? [[String: Any]] else { return [] }
        let primaryHeight = NSScreen.screens.first?.frame.height ?? 0
        var rects: [(Int, NSRect)] = []   // front-to-back
        for w in list {
            guard let layer = (w[kCGWindowLayer as String] as? NSNumber)?.intValue, layer == 0 else { continue }
            if let pid = (w[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value, pid == myPID { continue }
            if let a = (w[kCGWindowAlpha as String] as? NSNumber)?.doubleValue, a < 0.2 { continue }
            guard let bd = w[kCGWindowBounds as String] as? NSDictionary,
                  let cg = CGRect(dictionaryRepresentation: bd as CFDictionary) else { continue }
            let num = (w[kCGWindowNumber as String] as? NSNumber)?.intValue ?? 0
            let r = NSRect(x: cg.minX, y: primaryHeight - cg.maxY, width: cg.width, height: cg.height)
            guard r.width >= 160, r.height >= 100 else { continue }
            rects.append((num, r))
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

    func support(x: CGFloat, y: CGFloat, tolerance: CGFloat = 2) -> Surface {
        var best = Surface(id: 0, minX: minX, maxX: maxX, y: floorY)
        for s in surfaces where x >= s.minX && x <= s.maxX && s.y <= y + tolerance && s.y > best.y {
            best = s
        }
        return best
    }

    func landing(x: CGFloat, fromY: CGFloat, toY: CGFloat) -> Surface? {
        var best: Surface? = nil
        for s in surfaces where x >= s.minX && x <= s.maxX && s.y <= fromY + 0.5 && s.y >= toY {
            if best == nil || s.y > best!.y { best = s }
        }
        if best == nil && toY <= floorY {
            best = Surface(id: 0, minX: minX, maxX: maxX, y: floorY)
        }
        return best
    }
}
