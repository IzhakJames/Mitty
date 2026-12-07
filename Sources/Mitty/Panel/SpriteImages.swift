import AppKit
import MittyCore

/// NSImages for drawing the core's frames, made once at launch.
@MainActor
final class SpriteImages {
    private var images: [String: [NSImage]] = [:]

    init(lib: SpriteLibrary) {
        for (name, anim) in lib.anims {
            images[name] = anim.frames.map { NSImage(cgImage: $0.image, size: NSSize(width: $0.image.width, height: $0.image.height)) }
        }
    }

    func image(_ frame: Frame, of anim: Anim) -> NSImage {
        images[anim.name]![frame.index]
    }
}
