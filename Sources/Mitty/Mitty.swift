// Mitty — a little desktop cat for macOS.
// Build with ./build.sh (needs Xcode Command Line Tools).

import AppKit
import QuartzCore
import ServiceManagement

// MARK: - Sprites

struct Frame {
    let image: NSImage
    let rep: NSBitmapImageRep
}

struct Anim {
    let name: String
    let frames: [Frame]
    let width: CGFloat
    let height: CGFloat
    let anchorX: CGFloat
    let facesRight: Bool
    /// For gaits (walk, run): how far a planted paw moves back per frame, in sprite px.
    /// Moving `stride * scale` per frame keeps his paws from skating; 0 if unknown.
    let stride: CGFloat
}

@MainActor
final class SpriteLibrary {
    private(set) var anims: [String: Anim] = [:]
    private(set) var maxHalfWidth: CGFloat = 100
    private(set) var maxHeight: CGFloat = 120

    init?() {
        guard let base = Bundle.main.resourceURL?.appendingPathComponent("frames"),
              let data = try? Data(contentsOf: base.appendingPathComponent("manifest.json")),
              let obj = try? JSONSerialization.jsonObject(with: data),
              let json = obj as? [String: Any] else { return nil }
        for (name, value) in json {
            guard let info = value as? [String: Any],
                  let files = info["frames"] as? [String],
                  let w = (info["width"] as? NSNumber)?.doubleValue,
                  let h = (info["height"] as? NSNumber)?.doubleValue else { continue }
            let anchor = (info["anchor"] as? NSNumber)?.doubleValue ?? w / 2
            let stride = (info["stride"] as? NSNumber)?.doubleValue ?? 0
            var frames: [Frame] = []
            for file in files {
                guard let d = try? Data(contentsOf: base.appendingPathComponent(file)),
                      let rep = NSBitmapImageRep(data: d) else { continue }
                let img = NSImage(size: NSSize(width: rep.pixelsWide, height: rep.pixelsHigh))
                img.addRepresentation(rep)
                frames.append(Frame(image: img, rep: rep))
            }
            guard !frames.isEmpty else { continue }
            anims[name] = Anim(name: name, frames: frames, width: CGFloat(w), height: CGFloat(h),
                               anchorX: CGFloat(anchor), facesRight: name != "sleep", stride: CGFloat(stride))
            maxHalfWidth = max(maxHalfWidth, CGFloat(max(anchor, w - anchor)))
            maxHeight = max(maxHeight, CGFloat(h))
        }
        guard anims["idle"] != nil else { return nil }
    }

    subscript(_ name: String) -> Anim { anims[name] ?? anims["idle"]! }
}

struct Player {
    var anim: Anim
    var seq: [Int]
    var durations: [Double]
    var loop: Bool
    var pos = 0
    var t: Double = 0
    var finished = false

    init(anim: Anim, seq: [Int], durations: [Double], loop: Bool) {
        self.anim = anim
        var s: [Int] = []
        var d: [Double] = []
        for (i, idx) in seq.enumerated() where idx >= 0 && idx < anim.frames.count {
            s.append(idx)
            d.append(max(0.01, i < durations.count ? durations[i] : (durations.last ?? 0.1)))
        }
        if s.isEmpty { s = [0]; d = [0.1] }
        self.seq = s
        self.durations = d
        self.loop = loop
    }

    mutating func update(_ dt: Double) {
        guard !finished else { return }
        t += dt
        while t >= durations[pos] {
            t -= durations[pos]
            if pos + 1 < seq.count {
                pos += 1
            } else if loop {
                pos = 0
            } else {
                finished = true
                t = 0
                return
            }
        }
    }

    var frame: Frame { anim.frames[seq[pos]] }
    var name: String { anim.name }
}

struct Particle {
    var text: String
    var color: NSColor
    var x: CGFloat
    var y: CGFloat
    var vx: CGFloat
    var vy: CGFloat
    var size: CGFloat
    var life: Double
    var age: Double = 0
}

enum Palette {
    static let heart = NSColor(calibratedRed: 1.0, green: 0.42, blue: 0.52, alpha: 1)
    static let accent = NSColor(calibratedRed: 0.96, green: 0.62, blue: 0.22, alpha: 1)
    static let sleepy = NSColor(calibratedRed: 0.55, green: 0.52, blue: 0.80, alpha: 1)
}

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

// MARK: - Mitty

enum Pose { case standing, sitting, lying }
enum CatState { case idle, oneShot, hold, move, sleep, play, air, dragged, chase, chaseWatch }

@MainActor
final class Cat {
    static let footPad: CGFloat = 4       // transparent rows under the paws in every frame
    static let fadeTime = 0.12

    let lib: SpriteLibrary
    let env = Environment()
    var sc: CGFloat

    private(set) var x: CGFloat = 0
    private(set) var y: CGFloat = 0
    private var vx: CGFloat = 0
    private var vy: CGFloat = 0
    private(set) var facingRight = true
    private(set) var pose: Pose = .standing
    private(set) var state: CatState = .air
    private(set) var player: Player
    private(set) var fade: (frame: Frame, anim: Anim, flip: Bool, t: Double)?
    private(set) var particles: [Particle] = []

    // plans
    private var next: (() -> Void)?
    private var airThen: (() -> Void)?
    private var moveTarget: CGFloat?
    private var moveRun = false
    private var arrive: (() -> Void)?
    private var stateUntil: Double = 0
    private var supportID = 0

    // mood & timers
    private var energy = Double.random(in: 0.6...1.0)
    private var chaseUntil: Double = 0
    private var chaseCooldown: Double = 0
    private var jumpCooldown: Double = 0
    private var pounceCooldown: Double = 0
    private var nextZ: Double = 0
    private var nextHeart: Double = 0
    private var petAccum: Double = 0
    private var clickTimes: [Double] = []
    private var envTimer: Double = 0
    private var lastInteraction = CACurrentMediaTime()
    private var inBellyRoll = false
    private var sideSitting = false   // seated side-on (groom, yawn, tail flick…) vs facing you
    private var lastFlip: Double = 0

