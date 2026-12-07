import MittyCore
import QuartzCore

/// The real time, from the same clock the 60 Hz tick uses.
final class SystemClock: Clock {
    var now: Double { CACurrentMediaTime() }
}
