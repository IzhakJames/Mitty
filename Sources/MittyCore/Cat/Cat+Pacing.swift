import CoreGraphics
import Foundation

/// How often the app should tick him: every display frame while he's moving fast, at 30 Hz
/// for slower motion, and otherwise only when something is due (`Pace.calm`).
public enum Pace: Equatable, Sendable {
    case fast       // 60 Hz: flying, carried, running, chasing, crossfading, swinging
    case smooth     // 30 Hz: walking, watching the cursor, being petted
    /// Nothing moves between frames: tick again in this many seconds.
    case calm(Double)
}

extension Cat {
    /// The longest he goes without a tick, so slow work (window checks, the watchdog, mood)
    /// still runs, and anything this misses is caught soon.
    static let maxCalmDelay = 0.5
    /// How near the cursor (pt, at scale 1) must be for the app to wake him as it moves.
    public var attentionRadius: CGFloat { 450 * sc }

    /// How soon he needs the next tick, given what he's doing now.
    public var pace: Pace {
        switch state {
        case .air, .dragged, .chase:
            return .fast
        case .move:
            if moveRun { return .fast }
        case .chaseWatch:
            return .smooth
        default:
            break
        }
        if isDragging || fade != nil || tilt != 0 { return .fast }
        if state == .move || contains(point: mouse) { return .smooth }
        if mouseHeld && supportID != 0 { return .smooth }    // his window may be being dragged
        // calm: until his frame changes, his plan's time is up, or the next "z"
        var due = min(player.timeToNextFrame, Cat.maxCalmDelay)
        if [.idle, .hold, .sleep, .play].contains(state) { due = min(due, max(0, stateUntil - now)) }
        if state == .sleep { due = min(due, max(0, nextZ - now)) }
        return .calm(max(due, 1.0 / 60))
    }
}
