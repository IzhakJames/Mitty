import CoreGraphics
import Foundation

// MARK: - Mitty

public enum Pose: Sendable { case standing, sitting, lying }
public enum CatState: Sendable { case idle, oneShot, hold, move, sleep, play, air, dragged, chase, chaseWatch }
/// While he's held (`CatState.dragged`): reaching up and being lifted, his eyes closing,
/// then hanging from the cursor.
enum CarryPhase { case pickup, lift, held }

/// Mitty: his state machine, physics and behaviour. Drive him with `tick(dt:input:)` and
/// the interaction methods; draw him from `player`, `fade`, `particles` and his position.
@MainActor
public final class Cat {
    public static let footPad: CGFloat = 4       // transparent rows under the paws in every frame
    public static let fadeTime = 0.12

    public let lib: SpriteLibrary
    let env: World
    let clock: Clock
    var rng: RandomSource
    /// His size: 1 = the sprites' pixel size in points.
    public var sc: CGFloat

    public internal(set) var x: CGFloat = 0
    public internal(set) var y: CGFloat = 0
    var vx: CGFloat = 0
    var vy: CGFloat = 0
    var facingRight = true
    /// Only `setPose` changes it, checked against `PoseTransitions`.
    public private(set) var pose: Pose = .standing
    /// Pose changes `PoseTransitions` doesn't allow (tests expect none), and how many changes
    /// there have been.
    var poseViolations: [String] = []
    var poseChanges = 0
    public internal(set) var state: CatState = .air {
        didSet {
            stateSince = activeTime          // any new plan counts as progress, even the same state
            if state != oldValue { Log.cat.debug("state \(String(describing: oldValue)) → \(String(describing: self.state))") }
        }
    }
    public internal(set) var player: Player
    /// The previous frame fading out over `fadeTime`, during a crossfade.
    public internal(set) var fade: (frame: Frame, anim: Anim, flip: Bool, t: Double)?
    public internal(set) var particles: [Particle] = []

    // plans
    var next: (() -> Void)?
    var airThen: (() -> Void)?
    var moveTarget: CGFloat?
    var moveRun = false
    /// His speed along the ground while walking or running (pt/s); see `stepGait`.
    var gaitSpeed: CGFloat = 0
    /// The speed his next walk or run starts at (a hard throw lands him running).
    var nextGaitSpeed: CGFloat = 0
    /// Where he is in turning round while walking or running, if he is (`stepTurn`).
    var turning: TurnPhase?
    var arrive: (() -> Void)?
    var stateUntil: Double = 0
    var supportID = 0

    // mood & timers
    var energy: Double = 0
    var chaseUntil: Double = 0
    var chaseCooldown: Double = 0
    var jumpCooldown: Double = 0
    var pounceCooldown: Double = 0
    var nextZ: Double = 0
    private var nextHeart: Double = 0
    private var petAccum: Double = 0
    var clickTimes: [Double] = []
    var envTimer: Double = 0
    var lastInteraction: Double = 0
    var inBellyRoll = false
    /// Until when he shows his happy face on his back (being petted).
    var happyUntil: Double = 0
    /// 0…1: goes up with gentle clicks and petting, fades over minutes; makes belly rolls likelier.
    var affection: Double = 0
    // watchdog (Cat+Watchdog): seconds ticked (each step capped), when `state` was last set,
    // how long he's been off every screen, and what it rescued him from (newest last)
    var activeTime: Double = 0
    var stateSince: Double = 0
    var lostFor: Double = 0
    var recoveries: [String] = []
    /// A behaviour held for measuring (`pin(_:)`), or nil for his own choices.
    public internal(set) var scenario: Scenario?
    /// Low Power Mode: calmer (fewer runs, chases and games, more naps). The app also caps
    /// ticking at 30 Hz then.
    public var lowPower = false
    /// From the last tick's input: a mouse button held anywhere.
    var mouseHeld = false
    var particleSerial = 0
    var sideSitting = false   // seated side-on (groom, yawn, tail flick…) vs facing you
    var lastFlip: Double = 0

    // mouse
    private(set) var mouse = CGPoint.zero
    var mouseSpeed: CGFloat = 0
    public internal(set) var isDragging = false
    /// While held: his position minus the cursor's, easing from where he was grabbed to
    /// `grabTarget` (hanging from his grab point).
    var grab = CGPoint.zero
    var grabTarget = CGPoint.zero
    var dragPoint = CGPoint.zero
    var dragSamples: [(Double, CGPoint)] = []
    var dragVelocity = CGPoint.zero
    var carryPhase = CarryPhase.pickup
    var lastCarryMove: Double = 0
    /// Falling after being let go (plays the carry frames, lands with `Moves.carryLand`).
    var droppedFromCarry = false
    /// His sideways speed when he last touched down (pt/s).
    var landingVX: CGFloat = 0
    /// How far he'd fallen when he last touched down, from his speed then (pt).
    var landingDrop: CGFloat = 0
    /// How far he's swinging while held, in radians (counterclockwise on screen), around
    /// `tiltPivot`. Eases back to 0 once he's let go.
    public internal(set) var tilt: CGFloat = 0
    var tiltSpeed: CGFloat = 0

