import CoreGraphics

/// What a floating particle (heart, "z", "!"…) is coloured; the renderer picks the actual colour.
public enum ParticleColor: Sendable {
    case heart, accent, sleepy, angry
}

/// A short-lived text particle floating up from Mitty. Positions are relative to his anchor.
public struct Particle: Sendable {
    public var text: String
    public var color: ParticleColor
    public var x: CGFloat
    public var y: CGFloat
    public var vx: CGFloat
    public var vy: CGFloat
    public var size: CGFloat
    public var life: Double
    public var age: Double = 0

    public init(text: String, color: ParticleColor, x: CGFloat, y: CGFloat, vx: CGFloat, vy: CGFloat,
                size: CGFloat, life: Double) {
        self.text = text
        self.color = color
        self.x = x
        self.y = y
        self.vx = vx
        self.vy = vy
        self.size = size
        self.life = life
    }
}

