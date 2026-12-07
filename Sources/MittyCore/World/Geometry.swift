import CoreGraphics

/// A display, in Cocoa screen coordinates (origin at the bottom left of the main display, y up).
public struct ScreenInfo: Sendable, Equatable {
    public var frame: CGRect
    /// The frame minus the menu bar and the Dock.
    public var visibleFrame: CGRect

    public init(frame: CGRect, visibleFrame: CGRect) {
        self.frame = frame
        self.visibleFrame = visibleFrame
    }
}

/// An on-screen window as the window server reports it (`CGWindowListCopyWindowInfo`), unfiltered.
/// Missing fields are nil, so the filtering rules live in one place (`World.surfaces`).
public struct WindowInfo: Sendable, Equatable {
    public var number: Int
    public var ownerPID: Int32?
    public var layer: Int?
    public var alpha: Double?
    /// In window-server coordinates: origin at the top left of the first display, y down.
    public var bounds: CGRect?

    public init(number: Int, ownerPID: Int32? = nil, layer: Int? = 0, alpha: Double? = 1, bounds: CGRect?) {
        self.number = number
        self.ownerPID = ownerPID
        self.layer = layer
        self.alpha = alpha
        self.bounds = bounds
    }
}

/// Something Mitty can stand on: the floor (the top of the Dock) or a window's top edge.
public struct Surface: Sendable, Equatable {
    /// 0 for the floor, otherwise the window's number.
    public let id: Int
    public let minX: CGFloat
    public let maxX: CGFloat
    public let y: CGFloat

    public init(id: Int, minX: CGFloat, maxX: CGFloat, y: CGFloat) {
        self.id = id
        self.minX = minX
        self.maxX = maxX
        self.y = y
    }
}

/// Where the world's screens and windows come from: the real system in the app, made-up
/// layouts in tests.
@MainActor
public protocol WorldSource: AnyObject {
    /// All displays; the first is the one with the menu bar (window-server coordinates start there).
    var screens: [ScreenInfo] { get }
    /// The display with the active window, if known.
    var mainScreen: ScreenInfo? { get }
    /// On-screen windows, front to back.
    func windows() -> [WindowInfo]
}
