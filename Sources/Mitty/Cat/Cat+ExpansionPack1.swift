import AppKit
import MittyCore
import QuartzCore

extension Cat {
    // MARK: expansion pack 1: grooming, yawning, tail flicking, belly roll

    func groom() {
        ensureSitting(side: true) { [unowned self] in
            // lick paw, wipe face a few times, settle back
            var seq: [Int] = [0, 1, 1]
            var durs: [Double] = [0.3, 0.25, 0.25]
            for _ in 0..<Int.random(in: 2...4, using: &rng) {
                seq += [2, 3, 2]
                durs += [0.22, 0.3, 0.22]
            }
            seq += [1, 0]
            durs += [0.3, 0.5]
            self.oneShot("groom", seq: seq, durs: durs) { [unowned self] in
                self.sitIdle(Double.random(in: 2...5, using: &rng))
            }
        }
    }

    func yawn(then: @escaping () -> Void) {
        ensureSitting(side: true) { [unowned self] in
            self.oneShot("yawn", seq: [0, 1, 2, 3, 0], durs: [0.25, 0.3, 1.1, 0.45, 0.35]) {
                then()
            }
        }
    }

    func tailFlick(for duration: Double, then: @escaping () -> Void) {
        ensureSitting(side: true) { [unowned self] in
            self.hold("tailflick", seq: [0, 1, 2, 3, 2, 1], dur: 0.11, for: duration, then: then)
        }
    }

    func bellyRoll() {
        ensureSitting(side: true) { [unowned self] in
            self.startFade()   // side-sitting -> lying on his side
            self.inBellyRoll = true
            self.oneShot("roll", seq: [0, 0, 1, 2], durs: [0.45, 0.2, 0.18, 0.2]) { [unowned self] in
                self.spawnHearts(1)
                // wiggle on his back, paws in the air
                self.hold("roll", seq: [2, 3, 3, 2, 3], dur: 0.35, for: Double.random(in: 3...7, using: &rng)) { [unowned self] in
                    self.rollBack(grumpy: false)
                }
            }
        }
    }

    func rollBack(grumpy: Bool) {
        inBellyRoll = false
        if grumpy { spawn("💢", color: .angry, size: 20) }
        oneShot("roll", seq: [3, 2, 1, 0], durs: [0.12, 0.15, 0.2, grumpy ? 0.3 : 0.6]) { [unowned self] in
            if grumpy { self.runAway() } else { self.sitIdle(Double.random(in: 2...5, using: &rng)) }
        }
    }

    /// He hasn't had attention in a while: trots over below the cursor and waits, tail flicking.
    func demandAttention() {
        lastInteraction = now - 60   // try again in a while if ignored
        let side: CGFloat = mouse.x < x ? 1 : -1
        goTo(mouse.x + side * 70 * sc, run: false) { [unowned self] in
            self.face(toward: self.mouse.x)
            self.spawn("mew?", color: .accent, size: 15)
            self.tailFlick(for: Double.random(in: 6...10, using: &rng)) { [unowned self] in
                if Bool.random(using: &rng) { self.spawn("…", color: .sleepy, size: 18) }
                self.groom()
            }
        }
    }
}