    // mouse
    private(set) var mouse = NSPoint.zero
    private var mouseSpeed: CGFloat = 0
    private(set) var isDragging = false
    private var grab = NSPoint.zero
    private var dragSamples: [(Double, NSPoint)] = []

    var clickThrough = false
    var followCursor = false {
        didSet {
            if followCursor { startChase(duration: .infinity) } else { chaseUntil = 0 }
        }
    }

    var now: Double { CACurrentMediaTime() }
    var chasing: Bool { now < chaseUntil }
    private var gravity: CGFloat { 2400 }
    private var walkSpeed: CGFloat { 90 * sc }
    private var runSpeed: CGFloat { 250 * sc }
    private var chaseWalkSpeed: CGFloat { walkSpeed * 1.6 }
    private var chaseRunSpeed: CGFloat { runSpeed * 1.15 }
    private var margin: CGFloat { 45 * sc }

    init(lib: SpriteLibrary, scale: CGFloat) {
        self.lib = lib
        self.sc = scale
        self.player = Player(anim: lib["jump"], seq: [3], durations: [1], loop: true)
        let m = NSEvent.mouseLocation
        mouse = m
        env.refresh(around: m, catHeight: 100 * scale)
        x = min(max(m.x, env.minX + 60), env.maxX - 60)
        y = max(env.floorY, env.ceiling - 100 * scale)
        facingRight = Bool.random()
    }

    // MARK: animation helpers

    func flip(for anim: Anim) -> Bool { facingRight != anim.facesRight }

    private func startFade() {
        fade = (player.frame, player.anim, flip(for: player.anim), Cat.fadeTime)
    }

    private func play(_ name: String, seq: [Int]? = nil, dur: Double = 0.1, durs: [Double]? = nil, loop: Bool) {
        let a = lib[name]
        let sq = seq ?? Array(0..<a.frames.count)
        let ds = durs ?? Array(repeating: dur, count: sq.count)
        player = Player(anim: a, seq: sq, durations: ds, loop: loop)
        switch name {
        case "groom", "yawn", "tailflick", "play", "roll": sideSitting = true
        case "sit": sideSitting = (sq.last == 3)        // sit_4 is the 3/4 side view
        default: sideSitting = false
        }
    }

    private func oneShot(_ name: String, seq: [Int]? = nil, dur: Double = 0.1, durs: [Double]? = nil,
                         then: @escaping () -> Void) {
        play(name, seq: seq, dur: dur, durs: durs, loop: false)
        state = .oneShot
        next = then
    }

    /// Loop an animation for a while, then continue with `then`.
    private func hold(_ name: String, seq: [Int], dur: Double, for duration: Double,
                      then: @escaping () -> Void) {
        play(name, seq: seq, dur: dur, loop: true)
        state = .hold
        stateUntil = now + duration
        next = then
    }

    /// Get him sitting, either facing you (`side == false`) or side-on. Turns use the
    /// in-between frames of the sit animation instead of blending two poses together.
    private func ensureSitting(side: Bool = false, _ then: @escaping () -> Void) {
        switch pose {
        case .lying:
            startFade()        // lying -> sitting has no in-between frames, so blend briefly
            pose = .sitting
            then()
        case .standing:
            oneShot("sit", seq: side ? [0, 1, 2, 3] : [0, 1, 2, 3, 4], dur: 0.085) { [unowned self] in
                self.pose = .sitting
                then()
            }
        case .sitting:
            if player.name == "roll" {
                startFade()
                then()
            } else if side && !sideSitting {
                oneShot("sit", seq: [4, 3], durs: [0.08, 0.12]) { then() }
            } else if !side && sideSitting {
                oneShot("sit", seq: [3, 4], durs: [0.12, 0.08]) { then() }
            } else {
                then()
            }
        }
    }

    private func ensureStanding(_ then: @escaping () -> Void) {
        if pose == .standing { then(); return }
        if pose == .lying || player.name == "roll" { startFade() }
        let seq = (sideSitting && player.name != "roll") ? [3, 2, 1, 0] : [4, 3, 2, 1, 0]
        oneShot("sit", seq: seq, dur: 0.075) { [unowned self] in
            self.pose = .standing
            then()
        }
    }

    /// Face toward a point, but don't flip back and forth when it's right on top of him.
    private func face(toward px: CGFloat) {
        let dx = px - x
        guard abs(dx) > 30 * sc, now - lastFlip > 0.6 else { return }
        let right = dx > 0
        if right != facingRight {
            facingRight = right
            lastFlip = now
        }
    }

    private func clampX(_ v: CGFloat) -> CGFloat {
        min(max(v, env.minX + margin), env.maxX - margin)
    }

    /// Play a gait at the frame rate that matches his speed, so planted paws stay put on
    /// the ground: each frame he moves exactly one stride (scaled to his size).
    private func playGait(_ name: String, speed: CGFloat) {
        let stride = lib[name].stride
        let dur = stride > 0 && speed > 0 ? Double(stride * sc / speed) : (name == "run" ? 0.065 : 0.1)
        play(name, dur: dur, loop: true)
    }

    private func rebuildIdle() {
        var seq: [Int] = [0]
        var durs: [Double] = [Double.random(in: 1.2...3.5)]
        if Double.random(in: 0..<1) < 0.7 {            // blink
            seq += [4, 5, 4, 0]
            durs += [0.06, 0.12, 0.06, Double.random(in: 0.8...2.5)]
        }
        if Double.random(in: 0..<1) < 0.15 {           // perk up and look around
            seq += [6, 0]
            durs += [Double.random(in: 0.8...1.6), 0.6]
        }
        play("idle", seq: seq, durs: durs, loop: false)
    }

    // MARK: behaviours

    func cancelPlans() {
        inBellyRoll = false
        next = nil
        airThen = nil
        moveTarget = nil
        arrive = nil
    }

    func sitIdle(_ duration: Double) {
        ensureSitting { [unowned self] in
            self.state = .idle
            self.stateUntil = self.now + duration
            self.rebuildIdle()
        }
    }

