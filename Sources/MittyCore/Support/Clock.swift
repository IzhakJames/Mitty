/// Where Mitty gets the time from (seconds, any fixed origin; only differences matter).
public protocol Clock: AnyObject {
    var now: Double { get }
}

/// A clock that only moves when told to, for tests and simulations.
public final class ManualClock: Clock {
    public var now: Double
    public init(now: Double = 1000) { self.now = now }
    public func advance(by seconds: Double) { now += seconds }
}
