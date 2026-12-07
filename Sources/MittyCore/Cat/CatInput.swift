import CoreGraphics

/// What the user is doing, sampled each tick.
public struct CatInput: Sendable {
    /// Cursor position, in Cocoa screen coordinates.
    public var mouse: CGPoint
    public init(mouse: CGPoint) { self.mouse = mouse }
}