    private func settle() {
        sitIdle(Double.random(in: 3...8))
    }

    private func sitCurious() {
        ensureSitting { [unowned self] in
            self.state = .idle
            self.stateUntil = self.now + 4
            self.play("idle", seq: [6, 0], durs: [1.4, 1.0], loop: false)
        }
    }

    func goTo(_ tx: CGFloat, run: Bool, then: (() -> Void)? = nil) {
        let target = clampX(tx)
        ensureStanding { [unowned self] in
            self.moveTarget = target
            self.moveRun = run
            self.arrive = then
            self.beginMove()
        }
    }

    private func beginMove() {
        state = .move
        playGait(moveRun ? "run" : "walk", speed: moveRun ? runSpeed : walkSpeed)
    }

    private func finishMove() {
        moveTarget = nil
        let a = arrive
        arrive = nil
        if let a = a { a() } else { settle() }
    }

    func wander(run: Bool) {
        let sup = env.support(x: x, y: y)
        var lo = max(sup.minX, env.minX) + margin
        var hi = min(sup.maxX, env.maxX) - margin
        if hi - lo < 60 * sc {
            lo = env.minX + margin
            hi = env.maxX - margin
        }
        guard hi > lo else { settle(); return }
        var tx = CGFloat.random(in: lo...hi)
        let maxDist = (run ? 900 : 500) * sc
        if abs(tx - x) > maxDist { tx = x + (tx > x ? maxDist : -maxDist) }
        if abs(tx - x) < 40 * sc { settle(); return }
        goTo(tx, run: run)
    }

    func runAway() {
        let dir: CGFloat = mouse.x < x ? 1 : -1
        var tx = x + dir * CGFloat.random(in: 250...550) * sc
        if tx < env.minX + margin || tx > env.maxX - margin {
            tx = x - dir * CGFloat.random(in: 250...550) * sc
        }
        goTo(tx, run: true)
    }

    func hopDown() {
        let sup = env.support(x: x, y: y)
        guard sup.id != 0 else { wander(run: false); return }
        let leftEdge = sup.minX - 50 * sc
        let rightEdge = sup.maxX + 50 * sc
        var tx = (x - sup.minX < sup.maxX - x) ? leftEdge : rightEdge
        if tx < env.minX + margin || tx > env.maxX - margin {
            tx = (tx == leftEdge) ? rightEdge : leftEdge
        }
        goTo(tx, run: false)   // he simply walks off the edge and drops down
    }

    private func perchTarget() -> (CGFloat, CGFloat)? {
        let cands = env.surfaces.filter { surf in
            let dy = surf.y - y
            return dy > 50 * sc && dy < 380 * sc && surf.maxX - surf.minX > 120 * sc && surf.id != supportID
                && abs((surf.minX + surf.maxX) / 2 - x) < 1200 * sc
        }
        guard let t = cands.randomElement() else { return nil }
        let tx = CGFloat.random(in: (t.minX + 50 * sc)...(t.maxX - 50 * sc))
        return (tx, t.y)
    }

    private func perch(_ target: (CGFloat, CGFloat)) {
        let (tx, ty) = target
        let side: CGFloat = x < tx ? -1 : 1
        let sup = env.support(x: x, y: y)
        var takeoff = tx + side * 130 * sc
        takeoff = min(max(takeoff, sup.minX + 10), sup.maxX - 10)
        takeoff = clampX(takeoff)
        goTo(takeoff, run: abs(takeoff - x) > 400 * sc) { [unowned self] in
            self.jump(toX: tx, y: ty, apex: 45 * self.sc) { [unowned self] in
                self.settle()
            }
        }
    }

    func jump(toX tx: CGFloat, y ty: CGFloat, apex: CGFloat, then: (() -> Void)? = nil) {
        ensureStanding { [unowned self] in
            if abs(tx - self.x) > 2 { self.facingRight = tx > self.x }
            self.oneShot("jump", seq: [0, 1], durs: [0.08, 0.12]) { [unowned self] in
                let g = self.gravity
                let dy = ty - self.y
                let h = max(dy, 0) + apex
                let vy0 = sqrt(2 * g * h)
                let tUp = vy0 / g
                let tDown = sqrt(max(0, 2 * (h - dy) / g))
                let flight = max(0.15, tUp + tDown)
                self.launch(vx: (tx - self.x) / flight, vy: vy0, then: then)
            }
        }
    }

    private func launch(vx: CGFloat, vy: CGFloat, then: (() -> Void)?) {
        self.vx = vx
        self.vy = vy
        airThen = then
        state = .air
        pose = .standing
        play("jump", seq: [vy > 0 ? 2 : 3], loop: true)
    }

    private func fall(withVX v: CGFloat) {
        next = nil
        inBellyRoll = false
        if pose == .lying { spawn("!", color: Palette.accent) }
        vx = v
        vy = 0
        state = .air
        pose = .standing
        play("jump", seq: [3], loop: true)
    }

    private func land() {
        oneShot("jump", seq: [4, 5], dur: 0.08) { [unowned self] in
            self.pose = .standing
            let then = self.airThen
            self.airThen = nil
            if let then = then {
                then()
            } else if self.moveTarget != nil {
                self.beginMove()
            } else if self.chasing {
                self.enterChase()
            } else {
                self.settle()
            }
        }
    }

    func goSleep() {
        cancelPlans()
        chaseUntil = 0
        var tx: CGFloat
        if env.dockAtBottom {
            // curl up on top of the Dock, somewhere near its middle
            tx = env.screenFrame.midX + CGFloat.random(in: -0.22...0.22) * env.screenFrame.width
        } else {
            tx = CGFloat.random(in: (env.minX + margin)...max(env.minX + margin + 1, env.maxX - margin))
        }
        if supportID != 0 {
            let sup = env.support(x: x, y: y)
            if tx > sup.minX - 30 && tx < sup.maxX + 30 {
                tx = (x - sup.minX < sup.maxX - x) ? sup.minX - 60 * sc : sup.maxX + 60 * sc
            }
        }
        goTo(tx, run: false) { [unowned self] in
            self.yawn { [unowned self] in self.lieDown() }
        }
    }