    public var clickThrough = false
    public var followCursor = false {
        didSet {
            if followCursor { startChase(duration: .infinity) } else { chaseUntil = 0 }
        }
    }

    var now: Double { clock.now }
    public var chasing: Bool { now < chaseUntil }
    var gravity: CGFloat { 2400 }
    var walkSpeed: CGFloat { 90 * sc }
    var runSpeed: CGFloat { 250 * sc }
    var chaseWalkSpeed: CGFloat { walkSpeed * 1.6 }
    var chaseRunSpeed: CGFloat { runSpeed * 1.15 }
    var margin: CGFloat { 45 * sc }

    /// `mouse` is where the cursor is now; he starts by dropping in above it.
    public init(lib: SpriteLibrary, scale: CGFloat, world: World, clock: Clock, rng: RandomSource, mouse m: CGPoint) {
        self.lib = lib
        self.sc = scale
        self.env = world
        self.clock = clock
        self.rng = rng
        self.player = Player(anim: lib[Moves.jumpFalling.anim], seq: Moves.jumpFalling.frames, durations: [1], loop: true)
        energy = Double.random(in: 0.6...1.0, using: &self.rng)
        lastInteraction = clock.now
        mouse = m
        env.refresh(around: m, catHeight: 100 * scale)
        x = min(max(m.x, env.minX + 60), env.maxX - 60)
        y = max(env.floorY, env.ceiling - 100 * scale)
        facingRight = Bool.random(using: &self.rng)
    }

    // MARK: animation helpers

    /// Whether `anim` must be mirrored to face his way.
    public func flip(for anim: Anim) -> Bool { facingRight != anim.facesRight }


    /// Changes his pose `via` frames, a crossfade or leaving the ground; changes the table
    /// doesn't allow are logged and recorded in `poseViolations`.
    func setPose(_ new: Pose, via: PoseVia, caller: String = #function) {
        guard new != pose else { return }
        let shown = player.anim.pose(atFrame: player.seq[player.pos])
        if let p = PoseTransitions.problem(from: pose, to: new, via: via, showing: shown, fading: fade != nil) {
            let msg = "\(p) (\(player.name) frame \(player.seq[player.pos]), in \(caller))"
            Log.cat.error("pose: \(msg, privacy: .public)")
            if poseViolations.count < 100 { poseViolations.append(msg) }
        }
        poseChanges += 1
        pose = new
    }

    func startFade() {
        fade = (player.frame, player.anim, flip(for: player.anim), Cat.fadeTime)
    }

    func play(_ name: String, seq: [Int]? = nil, dur: Double = 0.1, durs: [Double]? = nil, loop: Bool) {
        let a = lib[name]
        let sq = seq ?? Array(0..<a.frames.count)
        let ds = durs ?? Array(repeating: dur, count: sq.count)
        player = Player(anim: a, seq: sq, durations: ds, loop: loop)
        // how he's sitting once this has played: side-on or not (manifest pose of the last frame)
        sideSitting = a.pose(atFrame: player.seq.last ?? 0) == .sideSitting
    }

    func oneShot(_ name: String, seq: [Int]? = nil, dur: Double = 0.1, durs: [Double]? = nil,
                         then: @escaping () -> Void) {
        play(name, seq: seq, dur: dur, durs: durs, loop: false)
        state = .oneShot
        next = then
    }

    /// Loop an animation for a while, then continue with `then`.
    func hold(_ name: String, seq: [Int], dur: Double, for duration: Double,
                      then: @escaping () -> Void) {
        play(name, seq: seq, dur: dur, loop: true)
        state = .hold
        stateUntil = now + duration
        next = then
    }

    func play(_ move: Move, dur: Double = 0.1, durs: [Double]? = nil, loop: Bool) {
        play(move.anim, seq: move.frames, dur: dur, durs: durs, loop: loop)
    }

    func oneShot(_ move: Move, dur: Double = 0.1, durs: [Double]? = nil, then: @escaping () -> Void) {
        oneShot(move.anim, seq: move.frames, dur: dur, durs: durs, then: then)
    }

    func hold(_ move: Move, dur: Double, for duration: Double, then: @escaping () -> Void) {
        hold(move.anim, seq: move.frames, dur: dur, for: duration, then: then)
    }

