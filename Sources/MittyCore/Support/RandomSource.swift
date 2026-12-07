/// Mitty's source of randomness: the system's in the app, a seeded one in tests so that a
/// run can be replayed exactly.
public struct RandomSource: RandomNumberGenerator {
    private let nextValue: () -> UInt64

    public init(_ next: @escaping () -> UInt64) { self.nextValue = next }

    public mutating func next() -> UInt64 { nextValue() }

    /// The system's generator (what `Double.random(in:)` uses by default).
    public static func system() -> RandomSource {
        var g = SystemRandomNumberGenerator()
        return RandomSource { g.next() }
    }

    /// A repeatable sequence (SplitMix64) from `seed`.
    public static func seeded(_ seed: UInt64) -> RandomSource {
        var state = seed
        return RandomSource {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return z ^ (z >> 31)
        }
    }
}