    private func lieDown() {
        ensureSitting { [unowned self] in
            self.startFade()
            self.pose = .lying
            self.state = .sleep
            self.stateUntil = self.now + Double.random(in: 45...120)
            self.nextZ = self.now + 1.2
            self.play("sleep", dur: 0.8, loop: true)
        }
    }

    func wake(startled: Bool) {
        cancelPlans()
        if startled {
            spawn("!", color: Palette.accent, size: 22)
            startFade()
            pose = .standing
            jump(toX: x, y: y, apex: 34 * sc) { [unowned self] in self.stretch() }
        } else {
            ensureSitting { [unowned self] in
                self.oneShot("idle", seq: [5, 4, 0], durs: [0.6, 0.3, 0.7]) { [unowned self] in
                    self.yawn { [unowned self] in self.stretch() }
                }
            }
        }
    }

    func stretch() {
        ensureStanding { [unowned self] in
            self.oneShot("stretch", durs: [0.2, 0.25, 0.9, 0.8, 0.3, 0.3]) { [unowned self] in
                self.pose = .standing
                if Bool.random() { self.wander(run: false) } else { self.settle() }
            }
        }
    }

    func playYarn() {
        ensureSitting(side: true) { [unowned self] in
            self.state = .play
            self.stateUntil = self.now + Double.random(in: 4...9)
            self.play("play", dur: 0.14, loop: true)
        }
    }

    // MARK: expansion pack 1: grooming, yawning, tail flicking, belly roll

    func groom() {
        ensureSitting(side: true) { [unowned self] in
            // lick paw, wipe face a few times, settle back
            var seq: [Int] = [0, 1, 1]
            var durs: [Double] = [0.3, 0.25, 0.25]
            for _ in 0..<Int.random(in: 2...4) {
                seq += [2, 3, 2]
                durs += [0.22, 0.3, 0.22]
            }
            seq += [1, 0]
            durs += [0.3, 0.5]
            self.oneShot("groom", seq: seq, durs: durs) { [unowned self] in
                self.sitIdle(Double.random(in: 2...5))
            }
        }
    }

    private func yawn(then: @escaping () -> Void) {
        ensureSitting(side: true) { [unowned self] in
            self.oneShot("yawn", seq: [0, 1, 2, 3, 0], durs: [0.25, 0.3, 1.1, 0.45, 0.35]) {
                then()
            }
        }
    }

    private func tailFlick(for duration: Double, then: @escaping () -> Void) {
        ensureSitting(side: true) { [unowned self] in
            self.hold("tailflick", seq: [0, 1, 2, 3, 2, 1], dur: 0.11, for: duration, then: then)
        }
    }

    func bellyRoll() {
        ensureSitting(side: true) { [unowned self] in
            self.startFade()   // side-sitting -> lying on his side
            self.inBellyRoll = true
            self.oneShot("roll", seq: [0, 0, 1, 2], durs: [0.45, 0.2, 0.18, 0.2]) { [unowned self] in
                self.spawnHearts(1)
                // wiggle on his back, paws in the air
                self.hold("roll", seq: [2, 3, 3, 2, 3], dur: 0.35, for: Double.random(in: 3...7)) { [unowned self] in
                    self.rollBack(grumpy: false)
                }
            }
        }
    }

    private func rollBack(grumpy: Bool) {
        inBellyRoll = false
        if grumpy { spawn("💢", color: .systemRed, size: 20) }
        oneShot("roll", seq: [3, 2, 1, 0], durs: [0.12, 0.15, 0.2, grumpy ? 0.3 : 0.6]) { [unowned self] in
            if grumpy { self.runAway() } else { self.sitIdle(Double.random(in: 2...5)) }
        }
    }

    /// He hasn't had attention in a while: trots over below the cursor and waits, tail flicking.
    private func demandAttention() {
        lastInteraction = now - 60   // try again in a while if ignored
        let side: CGFloat = mouse.x < x ? 1 : -1
        goTo(mouse.x + side * 70 * sc, run: false) { [unowned self] in
            self.face(toward: self.mouse.x)
            self.spawn("mew?", color: Palette.accent, size: 15)
            self.tailFlick(for: Double.random(in: 6...10)) { [unowned self] in
                if Bool.random() { self.spawn("…", color: Palette.sleepy, size: 18) }
                self.groom()
            }
        }
    }

    // MARK: chasing the cursor

    func startChase(duration: Double) {
        cancelPlans()
        chaseUntil = now + duration
        spawn("!", color: Palette.accent, size: 22)
        if pose == .lying { startFade(); pose = .sitting }
        ensureStanding { [unowned self] in self.enterChase() }
    }

    private func enterChase() {
        state = .chase
        playGait("run", speed: chaseRunSpeed)
    }

    private func endChase() {
        if followCursor { chaseUntil = .infinity; return }
        chaseUntil = 0
        chaseCooldown = now + 15
        settle()
    }

    private func updateChase(_ dt: Double) {
        guard chasing else { endChase(); return }
        let tx = clampX(mouse.x)
        let dx = tx - x
        let dy = mouse.y - y
        if abs(dx) > 22 * sc {
            let run = abs(dx) > 150 * sc
            let name = run ? "run" : "walk"
            let speed = run ? chaseRunSpeed : chaseWalkSpeed
            if player.name != name { playGait(name, speed: speed) }
            facingRight = dx > 0
            let step = min(abs(dx), speed * CGFloat(dt))
            x += dx > 0 ? step : -step
            player.update(dt)
            energy -= dt / 400
            return
        }
        if tryPounce(dy: dy) { return }
        ensureSitting(side: true) { [unowned self] in
            self.state = .chaseWatch
            self.play("tailflick", seq: [0, 1, 2, 3, 2, 1], dur: 0.1, loop: true)
        }
    }

