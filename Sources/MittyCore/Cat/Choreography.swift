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
    /// Turning round while standing: looks over his shoulder toward you (sit index 1) and
    /// flips there, then turns the rest of the way. See `Cat.stepTurn`.
    public static let turnLook = Move("sit", [0, 1])
    public static let turnAway = Move("sit", [1, 0])

    // MARK: expansion pack 1
    public static let tailFlick = Move("tailflick", [0, 1, 2, 3, 2, 1])
    public static let groomStart = Move("groom", [0, 1, 1])
    public static let groomWipe = Move("groom", [2, 3, 2])
    public static let groomEnd = Move("groom", [1, 0])
    public static let yawn = Move("yawn", [0, 1, 2, 3, 0])

    // MARK: belly roll (bellyroll_1-24): standing, lie down, roll over, belly up, sit up
    /// Frames 1-10: from standing, lowers himself, lies on his side, rolls onto his back.
    public static let bellyRollDown = Move("bellyroll", Array(0...9))
    /// Frame 10: on his back, paws up, looking at you.
    public static let bellyRollLook = Move("bellyroll", [9])
    /// Frame 11 and back: his paws shift.
    public static let bellyRollPaws = Move("bellyroll", [10, 9])
    /// Frame 12: eyes closed for a moment.
    public static let bellyRollBlink = Move("bellyroll", [11])
    /// Frames 12-14: eyes squeezed shut, kneading the air (being petted).
    public static let bellyRollHappy = Move("bellyroll", [11, 12, 13, 12])
    /// Frames 15-24: rolls back onto his side and sits up side-on (ends like sit frame 4).
    public static let bellyRollUp = Move("bellyroll", Array(14...23))
    /// Up to frame 6 he's still on his paws (lying down, not yet on his side).
    public static let bellyRollLastUpright = 5
    /// Interrupted while lying down: back up from frame index `i` of `bellyRollDown`.
    public static func bellyRollStandUp(from i: Int) -> Move {
        Move("bellyroll", Array((0...min(max(i, 0), bellyRollLastUpright)).reversed()))
    }

    // MARK: carry (carry_1-20): picked up, carried, put down
    /// Frames 2-5: looks up at the hand, reaches up, is lifted off his paws.
    public static let carryPickup = Move("carry", [1, 2, 3, 4])
    /// Frames 6-8: hanging, eyes closing contentedly.
    public static let carryLift = Move("carry", [5, 6, 7])
    /// Frame 11: dozing in your hand.
    public static let carryRest = Move("carry", [10])
    /// Frames 13, 9, 13: a sleepy peek, eyes open, and closed again.
    public static let carryPeek = Move("carry", [12, 8, 12])
    /// Frames 9-14 and back: tail and paws swaying while he's moved around.
    public static let carrySwing = Move("carry", [8, 9, 10, 11, 12, 13, 12, 11, 10, 9])
    /// Frame 15: just let go, eyes wide.
    public static let carryDrop = Move("carry", [14])
    /// Frame 16: falling, legs reaching for the ground.
    public static let carryFall = Move("carry", [15])
    /// Frames 17-20: touches down, settles, sits side-on (ends like sit frame 4).
    public static let carryLand = Move("carry", [16, 17, 18, 19])
    /// Frame 17: touching down after a hard throw, before scampering on.
    public static let carryTouchDown = Move("carry", [16])

    /// All of the above, for tests.
    public static let all: [String: Move] = [
        "jumpTakeoff": jumpTakeoff, "jumpRising": jumpRising, "jumpFalling": jumpFalling,
        "jumpLanding": jumpLanding, "idleRest": idleRest, "idleBlink": idleBlink,
        "idleLookAround": idleLookAround, "idleWakeUp": idleWakeUp,
        "sitStandToFront": sitStandToFront, "sitStandToSide": sitStandToSide,
        "sitFrontToSide": sitFrontToSide, "sitSideToFront": sitSideToFront,
        "sitFrontToStand": sitFrontToStand, "sitSideToStand": sitSideToStand,
        "turnLook": turnLook, "turnAway": turnAway,
        "tailFlick": tailFlick, "groomStart": groomStart, "groomWipe": groomWipe, "groomEnd": groomEnd,
        "yawn": yawn,
        "bellyRollDown": bellyRollDown, "bellyRollLook": bellyRollLook, "bellyRollPaws": bellyRollPaws,
        "bellyRollBlink": bellyRollBlink, "bellyRollHappy": bellyRollHappy, "bellyRollUp": bellyRollUp,
        "carryPickup": carryPickup, "carryLift": carryLift, "carryRest": carryRest, "carryPeek": carryPeek,
        "carrySwing": carrySwing, "carryDrop": carryDrop, "carryFall": carryFall, "carryLand": carryLand,
        "carryTouchDown": carryTouchDown,
    ]
}

extension Moves {
    /// Animations he plays by name rather than through a `Move` (gaits, sleep, stretch, play).
    public static let playedByName = ["walk", "run", "sleep", "stretch", "play"]

    /// What in `lib` doesn't fit the moves: a missing animation, or a frame index past its end
    /// (`Player` would silently skip it). Empty when all is well. He still runs with problems,
    /// falling back to `idle`, so the app reports them rather than quitting.
    public static func problems(in lib: SpriteLibrary) -> [String] {
        var out: [String] = []
        var missing = Set<String>()
        for name in playedByName where lib.anims[name] == nil { missing.insert(name) }
        for (name, move) in all.sorted(by: { $0.key < $1.key }) {
            guard let anim = lib.anims[move.anim] else { missing.insert(move.anim); continue }
            let bad = move.frames.filter { $0 < 0 || $0 >= anim.frames.count }
            if !bad.isEmpty {
                out.append("Move “\(name)” uses frame \(bad.map { String($0 + 1) }.joined(separator: ", ")) of “\(move.anim)”, which has \(anim.frames.count).")
            }
        }
        return missing.sorted().map { "The animation “\($0)” is missing from the manifest." } + out
    }
}
