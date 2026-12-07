import Foundation
import ImageIO

/// All of Mitty's animations, loaded from a frames folder (`manifest.json` plus PNGs).
/// Immutable once loaded.
public final class SpriteLibrary: Sendable {
    public enum LoadError: Error, Equatable {
        case unreadableManifest(URL)
        case noIdleAnimation
    }

    public let anims: [String: Anim]
    /// Furthest any frame reaches left or right of its anchor, and the tallest canvas (sprite px).
    public let maxHalfWidth: CGFloat
    public let maxHeight: CGFloat

    /// The frames folder bundled in an app: `Contents/Resources/frames`.
    public static func bundledFramesURL(in bundle: Bundle = .main) -> URL? {
        bundle.resourceURL?.appendingPathComponent(MittyResources.framesFolder)
    }

    /// Loads every animation in `framesURL`. Entries with missing fields or no readable frames
    /// are skipped, as are unreadable frame files; there must be an `idle` animation.
    public init(framesURL base: URL) throws {
        let manifestURL = base.appendingPathComponent(MittyResources.manifestFile)
        guard let data = try? Data(contentsOf: manifestURL),
              let obj = try? JSONSerialization.jsonObject(with: data),
              let json = obj as? [String: Any] else { throw LoadError.unreadableManifest(manifestURL) }
        var anims: [String: Anim] = [:]
        var maxHalfWidth: CGFloat = 100
        var maxHeight: CGFloat = 120
        for (name, value) in json {
            guard let info = value as? [String: Any],
                  let files = info["frames"] as? [String],
                  let w = (info["width"] as? NSNumber)?.doubleValue,
                  let h = (info["height"] as? NSNumber)?.doubleValue else { continue }
            let anchor = (info["anchor"] as? NSNumber)?.doubleValue ?? w / 2
            let stride = (info["stride"] as? NSNumber)?.doubleValue ?? 0
            var grab: CGPoint?
            if let g = info["grab"] as? [NSNumber], g.count == 2 {
                grab = CGPoint(x: g[0].doubleValue, y: g[1].doubleValue)
            }
            var frames: [Frame] = []
            for file in files {
                guard let image = Self.loadImage(base.appendingPathComponent(file)) else { continue }
                frames.append(Frame(index: frames.count, image: image))
            }
            guard !frames.isEmpty else { continue }
            anims[name] = Anim(name: name, frames: frames, width: CGFloat(w), height: CGFloat(h),
                               anchorX: CGFloat(anchor), facesRight: name != "sleep", stride: CGFloat(stride),
                               grab: grab)
            maxHalfWidth = max(maxHalfWidth, CGFloat(max(anchor, w - anchor)))
            maxHeight = max(maxHeight, CGFloat(h))
        }
        guard anims["idle"] != nil else { throw LoadError.noIdleAnimation }
        self.anims = anims
        self.maxHalfWidth = maxHalfWidth
        self.maxHeight = maxHeight
    }

    /// The named animation, or `idle` if there's no such animation.
    public subscript(_ name: String) -> Anim { anims[name] ?? anims["idle"]! }

    static func loadImage(_ url: URL) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(source, 0, nil)
    }
}