    private func tryPounce(dy: CGFloat) -> Bool {
        let t = now
        let dir: CGFloat = facingRight ? 1 : -1
        if dy > 45 * sc && dy < 360 * sc && t > jumpCooldown {
            // leap up at the cursor
            jumpCooldown = t + 1.4
            jump(toX: mouse.x + dir * 25 * sc, y: mouse.y, apex: 25 * sc)
            return true
        }
        if dy > -30 * sc && dy <= 45 * sc && t > pounceCooldown {
            // pounce on the cursor
            pounceCooldown = t + 2.5
            jump(toX: x + dir * 45 * sc, y: y, apex: 30 * sc) { [unowned self] in
                if Bool.random() { self.spawn("!", color: Palette.accent) }
                if self.chasing { self.enterChase() } else { self.settle() }
            }
            return true
        }
        return false
    }

    private func maybeStartChase() {
        guard !chasing, now > chaseCooldown, energy > 0.25, state == .idle || state == .move else { return }
        let dx = mouse.x - x
        let dy = mouse.y - (y + 40 * sc)
        let dist = sqrt(dx * dx + dy * dy)
        if mouseSpeed > 1400 && dist < 420 * sc && Double.random(in: 0..<1) < 0.03 {
            startChase(duration: Double.random(in: 6...12))
        }
    }

    // MARK: decisions

    private var mouseOnMyScreen: Bool { env.screenFrame.contains(mouse) }

    private func decide() {
        if followCursor { startChase(duration: .infinity); return }
        var options: [(Double, () -> Void)] = []
        let tired = energy < 0.3
        options.append((tired ? 8 : 0.5, { [unowned self] in self.goSleep() }))
        options.append((3.0, { [unowned self] in self.wander(run: false) }))
        options.append((energy > 0.5 ? 1.2 : 0.3, { [unowned self] in self.wander(run: true) }))
        options.append((1.0, { [unowned self] in self.stretch() }))
        options.append((1.3, { [unowned self] in self.playYarn() }))
        options.append((1.4, { [unowned self] in self.groom() }))
        options.append((energy < 0.5 ? 1.0 : 0.3, { [unowned self] in self.yawn { [unowned self] in self.settle() } }))
        options.append((0.8, { [unowned self] in self.tailFlick(for: Double.random(in: 3...6)) { [unowned self] in self.settle() } }))
        options.append((0.7, { [unowned self] in self.bellyRoll() }))
        if now - lastInteraction > 20 * 60 && energy > 0.3 && mouseOnMyScreen {
            options.append((5.0, { [unowned self] in self.demandAttention() }))
        }
        options.append((1.5, { [unowned self] in self.sitIdle(Double.random(in: 4...10)) }))
        if let p = perchTarget() {
            options.append((supportID == 0 ? 1.8 : 0.8, { [unowned self] in self.perch(p) }))
        }
        if supportID != 0 {
            options.append((1.5, { [unowned self] in self.hopDown() }))
        }
        if energy > 0.45 && mouseOnMyScreen {
            options.append((0.6, { [unowned self] in self.startChase(duration: Double.random(in: 5...10)) }))
        }
        let total = options.reduce(0) { $0 + $1.0 }
        var r = Double.random(in: 0..<total)
        for (w, action) in options {
            if r < w { action(); return }
            r -= w
        }
        options.last?.1()
    }

    // MARK: interaction

    func contains(point p: NSPoint) -> Bool {
        let a = player.anim
        let fr = player.frame
        var lx = (p.x - x) / sc
        if flip(for: a) { lx = -lx }
        lx += a.anchorX
        let ly = (p.y - (y - Cat.footPad * sc)) / sc
        guard lx >= 0, ly >= 0 else { return false }
        let px = Int(lx)
        let py = Int(CGFloat(fr.rep.pixelsHigh) - ly)
        guard px < fr.rep.pixelsWide, py >= 0, py < fr.rep.pixelsHigh else { return false }
        return (fr.rep.colorAt(x: px, y: py)?.alphaComponent ?? 0) > 0.25
    }

    func handleClick() {
        let t = now
        clickTimes = clickTimes.filter { t - $0 < 2.5 }
        clickTimes.append(t)
        lastInteraction = t
        if state == .air || state == .dragged { return }
        if inBellyRoll {
            // the classic belly trap
            cancelPlans()
            rollBack(grumpy: Bool.random())
            return
        }
        cancelPlans()
        chaseUntil = followCursor ? .infinity : 0
        if pose == .lying { wake(startled: true); return }
        if clickTimes.count >= 4 {
            clickTimes.removeAll()
            spawn("💢", color: .systemRed, size: 20)
            runAway()
            return
        }
        switch Int.random(in: 0..<4) {
        case 0:
            spawnHearts(3)
            jump(toX: x, y: y, apex: 26 * sc) { [unowned self] in self.sitIdle(4) }
        case 1:
            spawn("?", color: Palette.accent, size: 22)
            sitCurious()
        case 2:
            spawnHearts(2)
            playYarn()
        default:
            startChase(duration: Double.random(in: 5...9))
        }
    }

    func beginDrag(from start: NSPoint) {
        cancelPlans()
        chaseUntil = followCursor ? .infinity : 0
        isDragging = true
        lastInteraction = now
        grab = NSPoint(x: x - start.x, y: y - start.y)
        state = .dragged
        pose = .standing
        play("jump", seq: [2], loop: true)
        dragSamples = [(now, start)]
        spawn("!", color: Palette.accent, size: 22)
    }

    func drag(to m: NSPoint) {
        x = m.x + grab.x
        y = m.y + grab.y
        let t = now
        dragSamples.append((t, m))
        dragSamples = dragSamples.filter { t - $0.0 < 0.12 }
    }

    func endDrag() {
        isDragging = false
        var v = CGPoint.zero
        if let first = dragSamples.first, let last = dragSamples.last, last.0 - first.0 > 0.01 {
            let dt = CGFloat(last.0 - first.0)
            v = CGPoint(x: (last.1.x - first.1.x) / dt, y: (last.1.y - first.1.y) / dt)
        }
        let cap: CGFloat = 1100
        supportID = 0
        env.refresh(around: NSPoint(x: x, y: y), catHeight: 95 * sc)
        launch(vx: max(-cap, min(cap, v.x)), vy: max(-cap, min(cap, v.y)), then: nil)
    }

