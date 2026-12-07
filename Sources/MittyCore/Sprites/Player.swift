/// Plays a sequence of an animation's frames, each shown for its own duration.
public struct Player: Sendable {
    public var anim: Anim
    /// Frame indices to show, in order (invalid indices are dropped).
    public var seq: [Int]
    /// Seconds each entry of `seq` is shown (at least 0.01).
    public var durations: [Double]
    public var loop: Bool
    /// Current position in `seq`, and time spent on it.
    public var pos = 0
    public var t: Double = 0
    /// A non-looping sequence has shown its last frame for its full duration.
    public var finished = false

    /// `durations` shorter than `seq` repeat their last value (0.1 s if empty).
    public init(anim: Anim, seq: [Int], durations: [Double], loop: Bool) {
        self.anim = anim
        var s: [Int] = []
        var d: [Double] = []
        for (i, idx) in seq.enumerated() where idx >= 0 && idx < anim.frames.count {
            s.append(idx)
            d.append(max(0.01, i < durations.count ? durations[i] : (durations.last ?? 0.1)))
        }
        if s.isEmpty { s = [0]; d = [0.1] }
        self.seq = s
        self.durations = d
        self.loop = loop
    }

    /// Advances by `dt` seconds, skipping as many frames as that covers.
    public mutating func update(_ dt: Double) {
        guard !finished, dt.isFinite, dt > 0 else { return }
        t += dt
        while t >= durations[pos] {
            t -= durations[pos]
            if pos + 1 < seq.count {
                pos += 1
            } else if loop {
                pos = 0
            } else {
                finished = true
                t = 0
                return
            }
        }
    }

    public var frame: Frame { anim.frames[seq[pos]] }
    /// Seconds until the frame shown changes (or the sequence finishes); infinite once finished.
    public var timeToNextFrame: Double { finished ? .infinity : max(0, durations[pos] - t) }
    public var name: String { anim.name }
}
