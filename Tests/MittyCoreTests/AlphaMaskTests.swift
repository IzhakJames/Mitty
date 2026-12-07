import Testing
@testable import MittyCore

@Suite("Alpha mask")
struct AlphaMaskTests {
    @Test("a pixel counts from alpha 64 (more than 25 %)")
    func threshold() {
        let m = AlphaMask(width: 3, height: 1, alpha: [63, 64, 255])
        #expect(!m[0, 0])
        #expect(m[1, 0])
        #expect(m[2, 0])
        #expect(m.count == 2)
    }

    @Test("rows count from the top, as in the image file")
    func rowsFromTop() {
        // 2×2: only the top-left pixel is solid
        let img = TestSupport.image(width: 2, height: 2, alpha: [255, 0, 0, 0])
        let m = AlphaMask(image: img)
        #expect(m[0, 0])
        #expect(!m[0, 1] && !m[1, 0] && !m[1, 1])
    }

    @Test("points outside the frame are never solid")
    func outside() {
        let m = AlphaMask(width: 2, height: 2, alpha: [255, 255, 255, 255])
        #expect(!m[-1, 0] && !m[0, -1] && !m[2, 0] && !m[0, 2])
    }

    @Test("masks wider than 64 px keep every bit")
    func wide() {
        var alpha = [UInt8](repeating: 0, count: 130)
        alpha[0] = 255; alpha[63] = 255; alpha[64] = 255; alpha[129] = 255
        let m = AlphaMask(width: 130, height: 1, alpha: alpha)
        #expect(m[0, 0] && m[63, 0] && m[64, 0] && m[129, 0] && !m[65, 0])
        #expect(m.count == 4)
    }
}
