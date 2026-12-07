import AppKit
import MittyCore

struct Particle {
    var text: String
    var color: NSColor
    var x: CGFloat
    var y: CGFloat
    var vx: CGFloat
    var vy: CGFloat
    var size: CGFloat
    var life: Double
    var age: Double = 0
}

enum Palette {
    static let heart = NSColor(calibratedRed: 1.0, green: 0.42, blue: 0.52, alpha: 1)
    static let accent = NSColor(calibratedRed: 0.96, green: 0.62, blue: 0.22, alpha: 1)
    static let sleepy = NSColor(calibratedRed: 0.55, green: 0.52, blue: 0.80, alpha: 1)
}
