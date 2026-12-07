import AppKit
import Foundation
import Testing
@testable import MittyCore

@Suite("Sprite library")
struct SpriteLibraryTests {
    @Test("loads every animation in the manifest with all its frames")
    func loadsRealSprites() throws {
        let lib = TestSupport.library
        let data = try Data(contentsOf: TestSupport.framesURL.appendingPathComponent(MittyResources.manifestFile))
        let manifest = try #require(try JSONSerialization.jsonObject(with: data) as? [String: [String: Any]])
        #expect(Set(lib.anims.keys) == Set(manifest.keys))
        for (name, info) in manifest {
            let files = try #require(info["frames"] as? [String])
            #expect(lib[name].frames.count == files.count, "\(name)")
            #expect(lib[name].frames.map(\.index) == Array(0..<files.count), "\(name)")
        }
        #expect(lib["walk"].stride > 0)
        #expect(!lib["sleep"].facesRight && lib["walk"].facesRight)
    }

    @Test("an unknown animation falls back to idle")
    func fallback() {
        #expect(TestSupport.library["no-such-animation"].name == "idle")
    }

    @Test("panel size bounds cover every frame")
    func bounds() {
        let lib = TestSupport.library
        for a in lib.anims.values {
            #expect(max(a.anchorX, a.width - a.anchorX) <= lib.maxHalfWidth)
            #expect(a.height <= lib.maxHeight)
        }
    }

    @Test("a folder without a manifest is an error")
    func missingManifest() {
        let url = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("no-mitty-here-\(UUID())")
        #expect(throws: SpriteLibrary.LoadError.self) { try SpriteLibrary(framesURL: url) }
    }

    @Test("a manifest without idle is an error")
    func missingIdle() throws {
        let dir = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("mitty-test-\(UUID())")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        try Data(#"{"walk": {"frames": ["walk_1.png"], "width": 10, "height": 10}}"#.utf8)
            .write(to: dir.appendingPathComponent(MittyResources.manifestFile))
        #expect(throws: SpriteLibrary.LoadError.noIdleAnimation) { try SpriteLibrary(framesURL: dir) }
    }

    // The app used to hit-test with NSBitmapImageRep.colorAt(...).alphaComponent > 0.25 and draw
    // NSImages built from NSBitmapImageRep. These check the core's replacements match exactly.

    @Test("alpha mask agrees with the old NSBitmapImageRep hit-test on every pixel")
    func maskMatchesOldHitTest() throws {
        for anim in TestSupport.library.anims.values {
            for frame in anim.frames {
                let fileRep = try #require(NSBitmapImageRep(data: try Data(contentsOf: fileURL(anim, frame))))
                #expect(fileRep.pixelsWide == frame.mask.width && fileRep.pixelsHigh == frame.mask.height)
                var mismatches = 0
                for y in 0..<fileRep.pixelsHigh {
                    for x in 0..<fileRep.pixelsWide {
                        let old = (fileRep.colorAt(x: x, y: y)?.alphaComponent ?? 0) > 0.25
                        if old != frame.mask[x, y] { mismatches += 1 }
                    }
                }
                #expect(mismatches == 0, "\(anim.name)_\(frame.index + 1): \(mismatches) pixels differ")
            }
        }
    }

    @Test("frames draw exactly as before, at full size and scaled", arguments: [1.0, 0.85])
    func drawsAsBefore(scale: Double) throws {
        for anim in TestSupport.library.anims.values {
            for frame in anim.frames {
                let fileRep = try #require(NSBitmapImageRep(data: try Data(contentsOf: fileURL(anim, frame))))
                let old = NSImage(size: NSSize(width: fileRep.pixelsWide, height: fileRep.pixelsHigh))
                old.addRepresentation(fileRep)
                let new = NSImage(cgImage: frame.image, size: NSSize(width: frame.image.width, height: frame.image.height))
                let a = render(old, scale: scale), b = render(new, scale: scale)
                #expect(a == b, "\(anim.name)_\(frame.index + 1) at \(scale) draws differently")
            }
        }
    }

    private func fileURL(_ anim: Anim, _ frame: Frame) -> URL {
        TestSupport.framesURL.appendingPathComponent("\(anim.name)_\(frame.index + 1).png")
    }

    /// Draws `image` the way CatView does (high interpolation, source-over) into a fresh bitmap.
    private func render(_ image: NSImage, scale: Double) -> Data {
        let w = Int((image.size.width * scale).rounded(.up)), h = Int((image.size.height * scale).rounded(.up))
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: w, pixelsHigh: h, bitsPerSample: 8,
                                   samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                   colorSpaceName: .deviceRGB, bytesPerRow: w * 4, bitsPerPixel: 32)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        NSGraphicsContext.current?.imageInterpolation = .high
        image.draw(in: NSRect(x: 0, y: 0, width: image.size.width * scale, height: image.size.height * scale),
                   from: .zero, operation: .sourceOver, fraction: 1)
        NSGraphicsContext.restoreGraphicsState()
        return Data(bytes: rep.bitmapData!, count: w * h * 4)
    }
}
