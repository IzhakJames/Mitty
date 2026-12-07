import CoreGraphics
import Foundation

extension Cat {
    // MARK: expansion pack 1: grooming, yawning, tail flicking (the belly roll is in Cat+BellyRoll)

    func groom() {
        ensureSitting(side: true) { [unowned self] in
            // lick paw, wipe face a few times, settle back
            var move = Moves.groomStart
            var durs: [Double] = [0.3, 0.25, 0.25]
            for _ in 0..<Int.random(in: 2...4, using: &rng) {
                move = move + Moves.groomWipe
                durs += [0.22, 0.3, 0.22]
            }
            move = move + Moves.groomEnd
            durs += [0.3, 0.5]
            self.oneShot(move, durs: durs) { [unowned self] in
                self.sitIdle(Double.random(in: 2...5, using: &rng))
            }
        }
    }

    func yawn(then: @escaping () -> Void) {
        ensureSitting(side: true) { [unowned self] in
            self.oneShot(Moves.yawn, durs: [0.25, 0.3, 1.1, 0.45, 0.35]) {
                then()
            }
        }
    }

    func tailFlick(for duration: Double, then: @escaping () -> Void) {
        ensureSitting(side: true) { [unowned self] in
            self.hold(Moves.tailFlick, dur: 0.11, for: duration, then: then)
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
