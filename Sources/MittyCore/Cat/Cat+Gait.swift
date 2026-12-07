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
        showGait(name)
        let dx = tx - x
        let dist = max(0, abs(dx) - stopShort)
        if dist < 0.5 {
            gaitSpeed = 0
            return true
        }
        facingRight = dx > 0
        let d = CGFloat(dt)
        let accel = cruise / Cat.gaitEase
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
}
