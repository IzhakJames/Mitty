import CoreGraphics
import Foundation
@testable import MittyCore

/// Paths and builders shared by the tests.
enum TestSupport {
    /// The repo's Resources/frames folder.
    static let framesURL = URL(fileURLWithPath: #filePath)     // Tests/MittyCoreTests/this file
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("Resources")
        .appendingPathComponent(MittyResources.framesFolder)

    /// The real sprite library, loaded once.
    static let library: SpriteLibrary = {
        do { return try SpriteLibrary(framesURL: framesURL) } catch { fatalError("can't load sprites: \(error)") }
    }()

    /// A blank RGBA image.
    static func image(width: Int = 4, height: Int = 4, alpha: [UInt8]? = nil) -> CGImage {
        let a = alpha ?? [UInt8](repeating: 255, count: width * height)
        var px = [UInt8](repeating: 0, count: width * height * 4)
        for i in 0..<(width * height) { px[i * 4 + 3] = a[i] }    // premultiplied: black with alpha
        let ctx = CGContext(data: &px, width: width, height: height, bitsPerComponent: 8,
                            bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        return ctx.makeImage()!
    }

    /// An animation with `count` blank frames.
    static func anim(_ name: String = "test", frames count: Int) -> Anim {
        Anim(name: name, frames: (0..<count).map { Frame(index: $0, image: image()) },
             width: 4, height: 4, anchorX: 2, facesRight: true, stride: 0)
    }
}
