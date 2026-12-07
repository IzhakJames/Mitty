import Testing
@testable import MittyCore

@Suite("Player")
struct PlayerTests {
    let anim = TestSupport.anim(frames: 5)

    @Test("shows each frame for its duration, in order")
    func advances() {
        var p = Player(anim: anim, seq: [0, 2, 4], durations: [0.1, 0.2, 0.3], loop: false)
        #expect(p.frame.index == 0)
        p.update(0.05)
        #expect(p.frame.index == 0)
        p.update(0.06)                    // 0.11: past frame 0's 0.1 s
        #expect(p.frame.index == 2)
        p.update(0.2)                     // 0.31: past frame 2's 0.2 s
        #expect(p.frame.index == 4)
        #expect(!p.finished)
    }

    @Test("a large dt skips several frames at once")
    func largeStep() {
        var p = Player(anim: anim, seq: [0, 1, 2, 3], durations: [0.1], loop: true)
        p.update(0.25)
        #expect(p.pos == 2)
        #expect(abs(p.t - 0.05) < 1e-9)
    }

    @Test("looping wraps back to the start")
    func loops() {
        var p = Player(anim: anim, seq: [1, 3], durations: [0.1, 0.1], loop: true)
        p.update(0.21)
        #expect(p.frame.index == 1)
        #expect(!p.finished)
    }

    @Test("a one-shot finishes on its last frame and stays there")
    func finishes() {
        var p = Player(anim: anim, seq: [0, 1], durations: [0.1, 0.1], loop: false)
        p.update(0.25)
        #expect(p.finished)
        #expect(p.frame.index == 1)
        p.update(5)
        #expect(p.frame.index == 1)
        #expect(p.t == 0)
    }

    @Test("missing durations repeat the last one; tiny ones are raised to 0.01 s")
    func durationsPadded() {
        let p = Player(anim: anim, seq: [0, 1, 2], durations: [0.2, 0.001], loop: false)
        #expect(p.durations == [0.2, 0.01, 0.01])
        let q = Player(anim: anim, seq: [0, 1], durations: [], loop: false)
        #expect(q.durations == [0.1, 0.1])
    }

    @Test("indices outside the animation are dropped, with their durations")
    func invalidIndices() {
        let p = Player(anim: anim, seq: [-1, 0, 9, 3], durations: [0.1, 0.2, 0.3, 0.4], loop: false)
        #expect(p.seq == [0, 3])
        #expect(p.durations == [0.2, 0.4])
    }

    @Test("an empty or all-invalid sequence shows frame 0")
    func emptySequence() {
        let p = Player(anim: anim, seq: [7, 8], durations: [0.3], loop: true)
        #expect(p.seq == [0])
        #expect(p.durations == [0.1])
    }
}