    /// Get him sitting, either facing you (`side == false`) or side-on. Turns use the
    /// in-between frames of the sit animation instead of blending two poses together.
    func ensureSitting(side: Bool = false, _ then: @escaping () -> Void) {
        switch pose {
        case .lying:
            startFade()        // lying -> sitting has no in-between frames, so blend briefly
            setPose(.sitting, via: .fade)
            then()
        case .standing:
            oneShot(side ? Moves.sitStandToSide : Moves.sitStandToFront, dur: 0.085) { [unowned self] in
                self.setPose(.sitting, via: .frames)
                then()
            }
        case .sitting:
            if player.anim.blendsOut { startFade() }
            if side && !sideSitting {
                oneShot(Moves.sitFrontToSide, durs: [0.08, 0.12]) { then() }
            } else if !side && sideSitting {
                oneShot(Moves.sitSideToFront, durs: [0.12, 0.08]) { then() }
            } else {
                then()
            }
        }
    }

    func ensureStanding(_ then: @escaping () -> Void) {
        if pose == .standing { then(); return }
        if pose == .lying || player.anim.blendsOut { startFade() }
        if pose == .lying { setPose(.sitting, via: .fade) }      // no frames from lying: blend to sitting
        let move = (sideSitting && pose == .sitting) ? Moves.sitSideToStand : Moves.sitFrontToStand
        oneShot(move, dur: 0.075) { [unowned self] in
            self.setPose(.standing, via: .frames)
            then()
        }
    }

    /// Face toward a point, but don't flip back and forth when it's right on top of him.
    func face(toward px: CGFloat) {
        let dx = px - x
        guard abs(dx) > 30 * sc, now - lastFlip > 0.6 else { return }
        let right = dx > 0
        if right != facingRight {
            facingRight = right
            lastFlip = now
        }
    }

    func clampX(_ v: CGFloat) -> CGFloat {
        min(max(v, env.minX + margin), env.maxX - margin)
    }

    /// Play a gait at the frame rate that matches his speed, so planted paws stay put on
    /// the ground: each frame he moves exactly one stride (scaled to his size).
    func rebuildIdle() {
        var move = Moves.idleRest
        var durs: [Double] = [Double.random(in: 1.2...3.5, using: &rng)]
        if Double.random(in: 0..<1, using: &rng) < 0.7 {            // blink
            move = move + Moves.idleBlink
            durs += [0.06, 0.12, 0.06, Double.random(in: 0.8...2.5, using: &rng)]
        }
        if Double.random(in: 0..<1, using: &rng) < 0.15 {           // perk up and look around
            move = move + Moves.idleLookAround
            durs += [Double.random(in: 0.8...1.6, using: &rng), 0.6]
        }
        play(move, durs: durs, loop: false)
    }

    // MARK: main update

    /// How often he re-reads the windows (reading the list is the costliest thing he does):
    /// 10 times a second while a button is held and he's on a window (it may be being dragged),
    /// every 5 s asleep, else every second. He also re-reads before each decision.
    func envRefreshInterval(mouseHeld: Bool) -> Double {
        if mouseHeld && supportID != 0 { return 0.1 }
        return state == .sleep ? 5 : 1
    }

    /// Whether he's standing on a window rather than the Dock.
    public var onWindow: Bool { supportID != 0 }

