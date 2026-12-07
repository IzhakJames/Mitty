/// A named run of frames from one animation (indices are 0-based; `sit_4.png` is index 3).
public struct Move: Sendable, Equatable {
    public let anim: String
    public let frames: [Int]

    public init(_ anim: String, _ frames: [Int]) {
        self.anim = anim
        self.frames = frames
    }

    /// The same animation's frames followed by `other`'s.
    public static func + (lhs: Move, rhs: Move) -> Move {
        precondition(lhs.anim == rhs.anim, "can't join \(lhs.anim) and \(rhs.anim)")
        return Move(lhs.anim, lhs.frames + rhs.frames)
    }
}

/// Every frame sequence Mitty plays, in one place, so tests can check them against the sprites.
/// (`Player` silently drops indices an animation doesn't have.) Durations stay with the
/// behaviours that use them.
public enum Moves {
    // MARK: jump (also used for falling and being carried)
    public static let jumpTakeoff = Move("jump", [0, 1])
    public static let jumpRising = Move("jump", [2])
    public static let jumpFalling = Move("jump", [3])
    public static let jumpLanding = Move("jump", [4, 5])

    // MARK: idle (sitting, facing you)
    public static let idleRest = Move("idle", [0])
    public static let idleBlink = Move("idle", [4, 5, 4, 0])
    public static let idleLookAround = Move("idle", [6, 0])
    /// Waking from a nap: eyes closed, half open, open.
    public static let idleWakeUp = Move("idle", [5, 4, 0])

    // MARK: sit: turning between standing, sitting side-on and sitting facing you
    /// The 3/4 view: sitting side-on. Front <-> side turns go through it.
    public static let sitSideFrame = 3
    public static let sitStandToFront = Move("sit", [0, 1, 2, 3, 4])
    public static let sitStandToSide = Move("sit", [0, 1, 2, 3])
    public static let sitFrontToSide = Move("sit", [4, 3])
    public static let sitSideToFront = Move("sit", [3, 4])
    public static let sitFrontToStand = Move("sit", [4, 3, 2, 1, 0])
    public static let sitSideToStand = Move("sit", [3, 2, 1, 0])

    // MARK: expansion pack 1
    public static let tailFlick = Move("tailflick", [0, 1, 2, 3, 2, 1])
    public static let groomStart = Move("groom", [0, 1, 1])
    public static let groomWipe = Move("groom", [2, 3, 2])
    public static let groomEnd = Move("groom", [1, 0])
    public static let yawn = Move("yawn", [0, 1, 2, 3, 0])
    public static let rollOver = Move("roll", [0, 0, 1, 2])
    public static let rollWiggle = Move("roll", [2, 3, 3, 2, 3])
    public static let rollBack = Move("roll", [3, 2, 1, 0])

    /// All of the above, for tests.
    public static let all: [String: Move] = [
        "jumpTakeoff": jumpTakeoff, "jumpRising": jumpRising, "jumpFalling": jumpFalling,
        "jumpLanding": jumpLanding, "idleRest": idleRest, "idleBlink": idleBlink,
        "idleLookAround": idleLookAround, "idleWakeUp": idleWakeUp,
        "sitStandToFront": sitStandToFront, "sitStandToSide": sitStandToSide,
        "sitFrontToSide": sitFrontToSide, "sitSideToFront": sitSideToFront,
        "sitFrontToStand": sitFrontToStand, "sitSideToStand": sitSideToStand,
        "tailFlick": tailFlick, "groomStart": groomStart, "groomWipe": groomWipe, "groomEnd": groomEnd,
        "yawn": yawn, "rollOver": rollOver, "rollWiggle": rollWiggle, "rollBack": rollBack,
    ]
}
