import CoreGraphics
import Foundation

/// One behaviour held indefinitely, for measuring CPU use (`tools/measure_cpu.sh` launches the
/// app with `-MittyScenario walk` etc.). Clicks and drags still work; whenever he'd choose what
/// to do next, he goes back to this.
public enum Scenario: String, Sendable, CaseIterable {
    /// Asleep on the Dock (he walks there first), not waking on his own.
    case sleep
    /// Sitting, blinking and looking around.
    case idle
    /// Pacing the floor, walking or running.
    case walk, run
}

extension Cat {
    public func pin(_ s: Scenario?) {
        scenario = s
        guard s != nil, state != .air, state != .dragged else { return }
        cancelPlans()
        decide()
    }

    /// Called by `decide` instead of choosing at random.
    func act(_ s: Scenario) {
        chaseUntil = 0
        switch s {
        case .sleep:
            if state != .sleep { goSleep() }
        case .idle:
            sitIdle(30)
        case .walk, .run:
            let sup = env.support(x: x, y: y)
            let lo = max(sup.minX, env.minX) + margin, hi = min(sup.maxX, env.maxX) - margin
            let tx = x - lo < hi - x ? hi : lo                 // to the far end and back
            goTo(tx, run: s == .run) { [unowned self] in self.decide() }
        }
    }
}
