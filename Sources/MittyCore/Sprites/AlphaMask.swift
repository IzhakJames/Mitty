import CoreGraphics

/// Which pixels of a frame are solid enough to click: one bit per pixel, rows from the top.
public struct AlphaMask: Sendable, Equatable {
    public let width: Int
    public let height: Int
    /// First and last rows (from the top) with a solid pixel; nil if there are none.
    public let solidRows: ClosedRange<Int>?
    private let bits: [UInt64]

    /// The alpha a pixel needs to count as part of Mitty: more than 25 % (64 of 255).
    public static let threshold: UInt8 = 64

    /// Reads the alpha channel of `image` (any pixel format).
    public init(image: CGImage, threshold: UInt8 = AlphaMask.threshold) {
        let w = image.width, h = image.height
        var alpha = [UInt8](repeating: 0, count: w * h)
        alpha.withUnsafeMutableBytes { buf in
            // An alpha-only context: drawing copies the image's alpha, unchanged by colour handling.
            if let ctx = CGContext(data: buf.baseAddress, width: w, height: h, bitsPerComponent: 8,
                                   bytesPerRow: w, space: CGColorSpaceCreateDeviceGray(),
                                   bitmapInfo: CGImageAlphaInfo.alphaOnly.rawValue) {
                ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
            }
        }
        self.init(width: w, height: h, alpha: alpha, threshold: threshold)
    }

    /// From raw alpha bytes, row-major from the top.
    public init(width: Int, height: Int, alpha: [UInt8], threshold: UInt8 = AlphaMask.threshold) {
        precondition(alpha.count == width * height, "alpha has \(alpha.count) bytes, expected \(width * height)")
        self.width = width
        self.height = height
        var bits = [UInt64](repeating: 0, count: (width * height + 63) / 64)
        var first = Int.max, last = -1
        for (i, a) in alpha.enumerated() where a >= threshold {
            bits[i >> 6] |= 1 << UInt64(i & 63)
            let row = i / width
            first = min(first, row)
            last = max(last, row)
        }
        self.bits = bits
        solidRows = last >= 0 ? first...last : nil
    }

    /// Whether the pixel at column `x`, row `y` (counted from the top) is solid.
    /// Points outside the frame are not.
    public subscript(x: Int, y: Int) -> Bool {
        guard x >= 0, y >= 0, x < width, y < height else { return false }
        let i = y * width + x
        return bits[i >> 6] & (1 << UInt64(i & 63)) != 0
    }

    /// Number of solid pixels.
    public var count: Int { bits.reduce(0) { $0 + $1.nonzeroBitCount } }
}
