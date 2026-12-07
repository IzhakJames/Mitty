import CoreGraphics

/// What the user is doing, sampled each tick.
public struct CatInput: Sendable {
    /// Cursor position, in Cocoa screen coordinates.
    public var mouse: CGPoint
    /// A mouse button is held anywhere: the user may be dragging a window (maybe his perch).
    public var mouseHeld: Bool
    public init(mouse: CGPoint, mouseHeld: Bool = false) {
        self.mouse = mouse
        self.mouseHeld = mouseHeld
    }
}
