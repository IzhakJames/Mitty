// MittyCore: the parts of Mitty that don't need a screen, so they can be tested with
// `swift test`. Code moves here from Sources/Mitty in PLAN.md tasks P1.3 and P1.4.

/// Where the app's resources live relative to the package, for tools and tests.
public enum MittyResources {
    /// Folder (inside the app bundle's Resources, or the repo's Resources) holding the frames.
    public static let framesFolder = "frames"
    /// The sprite manifest inside `framesFolder`.
    public static let manifestFile = "manifest.json"
}
