import os

/// Mitty's log, in Console.app under the subsystem `com.izhak.mitty`
/// (`/usr/bin/log stream --predicate 'subsystem == "com.izhak.mitty"'`).
public enum Log {
    /// The cat: state changes (debug) and watchdog rescues (notice).
    public static let cat = Logger(subsystem: "com.izhak.mitty", category: "cat")
    /// The app: loading sprites, displays.
    public static let app = Logger(subsystem: "com.izhak.mitty", category: "app")
    /// Intervals around each tick and draw, for Instruments' os_signpost / Points of Interest.
    public static let perf = OSSignposter(subsystem: "com.izhak.mitty", category: "perf")
}