    func summon() {
        cancelPlans()
        chaseUntil = followCursor ? .infinity : 0
        env.refresh(around: mouse, catHeight: 95 * sc)
        x = clampX(mouse.x)
        y = max(env.floorY, min(mouse.y + 40 * sc, env.ceiling - 100 * sc))
        fade = nil
        supportID = 0
        launch(vx: 0, vy: 250, then: nil)
        spawnHearts(2)
    }

    // MARK: particles

    func spawn(_ text: String, color: NSColor, size: CGFloat = 18) {
        let side: CGFloat = facingRight ? 1 : -1
        let headX: CGFloat = pose == .sitting ? 0 : side * 22 * sc
        let headY: CGFloat = pose == .lying ? 50 * sc : 92 * sc
        particles.append(Particle(text: text, color: color, x: headX, y: headY,
                                  vx: CGFloat.random(in: -8...8), vy: 34, size: size * max(0.75, sc), life: 1.3))
    }

    func spawnHearts(_ n: Int) {
        for _ in 0..<n {
            particles.append(Particle(text: "♥", color: Palette.heart,
                                      x: CGFloat.random(in: -25...25) * sc, y: CGFloat.random(in: 70...95) * sc,
                                      vx: CGFloat.random(in: -14...14), vy: CGFloat.random(in: 30...50),
                                      size: CGFloat.random(in: 13...19) * max(0.75, sc),
                                      life: Double.random(in: 1.0...1.6)))
        }
    }

    private func spawnZ() {
        let side: CGFloat = facingRight ? 1 : -1
        particles.append(Particle(text: "z", color: Palette.sleepy, x: side * 38 * sc, y: 48 * sc,
                                  vx: side * 9, vy: 16, size: CGFloat.random(in: 12...17) * max(0.75, sc), life: 2.4))
    }

    // MARK: main update

    func refreshEnvironment() {
        env.refresh(around: NSPoint(x: x, y: y + 5), catHeight: 95 * sc)
        if supportID != 0, state != .air, state != .dragged,
           let s = env.surfaces.first(where: { $0.id == supportID && x >= $0.minX - 3 && x <= $0.maxX + 3 }) {
            y = s.y   // ride along when the window he's on moves
        }
    }

    private func checkSupport() {
        if state == .air || state == .dragged { return }
        let sup = env.support(x: x, y: y)
        if sup.y < y - 1.5 {
            var speed: CGFloat = 0
            if state == .move { speed = moveRun ? runSpeed : walkSpeed }
            if state == .chase { speed = runSpeed }
            fall(withVX: (facingRight ? 1 : -1) * speed * 0.8)
        } else {
            y = sup.y
            supportID = sup.id
        }
    }

    private func updateMouse(_ dt: Double) {
        let m = NSEvent.mouseLocation
        let dx = m.x - mouse.x
        let dy = m.y - mouse.y
        let inst = sqrt(dx * dx + dy * dy) / CGFloat(max(dt, 0.001))
        mouseSpeed = mouseSpeed * 0.8 + inst * 0.2
        mouse = m
    }

    private func updateMove(_ dt: Double) {
        guard let tx = moveTarget else { finishMove(); return }
        let dx = tx - x
        if abs(dx) < 0.5 { finishMove(); return }
        facingRight = dx > 0
        let step = (moveRun ? runSpeed : walkSpeed) * CGFloat(dt)
        energy -= dt / (moveRun ? 300 : 900)
        if abs(dx) <= step {
            x = tx
            finishMove()
            return
        }
        x += dx > 0 ? step : -step
        player.update(dt)
    }

    private func updateAir(_ dt: Double) {
        let d = CGFloat(dt)
        let prevY = y
        vy -= gravity * d
        x += vx * d
        y += vy * d
        let lo = env.minX + margin
        let hi = env.maxX - margin
        if x < lo { x = lo; vx = abs(vx) * 0.3 }
        if x > hi { x = hi; vx = -abs(vx) * 0.3 }
        if y > env.ceiling - 95 * sc { y = env.ceiling - 95 * sc; vy = min(vy, 0) }
        if vy <= 0 && player.seq.first != 3 { play("jump", seq: [3], loop: true) }
        if vy <= 0, let s = env.landing(x: x, fromY: prevY, toY: y) {
            y = s.y
            supportID = s.id
            vx = 0
            vy = 0
            land()
        }
    }

    private func updatePetting(_ dt: Double) {
        guard !clickThrough, !isDragging, state != .air, !chasing, contains(point: mouse) else {
            petAccum = max(0, petAccum - dt)
            return
        }
        if mouseSpeed > 40 { petAccum += dt }
        guard petAccum > 0.5, now > nextHeart else { return }
        nextHeart = now + 0.45
        lastInteraction = now
        spawnHearts(1)
        if petAccum > 2.5 && state == .idle && pose == .sitting && Double.random(in: 0..<1) < 0.25 {
            petAccum = 0
            cancelPlans()
            bellyRoll()
            return
        }
        switch state {
        case .move:
            cancelPlans()
            settle()
        case .idle:
            stateUntil = max(stateUntil, now + 3)
        case .hold where inBellyRoll:
            stateUntil = max(stateUntil, now + 2)
        case .sleep:
            stateUntil = max(stateUntil, now + 10)
        default:
            break
        }
    }

    private func updateParticles(_ dt: Double) {
        let d = CGFloat(dt)
        for i in particles.indices {
            particles[i].age += dt
            particles[i].x += particles[i].vx * d
            particles[i].y += particles[i].vy * d
        }
        particles.removeAll { $0.age >= $0.life }
    }

