import Foundation

/// How he gets from one pose to another (`Cat.setPose`).
enum PoseVia: String, Sendable {
    /// In-between frames took him there: the frame he shows already has the new pose.
    case frames
    /// A crossfade (`startFade`) blends the two, for poses with no frames in between.
    case fade
    /// He leaves the ground (jump, fall, pickup): standing as far as his pose goes. From lying
    /// it needs a crossfade too.
    case airborne
    /// He appears somewhere new (summoned to the cursor, rescued by the watchdog) and drops in:
    /// there's nothing on screen to get from one pose to the other.
    case appear
}

/// Every pose change he's allowed, and how. CLAUDE.md: don't crossfade between poses that have
/// in-between frames; crossfades are only for lying ↔ sitting (and into the belly roll, which
/// starts from standing and so isn't a pose change).
enum PoseTransitions {
    struct Pair: Hashable { let from: Pose; let to: Pose }

    static let allowed: [Pair: Set<PoseVia>] = [
        Pair(from: .standing, to: .sitting): [.frames],               // sit frames 0 → 3/4, carry landing
        Pair(from: .sitting, to: .standing): [.frames, .airborne, .appear],   // sit frames 3/4 → 0; picked up
        Pair(from: .sitting, to: .lying): [.fade],                    // curling up to sleep
        Pair(from: .lying, to: .sitting): [.fade, .frames],           // waking; rolling up from belly up
        Pair(from: .standing, to: .lying): [.frames],                 // the belly roll down
        Pair(from: .lying, to: .standing): [.airborne, .appear],      // startled awake, picked up, window gone
    ]

    /// Whether `frame` (the manifest pose of the frame shown) counts as being in `pose`.
    static func shows(_ frame: AnimPose, _ pose: Pose) -> Bool {
        switch pose {
        case .standing: return frame == .standing
        case .sitting: return frame.isSeated
        case .lying: return frame == .lying
        }
    }

    /// Why a change isn't allowed, or nil if it is.
    static func problem(from: Pose, to: Pose, via: PoseVia, showing frame: AnimPose, fading: Bool) -> String? {
        if from == to { return nil }
        guard allowed[Pair(from: from, to: to)]?.contains(via) == true else {
            return "\(from) → \(to) via \(via) isn't in the table"
        }
        switch via {
        case .frames where !shows(frame, to):
            return "\(from) → \(to) via frames, but the frame shown is \(frame)"
        case .fade where !fading:
            return "\(from) → \(to) via fade, with no crossfade running"
        case .airborne where from == .lying && !fading:
            return "lying → airborne with no crossfade"
        default:
            return nil
        }
    }
}