    public func refreshEnvironment() {
        env.refresh(around: CGPoint(x: x, y: y + 5), catHeight: 95 * sc)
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
            if state == .move || state == .chase { speed = gaitSpeed }
            fall(withVX: (facingRight ? 1 : -1) * speed * 0.8)
        } else {
            y = sup.y
            supportID = sup.id
        }
    }

    private func updateMouse(_ dt: Double, to m: CGPoint) {
        guard m.x.isFinite, m.y.isFinite else { return }
        let dx = m.x - mouse.x
        let dy = m.y - mouse.y
        let inst = sqrt(dx * dx + dy * dy) / CGFloat(max(dt, 0.001))
        mouseSpeed = mouseSpeed * 0.8 + inst * 0.2
        mouse = m
    }

    private func updateMove(_ dt: Double) {
        guard let tx = moveTarget else { finishMove(); return }
        energy -= dt / (moveRun ? 300 : 900)
        if stepGait(toward: tx, cruise: moveRun ? runSpeed : walkSpeed, gait: moveRun ? "run" : "walk", dt: dt) {
            x = tx
            finishMove()
        }
    }

    /// One step of flight. Positions follow the exact parabola for constant gravity, so where he
    /// lands doesn't depend on the tick rate; when he crosses a surface he's put where the arc
    /// meets it, not wherever the end of the step would have taken him.
    private func updateAir(_ dt: Double) {
        let d = CGFloat(dt)
        let g = gravity
        let prevX = x
        let prevY = y
        let vy0 = vy
        x += vx * d
        y += vy0 * d - 0.5 * g * d * d
        vy -= g * d
        let lo = env.minX + margin
        let hi = env.maxX - margin
        var hitWall = false
        if x < lo { x = lo; vx = abs(vx) * 0.3; hitWall = true }
        if x > hi { x = hi; vx = -abs(vx) * 0.3; hitWall = true }
        if droppedFromCarry && abs(vx) > 30 * sc && (vx > 0) != facingRight {
            facingRight = vx > 0          // bounced off the side of the screen: face the new way
        }
        var hitCeiling = false
        if y > env.ceiling - 95 * sc { y = env.ceiling - 95 * sc; vy = min(vy, 0); hitCeiling = true }
        if droppedFromCarry {
            if vy < -250 && player.seq != Moves.carryFall.frames { play(Moves.carryFall, loop: true) }
        } else if vy <= 0 && player.seq.first != Moves.jumpFalling.frames.first {
            play(Moves.jumpFalling, loop: true)
        }
        // he lands when his lowest pixel touches down (hanging frames don't reach the ground line)
        let gap = droppedFromCarry ? hangGap * sc : 0
        guard vy <= 0, var s = env.landing(x: x, fromY: prevY + gap, toY: y + gap) else { return }
        if !hitWall && !hitCeiling {
            // where the arc meets the surface: x there, then make sure that's the surface he meets
            for _ in 0..<2 {
                let t = Cat.timeToFall(from: prevY, to: s.y - gap, vy: vy0, gravity: g, within: d)
                let xt = prevX + vx * t
                guard let s2 = env.landing(x: xt, fromY: prevY + gap, toY: y + gap) else { break }
                x = xt
                if s2 == s { break }
                s = s2
            }
        }
        y = s.y
        supportID = s.id
        landingVX = vx
        landingDrop = vy * vy / (2 * g)
        vx = 0
        vy = 0
        land()
    }

    /// When, within a step of `d` seconds that starts at height `y0` going up at `vy`, the
    /// parabola comes down to height `y1` (the later crossing; `d` if it doesn't).
    static func timeToFall(from y0: CGFloat, to y1: CGFloat, vy: CGFloat, gravity g: CGFloat, within d: CGFloat) -> CGFloat {
        // y0 + vy t - g t² / 2 = y1
        let disc = vy * vy + 2 * g * (y0 - y1)
        guard disc >= 0, g > 0 else { return d }
        let t = (vy + disc.squareRoot()) / g
        return t.isFinite ? min(max(t, 0), d) : d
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
        affection = min(1, affection + 0.04)
        spawnHearts(1)
        if petAccum > 2.5 && state == .idle && pose == .sitting
            && Double.random(in: 0..<1, using: &rng) < 0.25 + 0.35 * affection,
           let spot = bellyRollSpot(), abs(spot.x - x) < 1 {
            // happy enough to roll over right here (not if he'd have to walk away from your hand)
            petAccum = 0
            cancelPlans()
            bellyRoll(canWalk: false)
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
            let wasHappy = now < happyUntil
            happyUntil = now + 1.2
            if !wasHappy { rebuildBellyUp() }    // eyes squeezed shut, kneading the air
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

    /// Advances him by `dt` seconds; `input` is what the user is doing right now.
    public func tick(dt rawDT: Double, input: CatInput) {
        // a bad clock reading does nothing; a long gap (the Mac waking) counts as one second
        guard rawDT.isFinite, rawDT > 0 else { return }
        let dt = min(rawDT, Cat.maxStep)
        activeTime += dt
        let t = now
        mouseHeld = input.mouseHeld
        updateMouse(dt, to: input.mouse)
        envTimer += dt
        if envTimer >= envRefreshInterval(mouseHeld: input.mouseHeld) {
            envTimer = 0
            refreshEnvironment()
        }
        if var f = fade {
            f.t -= dt
            fade = f.t > 0 ? f : nil
        }
        if state != .sleep { energy = max(0, energy - dt / 1200) }
        affection = max(0, affection - dt / 600)
        if state != .dragged { relaxTilt(dt) }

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
            if inBellyRoll && player.finished { rebuildBellyUp() }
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
            if t > stateUntil { sitIdle(Double.random(in: 2...5, using: &rng)) }
        case .air:
            updateAir(dt)
        case .dragged:
            updateCarry(dt)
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
        if state != .move && state != .chase { gaitSpeed = 0; turning = nil }     // stopped
        checkSupport()
        updatePetting(dt)
        maybeStartChase(dt)
        updateParticles(dt)
        watchdog(dt, cursor: input.mouse)
    }
}
