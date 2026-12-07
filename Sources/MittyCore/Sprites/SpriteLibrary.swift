import Foundation
import ImageIO

/// All of Mitty's animations, loaded from a frames folder (`manifest.json` plus PNGs).
/// Immutable once loaded.
public final class SpriteLibrary: Sendable {
    /// What's wrong with a frames folder, in words that name the file to fix.
    public enum LoadError: Error, Equatable, CustomStringConvertible {
        case unreadableManifest(URL)
        case invalidManifest(String)
        case noIdleAnimation
        /// An animation's entry lacks a field or has one of the wrong kind.
        case badField(anim: String, field: String)
        case noFrames(anim: String)
        /// A listed frame file is missing or isn't a readable image.
        case missingFrame(anim: String, file: String)
        case wrongSize(file: String, expected: String, actual: String)
        case anchorOutside(anim: String)

        public var description: String {
            let m = MittyResources.manifestFile
            switch self {
            case .unreadableManifest(let url): return "Can't read \(url.path)."
            case .invalidManifest(let why): return "\(m) isn't valid: \(why)."
            case .noIdleAnimation: return "\(m) has no “idle” animation, which Mitty needs."
            case .badField(let a, let f): return "“\(a)” in \(m) has a missing or invalid “\(f)”."
            case .noFrames(let a): return "“\(a)” in \(m) lists no frames."
            case .missingFrame(let a, let f): return "\(f) (a frame of “\(a)”) is missing or isn't a readable image."
            case .wrongSize(let f, let e, let x): return "\(f) is \(x) px, but \(m) says its animation is \(e) px."
            case .anchorOutside(let a): return "The anchor of “\(a)” in \(m) lies outside its frames."
            }
        }
    }

    public let anims: [String: Anim]
    /// Furthest any frame reaches left or right of its anchor, and the tallest canvas (sprite px).
    public let maxHalfWidth: CGFloat
    public let maxHeight: CGFloat
    private let idle: Anim

    /// The frames folder bundled in an app: `Contents/Resources/frames`.
    public static func bundledFramesURL(in bundle: Bundle = .main) -> URL? {
        bundle.resourceURL?.appendingPathComponent(MittyResources.framesFolder)
    }

    /// Loads every animation in `framesURL`, checking it thoroughly: every entry needs
    /// `frames` (at least one) and a positive `width` and `height`; every frame file must be a
    /// readable image of exactly that size; `anchor` (default: the middle) must lie inside;
    /// `stride` is a number and `grab` an [x, y] pair if present; and there must be an `idle`.
    /// Throws a `LoadError` naming the first problem.
    public init(framesURL base: URL) throws {
        let manifestURL = base.appendingPathComponent(MittyResources.manifestFile)
        guard let data = try? Data(contentsOf: manifestURL) else { throw LoadError.unreadableManifest(manifestURL) }
        guard let obj = try? JSONSerialization.jsonObject(with: data) else { throw LoadError.invalidManifest("not JSON") }
        guard let json = obj as? [String: Any] else { throw LoadError.invalidManifest("not a JSON object") }
        guard json["idle"] != nil else { throw LoadError.noIdleAnimation }
        var anims: [String: Anim] = [:]
        var maxHalfWidth: CGFloat = 100
        var maxHeight: CGFloat = 120
        for name in json.keys.sorted() {
            guard let info = json[name] as? [String: Any] else { throw LoadError.badField(anim: name, field: "entry") }
            func number(_ field: String) throws -> Double? {
                guard let v = info[field] else { return nil }
                guard let n = v as? NSNumber, !(v is Bool), n.doubleValue.isFinite else {
                    throw LoadError.badField(anim: name, field: field)
                }
                return n.doubleValue
            }
            guard let files = info["frames"] as? [String] else { throw LoadError.badField(anim: name, field: "frames") }
            guard !files.isEmpty else { throw LoadError.noFrames(anim: name) }
            guard let w = try number("width"), w > 0 else { throw LoadError.badField(anim: name, field: "width") }
            guard let h = try number("height"), h > 0 else { throw LoadError.badField(anim: name, field: "height") }
            let anchor = try number("anchor") ?? w / 2
            guard anchor >= 0, anchor <= w else { throw LoadError.anchorOutside(anim: name) }
            let stride = try number("stride") ?? 0
            var grab: CGPoint?
            if let g = info["grab"] {
                guard let pair = g as? [NSNumber], pair.count == 2, pair.allSatisfy({ $0.doubleValue.isFinite }) else {
                    throw LoadError.badField(anim: name, field: "grab")
                }
                grab = CGPoint(x: pair[0].doubleValue, y: pair[1].doubleValue)
            }
            // metadata (tools/manifest_meta.py)
            func flag(_ field: String) throws -> Bool? {
                guard let v = info[field] else { return nil }
                guard let b = v as? Bool, CFGetTypeID(v as CFTypeRef) == CFBooleanGetTypeID() else {
                    throw LoadError.badField(anim: name, field: field)
                }
                return b
            }
            func choice<T: RawRepresentable>(_ field: String, _: T.Type) throws -> T? where T.RawValue == String {
                guard let v = info[field] else { return nil }
                guard let s = v as? String, let t = T(rawValue: s) else { throw LoadError.badField(anim: name, field: field) }
                return t
            }
            let facesRight = try flag("facesRight") ?? true
            let blendsOut = try flag("blendsOut") ?? false
            let pose = try choice("pose", AnimPose.self) ?? .standing
            let kind = try choice("kind", AnimKind.self) ?? .oneShot
            var framePoses: [AnimPose]?
            if let v = info["framePoses"] {
                guard let list = v as? [String], list.count == files.count else {
                    throw LoadError.badField(anim: name, field: "framePoses")
                }
                framePoses = try list.map { s in
                    guard let p = AnimPose(rawValue: s) else { throw LoadError.badField(anim: name, field: "framePoses") }
                    return p
                }
            }
            if kind == .gait && stride <= 0 { throw LoadError.badField(anim: name, field: "stride") }
            var frames: [Frame] = []
            for file in files {
                guard let image = Self.loadImage(base.appendingPathComponent(file)) else {
                    throw LoadError.missingFrame(anim: name, file: file)
                }
                guard image.width == Int(w), image.height == Int(h) else {
                    throw LoadError.wrongSize(file: file, expected: "\(Int(w)) × \(Int(h))",
                                              actual: "\(image.width) × \(image.height)")
                }
                frames.append(Frame(index: frames.count, image: image))
            }
            anims[name] = Anim(name: name, frames: frames, width: CGFloat(w), height: CGFloat(h),
                               anchorX: CGFloat(anchor), facesRight: facesRight, stride: CGFloat(stride),
                               grab: grab, pose: pose, framePoses: framePoses, kind: kind, blendsOut: blendsOut)
            maxHalfWidth = max(maxHalfWidth, CGFloat(max(anchor, w - anchor)))
            maxHeight = max(maxHeight, CGFloat(h))
        }
        guard let idle = anims["idle"] else { throw LoadError.noIdleAnimation }
        self.anims = anims
        self.idle = idle
        self.maxHalfWidth = maxHalfWidth
        self.maxHeight = maxHeight
    }

    /// The named animation, or `idle` if there's no such animation.
    public subscript(_ name: String) -> Anim { anims[name] ?? idle }

    static func loadImage(_ url: URL) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(source, 0, nil)
    }
}
