import CoreGraphics

/// One frame of an animation.
public struct Frame: @unchecked Sendable {    // CGImage is immutable
    /// Position in its animation's frame list.
    public let index: Int
    public let image: CGImage
    /// Solid pixels, for hit-testing clicks.
    public let mask: AlphaMask

    public init(index: Int, image: CGImage, mask: AlphaMask) {
        self.index = index
        self.image = image
        self.mask = mask
    }

    public init(index: Int, image: CGImage) {
        self.init(index: index, image: image, mask: AlphaMask(image: image))
    }
}

/// The pose he's in during an animation (manifest `pose` / `framePoses`). For seated poses,
/// the way he sits: side-on or facing you; `held`: in the air, picked up.
public enum AnimPose: String, Sendable, CaseIterable {
    case standing, sideSitting, frontSitting, lying, held

    public var isSeated: Bool { self == .sideSitting || self == .frontSitting }
}

/// How an animation is played (manifest `kind`): a gait's frame time follows his speed
/// (it needs a `stride`), a loop repeats, a one-shot plays through.
public enum AnimKind: String, Sendable, CaseIterable {
    case gait, loop, oneShot
}

/// An animation from the sprite manifest: its frames and how to place them.
public struct Anim: Sendable {
    public let name: String
    public let frames: [Frame]
    /// Canvas size of every frame, in sprite px.
    public let width: CGFloat
    public let height: CGFloat
    /// x of his body centre in the canvas, so he doesn't slide when the animation changes.
    public let anchorX: CGFloat
    /// Which way the art faces (every animation but `sleep` faces right); the renderer mirrors
    /// as needed.
    public let facesRight: Bool
    /// The pose in each frame (manifest `framePoses`, else `pose` for all; standing if neither).
    public let framePoses: [AnimPose]
    public let kind: AnimKind
    /// Drawn in another style than the sit frames it hands over to (the belly roll and carry
    /// sheets): blend briefly when leaving it.
    public let blendsOut: Bool
    /// For gaits (walk, run): how far a planted paw moves back per frame, in sprite px.
    /// Moving `stride * scale` per frame keeps his paws from skating; 0 if unknown.
    public let stride: CGFloat
    /// For animations where he's held (carry): where the cursor holds him, in sprite px:
    /// x ahead of the anchor (in the way he faces), y above the ground line.
    public let grab: CGPoint?

    /// The pose in frame `index` (clamped to the frames there are).
    public func pose(atFrame index: Int) -> AnimPose {
        framePoses.isEmpty ? .standing : framePoses[min(max(index, 0), framePoses.count - 1)]
    }

    public init(name: String, frames: [Frame], width: CGFloat, height: CGFloat,
                anchorX: CGFloat, facesRight: Bool = true, stride: CGFloat = 0, grab: CGPoint? = nil,
                pose: AnimPose = .standing, framePoses: [AnimPose]? = nil, kind: AnimKind = .oneShot,
                blendsOut: Bool = false) {
        self.framePoses = framePoses ?? Array(repeating: pose, count: max(frames.count, 1))
        self.kind = kind
        self.blendsOut = blendsOut
        self.name = name
        self.frames = frames
        self.width = width
        self.height = height
        self.anchorX = anchorX
        self.facesRight = facesRight
        self.stride = stride
        self.grab = grab
    }
}
