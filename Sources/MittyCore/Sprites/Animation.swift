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

/// An animation from the sprite manifest: its frames and how to place them.
public struct Anim: Sendable {
    public let name: String
    public let frames: [Frame]
    /// Canvas size of every frame, in sprite px.
    public let width: CGFloat
    public let height: CGFloat
    /// x of his body centre in the canvas, so he doesn't slide when the animation changes.
    public let anchorX: CGFloat
    /// Every animation faces right except `sleep`; the renderer mirrors as needed.
    public let facesRight: Bool
    /// For gaits (walk, run): how far a planted paw moves back per frame, in sprite px.
    /// Moving `stride * scale` per frame keeps his paws from skating; 0 if unknown.
    public let stride: CGFloat
    /// For animations where he's held (carry): where the cursor holds him, in sprite px:
    /// x ahead of the anchor (in the way he faces), y above the ground line.
    public let grab: CGPoint?

    public init(name: String, frames: [Frame], width: CGFloat, height: CGFloat,
                anchorX: CGFloat, facesRight: Bool, stride: CGFloat, grab: CGPoint? = nil) {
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
