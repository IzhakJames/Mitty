import AppKit

// MARK: - Sprites

struct Frame {
    let image: NSImage
    let rep: NSBitmapImageRep
}

struct Anim {
    let name: String
    let frames: [Frame]
    let width: CGFloat
    let height: CGFloat
    let anchorX: CGFloat
    let facesRight: Bool
    /// For gaits (walk, run): how far a planted paw moves back per frame, in sprite px.
    /// Moving `stride * scale` per frame keeps his paws from skating; 0 if unknown.
    let stride: CGFloat
}

@MainActor
final class SpriteLibrary {
    private(set) var anims: [String: Anim] = [:]
    private(set) var maxHalfWidth: CGFloat = 100
    private(set) var maxHeight: CGFloat = 120

    init?() {
        guard let base = Bundle.main.resourceURL?.appendingPathComponent("frames"),
              let data = try? Data(contentsOf: base.appendingPathComponent("manifest.json")),
              let obj = try? JSONSerialization.jsonObject(with: data),
              let json = obj as? [String: Any] else { return nil }
        for (name, value) in json {
            guard let info = value as? [String: Any],
                  let files = info["frames"] as? [String],
                  let w = (info["width"] as? NSNumber)?.doubleValue,
                  let h = (info["height"] as? NSNumber)?.doubleValue else { continue }
            let anchor = (info["anchor"] as? NSNumber)?.doubleValue ?? w / 2
            let stride = (info["stride"] as? NSNumber)?.doubleValue ?? 0
            var frames: [Frame] = []
            for file in files {
                guard let d = try? Data(contentsOf: base.appendingPathComponent(file)),
                      let rep = NSBitmapImageRep(data: d) else { continue }
                let img = NSImage(size: NSSize(width: rep.pixelsWide, height: rep.pixelsHigh))
                img.addRepresentation(rep)
                frames.append(Frame(image: img, rep: rep))
            }
            guard !frames.isEmpty else { continue }
            anims[name] = Anim(name: name, frames: frames, width: CGFloat(w), height: CGFloat(h),
                               anchorX: CGFloat(anchor), facesRight: name != "sleep", stride: CGFloat(stride))
            maxHalfWidth = max(maxHalfWidth, CGFloat(max(anchor, w - anchor)))
            maxHeight = max(maxHeight, CGFloat(h))
        }
        guard anims["idle"] != nil else { return nil }
    }

    subscript(_ name: String) -> Anim { anims[name] ?? anims["idle"]! }
}
