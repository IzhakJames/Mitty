import Foundation

struct Player {
    var anim: Anim
    var seq: [Int]
    var durations: [Double]
    var loop: Bool
    var pos = 0
    var t: Double = 0
    var finished = false

    init(anim: Anim, seq: [Int], durations: [Double], loop: Bool) {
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

    mutating func update(_ dt: Double) {
        guard !finished else { return }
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

    var frame: Frame { anim.frames[seq[pos]] }
    var name: String { anim.name }
}
