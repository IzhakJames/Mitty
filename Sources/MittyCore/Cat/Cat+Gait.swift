import CoreGraphics
import Foundation

extension Cat {
    // MARK: walking and running
    //
    // Gait frames advance by distance, not time: one frame per `stride × sc` points travelled
    // (the manifest's stride: how far a planted paw moves back per frame), so his paws never
    // skate, whatever his speed. That lets his speed change smoothly: he speeds up over
    // `gaitEase` seconds when he sets off and slows to a stop where he's going.

    /// Seconds to reach full speed from a standstill, and to stop from it.
    static let gaitEase: CGFloat = 0.25
    /// He never creeps slower than this (pt/s at scale 1) while on his way.
    static let minGaitSpeed: CGFloat = 25

    /// Starts showing `name` (walk or run) from its first frame, unless it's already playing.
    func showGait(_ name: String) {
        guard player.name != name else { return }
        // one "second" per frame: `stepGait` advances it by distance / stride
        play(name, dur: 1, loop: true)
    }

    /// Moves him toward `tx` along the ground at up to `cruise` pt/s, in gait `name`, for `dt`
    /// seconds: speeding up at most `cruise / gaitEase` per second, and slowing so he stops
    /// `stopShort` points before `tx`. Returns true once he's there (within 0.5 pt).
    @discardableResult
    func stepGait(toward tx: CGFloat, cruise: CGFloat, gait name: String, dt: Double, stopShort: CGFloat = 0) -> Bool {
        let dx = tx - x
        let dist = max(0, abs(dx) - stopShort)
        let d = CGFloat(dt)
        let accel = cruise / Cat.gaitEase
        // going the other way: slow down, look round, turn (see `stepTurn`)
        if turning == nil && dist >= 0.5 && (dx > 0) != facingRight { turning = .braking }
        if turning != nil {
            stepTurn(wantRight: dx > 0, brake: 2 * accel, gait: name, dt: dt)
            return false
        }
        showGait(name)
        if dist < 0.5 {
            gaitSpeed = 0
            return true
        }
        let want = min(cruise, (2 * accel * dist).squareRoot())    // what still lets him stop in time
        if gaitSpeed < want {
            gaitSpeed = min(want, gaitSpeed + accel * d)
        } else {
            gaitSpeed = max(want, gaitSpeed - accel * d)
        }
        gaitSpeed = max(gaitSpeed, min(cruise, Cat.minGaitSpeed * sc))
        let step = min(dist, gaitSpeed * d)
        x += dx > 0 ? step : -step
        let stride = lib[name].stride * sc
        player.update(stride > 0 ? Double(step / stride) : dt / 0.1)     // no stride: 10 frames/s
        if step >= dist {
            gaitSpeed = 0
            return true
        }
        return false
    }

    // MARK: turning round
    //
    // He doesn't flip on the spot: he slows to a stop, looks round over his shoulder (sit frames
    // 0 → 1, standing with his head turned toward you), flips while he faces you, turns the rest
    // of the way (1 → 0) and sets off again from a standstill.

    enum TurnPhase { case braking, looking, turned }

    /// Seconds for each half of the turn (0 → 1, then 1 → 0).
    static let turnFrames: [Double] = [0.07, 0.12]

    func stepTurn(wantRight: Bool, brake: CGFloat, gait name: String, dt: Double) {
        switch turning {
        case .braking:
            if wantRight == facingRight {                 // changed his mind: carry on
                turning = nil
                return
            }
            if gaitSpeed > 0 {
                showGait(name)
                gaitSpeed = max(0, gaitSpeed - brake * CGFloat(dt))
                let step = gaitSpeed * CGFloat(dt)
                x += facingRight ? step : -step
                let stride = lib[name].stride * sc
                player.update(stride > 0 ? Double(step / stride) : dt / 0.1)
                return
            }
            play(Moves.turnLook, durs: Cat.turnFrames, loop: false)
            turning = .looking
        case .looking:
            player.update(dt)
            guard player.finished else { return }
            facingRight = wantRight                       // he's looking at you: flip now
            play(Moves.turnAway, durs: Cat.turnFrames.reversed(), loop: false)
            turning = .turned
        case .turned:
            player.update(dt)
            guard player.finished else { return }
            turning = nil
            showGait(name)
        case nil:
            break
        }
    }
}