    func tick(dt: Double) {
        let t = now
        updateMouse(dt)
        envTimer += dt
        if envTimer > 0.4 {
            envTimer = 0
            refreshEnvironment()
        }
        if var f = fade {
            f.t -= dt
            fade = f.t > 0 ? f : nil
        }
        if state != .sleep { energy = max(0, energy - dt / 1200) }

        switch state {
        case .idle:
            player.update(dt)
            if player.finished { rebuildIdle() }
            if t > stateUntil { decide() }
        case .oneShot:
            player.update(dt)
            if player.finished {
                let n = next
                next = nil
                if let n = n { n() } else { settle() }
            }
        case .hold:
            player.update(dt)
            if t > stateUntil {
                let n = next
                next = nil
                if let n = n { n() } else { settle() }
            }
        case .move:
            updateMove(dt)
        case .sleep:
            player.update(dt)
            energy = min(1, energy + dt / 70)
            if t > nextZ {
                nextZ = t + 1.7
                spawnZ()
            }
            if t > stateUntil { wake(startled: false) }
        case .play:
            player.update(dt)
            if t > stateUntil { sitIdle(Double.random(in: 2...5)) }
        case .air:
            updateAir(dt)
        case .dragged:
            player.update(dt)
        case .chase:
            updateChase(dt)
        case .chaseWatch:
            player.update(dt)
            face(toward: mouse.x)
            if !chasing {
                endChase()
            } else if abs(clampX(mouse.x) - x) > 70 * sc {
                ensureStanding { [unowned self] in self.enterChase() }
            } else {
                _ = tryPounce(dy: mouse.y - y)
            }
        }

        if state != .air && state != .dragged { x = clampX(x) }
        checkSupport()
        updatePetting(dt)
        maybeStartChase()
        updateParticles(dt)
    }
}

// MARK: - Window & view

@MainActor
final class CatPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

@MainActor
final class CatView: NSView {
    weak var cat: Cat?
    private var downPoint = NSPoint.zero
    private var didDrag = false

    override var isOpaque: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        downPoint = NSEvent.mouseLocation
        didDrag = false
    }

    override func mouseDragged(with event: NSEvent) {
        guard let cat = cat else { return }
        let m = NSEvent.mouseLocation
        if !didDrag {
            let dx = m.x - downPoint.x
            let dy = m.y - downPoint.y
            if dx * dx + dy * dy > 16 {
                didDrag = true
                cat.beginDrag(from: downPoint)
            }
        }
        if didDrag { cat.drag(to: m) }
    }

    override func mouseUp(with event: NSEvent) {
        guard let cat = cat else { return }
        if didDrag { cat.endDrag() } else { cat.handleClick() }
        didDrag = false
    }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.clear.setFill()
        bounds.fill(using: .copy)
        guard let cat = cat else { return }
        NSGraphicsContext.current?.imageInterpolation = .high
        let cx = bounds.midX
        let s = cat.sc

        if cat.state != .air && cat.state != .dragged {
            let w = (cat.pose == .lying ? 90 : 62) * s
            let shadow = NSBezierPath(ovalIn: NSRect(x: cx - w / 2, y: Cat.footPad * s - 3 * s, width: w, height: 7 * s))
            NSColor(calibratedWhite: 0, alpha: 0.13).setFill()
            shadow.fill()
        }

        drawFrame(cat.player.frame, anim: cat.player.anim, flip: cat.flip(for: cat.player.anim), alpha: 1, cx: cx, s: s)
        if let f = cat.fade {
            drawFrame(f.frame, anim: f.anim, flip: f.flip, alpha: CGFloat(f.t / Cat.fadeTime), cx: cx, s: s)
        }

        let base = Cat.footPad * s
        for p in cat.particles {
            let k = p.age / p.life
            let alpha = CGFloat(max(0, 1 - k * k))
            let attrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: p.size, weight: .heavy),
                .foregroundColor: p.color.withAlphaComponent(alpha),
            ]
            let str = NSAttributedString(string: p.text, attributes: attrs)
            let sz = str.size()
            str.draw(at: NSPoint(x: cx + p.x - sz.width / 2, y: base + p.y))
        }
    }

    private func drawFrame(_ fr: Frame, anim: Anim, flip: Bool, alpha: CGFloat, cx: CGFloat, s: CGFloat) {
        NSGraphicsContext.saveGraphicsState()
        let t = NSAffineTransform()
        t.translateX(by: cx, yBy: 0)
        t.scaleX(by: flip ? -1 : 1, yBy: 1)
        t.concat()
        let r = NSRect(x: -anim.anchorX * s, y: 0, width: anim.width * s, height: anim.height * s)
        fr.image.draw(in: r, from: .zero, operation: .sourceOver, fraction: alpha)
        NSGraphicsContext.restoreGraphicsState()
    }
}

// MARK: - App

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var panel: CatPanel!
    private var view: CatView!
    private var cat: Cat!
    private var statusItem: NSStatusItem!
    private var timer: Timer?
    private var lastTick = CACurrentMediaTime()
    private var lastIgnore = true
    private let defaults = UserDefaults.standard
    private var sizeItems: [NSMenuItem] = []
    private var followItem: NSMenuItem!
    private var clickItem: NSMenuItem!
    private var hideItem: NSMenuItem!
    private var loginItem: NSMenuItem?

    func applicationDidFinishLaunching(_ notification: Notification) {
        guard let lib = SpriteLibrary() else {
            let alert = NSAlert()
            alert.messageText = "Mitty couldn't find his sprites"
            alert.informativeText = "Build the app with build.sh so the frames folder is bundled inside it."
            alert.runModal()
            NSApp.terminate(nil)
            return
        }
        let scale = CGFloat((defaults.object(forKey: "scale") as? NSNumber)?.doubleValue ?? 0.85)
        cat = Cat(lib: lib, scale: scale)
        cat.clickThrough = defaults.bool(forKey: "clickThrough")
        buildPanel()
        buildMenu()
        cat.followCursor = defaults.bool(forKey: "followCursor")

        let t = Timer(timeInterval: 1.0 / 60.0, target: self, selector: #selector(tick), userInfo: nil, repeats: true)
        RunLoop.main.add(t, forMode: .common)
        timer = t
        NotificationCenter.default.addObserver(self, selector: #selector(screensChanged),
                                               name: NSApplication.didChangeScreenParametersNotification, object: nil)
    }

    private func panelSize() -> NSSize {
        NSSize(width: ceil(cat.lib.maxHalfWidth * 2 * cat.sc + 70),
               height: ceil(cat.lib.maxHeight * cat.sc + 100))
    }

    private func buildPanel() {
        let size = panelSize()
        panel = CatPanel(contentRect: NSRect(origin: .zero, size: size),
                         styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        panel.ignoresMouseEvents = true
        panel.isMovable = false
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.becomesKeyOnlyIfNeeded = true
        panel.animationBehavior = .none
        view = CatView(frame: NSRect(origin: .zero, size: size))
        view.cat = cat
        panel.contentView = view
        positionPanel()
        panel.orderFrontRegardless()
    }

    private func positionPanel() {
        let size = panel.frame.size
        panel.setFrameOrigin(NSPoint(x: cat.x - size.width / 2, y: cat.y - Cat.footPad * cat.sc))
    }

    @objc private func tick() {
        let t = CACurrentMediaTime()
        let dt = min(max(t - lastTick, 0.001), 0.05)
        lastTick = t
        guard panel.isVisible else { return }
        cat.tick(dt: dt)
        positionPanel()
        let m = NSEvent.mouseLocation
        let ignore = !cat.isDragging && (cat.clickThrough || cat.chasing || !cat.contains(point: m))
        if ignore != lastIgnore {
            panel.ignoresMouseEvents = ignore
            lastIgnore = ignore
        }
        view.needsDisplay = true
    }

    // MARK: menu bar

    private func buildMenu() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = statusItem.button {
            if let img = NSImage(systemSymbolName: "pawprint.fill", accessibilityDescription: "Mitty") {
                img.isTemplate = true
                button.image = img
            } else {
                button.title = "🐾"
            }
        }
        let menu = NSMenu()
        let title = NSMenuItem(title: "Mitty", action: nil, keyEquivalent: "")
        title.isEnabled = false
        menu.addItem(title)
        menu.addItem(.separator())
        menu.addItem(item("Call Mitty Over Here", #selector(callCat)))
        menu.addItem(item("Nap Time", #selector(napTime)))
        menu.addItem(item("Play Chase", #selector(chaseNow)))
        menu.addItem(.separator())
        followItem = item("Always Follow My Cursor", #selector(toggleFollow))
        menu.addItem(followItem)
        clickItem = item("Let Clicks Pass Through Him", #selector(toggleClickThrough))
        menu.addItem(clickItem)
        let sizeMenu = NSMenu()
        let sizes: [(String, Double)] = [("Small", 0.6), ("Medium", 0.85), ("Large", 1.15)]
        for (name, value) in sizes {
            let it = item(name, #selector(setSize(_:)))
            it.representedObject = NSNumber(value: value)
            sizeMenu.addItem(it)
            sizeItems.append(it)
        }
        let sizeParent = NSMenuItem(title: "Size", action: nil, keyEquivalent: "")
        sizeParent.submenu = sizeMenu
        menu.addItem(sizeParent)
        hideItem = item("Hide Mitty", #selector(toggleHidden))
        menu.addItem(hideItem)
        if #available(macOS 13.0, *) {
            let li = item("Open at Login", #selector(toggleLogin))
            menu.addItem(li)
            loginItem = li
        }
        menu.addItem(.separator())
        menu.addItem(item("Quit Mitty", #selector(quit), key: "q"))
        menu.delegate = self
        statusItem.menu = menu
    }

    private func item(_ title: String, _ action: Selector, key: String = "") -> NSMenuItem {
        let it = NSMenuItem(title: title, action: action, keyEquivalent: key)
        it.target = self
        return it
    }

    func menuWillOpen(_ menu: NSMenu) {
        followItem.state = cat.followCursor ? .on : .off
        clickItem.state = cat.clickThrough ? .on : .off
        hideItem.title = panel.isVisible ? "Hide Mitty" : "Show Mitty"
        for it in sizeItems {
            let v = (it.representedObject as? NSNumber)?.doubleValue ?? 0
            it.state = abs(v - Double(cat.sc)) < 0.01 ? .on : .off
        }
        if #available(macOS 13.0, *), let li = loginItem {
            li.state = SMAppService.mainApp.status == .enabled ? .on : .off
        }
    }

    @objc private func callCat() { cat.summon() }
    @objc private func napTime() { cat.goSleep() }
    @objc private func chaseNow() { cat.startChase(duration: 12) }

    @objc private func toggleFollow() {
        cat.followCursor.toggle()
        defaults.set(cat.followCursor, forKey: "followCursor")
    }

    @objc private func toggleClickThrough() {
        cat.clickThrough.toggle()
        defaults.set(cat.clickThrough, forKey: "clickThrough")
    }

    @objc private func setSize(_ sender: NSMenuItem) {
        guard let v = (sender.representedObject as? NSNumber)?.doubleValue else { return }
        cat.sc = CGFloat(v)
        defaults.set(v, forKey: "scale")
        let size = panelSize()
        panel.setContentSize(size)
        view.frame = NSRect(origin: .zero, size: size)
        positionPanel()
    }

    @objc private func toggleHidden() {
        if panel.isVisible { panel.orderOut(nil) } else { panel.orderFrontRegardless() }
    }

    @objc private func toggleLogin() {
        if #available(macOS 13.0, *) {
            let svc = SMAppService.mainApp
            do {
                if svc.status == .enabled { try svc.unregister() } else { try svc.register() }
            } catch {
                NSSound.beep()
            }
        }
    }

    @objc private func quit() { NSApp.terminate(nil) }
    @objc private func screensChanged() { cat.refreshEnvironment() }
}

@main
struct MittyApp {
    @MainActor
    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        withExtendedLifetime(delegate) {
            app.run()
        }
    }
}
